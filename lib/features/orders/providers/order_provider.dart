import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:merchant_app/core/notifications/order_alerts.dart';
import 'package:merchant_app/features/auth/providers/auth_provider.dart';
import 'package:merchant_app/features/orders/data/order_repository.dart';
import 'package:merchant_app/core/services/socket_service.dart';
import 'package:merchant_app/features/orders/models/order.dart';
import 'package:merchant_app/features/orders/models/order_ending.dart';
import 'package:merchant_app/core/errors/app_failure.dart';

enum OrderNoticeKind {
  /// The order ended while the kitchen was making it.
  stopCooking,

  /// An outside courier the app never names is coming for the food.
  handToCourier,
}

/// Something about an order the kitchen has to be told and to acknowledge.
class OrderNotice {
  const OrderNotice(this.kind, this.order);

  final OrderNoticeKind kind;
  final Order order;
}

class OrderState {
  final List<Order> preparing; // OrderStatus.inKitchen
  final List<Order> ready; // OrderStatus.readyForPickup
  final List<Order> delivering; // OrderStatus.withDriver
  final List<Order> history; // OrderStatus.finished
  final bool historyHasMore;
  final bool isLoading;
  final bool hasNewOrder;
  final Order? newestIncomingOrder;

  /// Waiting to be shown and acknowledged, oldest first.
  final List<OrderNotice> notices;

  const OrderState({
    this.preparing = const [],
    this.ready = const [],
    this.delivering = const [],
    this.history = const [],
    this.historyHasMore = false,
    this.isLoading = true,
    this.hasNewOrder = false,
    this.newestIncomingOrder,
    this.notices = const [],
  });

  /// [history] without the orders older than the pages read so far. The endings
  /// outside `/orders/history` arrive all at once, so without this the old ones
  /// would sit at the bottom and later pages would open above them.
  List<Order> get visibleHistory {
    if (!historyHasMore) return history;
    final paged =
        history.where((o) => !OrderStatus.outsideHistory.contains(o.status));
    if (paged.isEmpty) return history;
    final oldest = paged
        .map((o) => o.placedTime)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    return history.where((o) => !o.placedTime.isBefore(oldest)).toList();
  }

  List<Order> get allActive => [...preparing, ...ready, ...delivering];
  int get preparingCount =>
      preparing.where((o) => o.status != OrderStatus.placed).length;

  OrderState copyWith({
    List<Order>? preparing,
    List<Order>? ready,
    List<Order>? delivering,
    List<Order>? history,
    bool? historyHasMore,
    bool? isLoading,
    bool? hasNewOrder,
    Order? newestIncomingOrder,
    List<OrderNotice>? notices,
    bool clearNew = false,
  }) {
    return OrderState(
      preparing: preparing ?? this.preparing,
      ready: ready ?? this.ready,
      delivering: delivering ?? this.delivering,
      history: history ?? this.history,
      historyHasMore: historyHasMore ?? this.historyHasMore,
      isLoading: isLoading ?? this.isLoading,
      hasNewOrder: clearNew ? false : (hasNewOrder ?? this.hasNewOrder),
      newestIncomingOrder:
          clearNew ? null : (newestIncomingOrder ?? this.newestIncomingOrder),
      notices: notices ?? this.notices,
    );
  }
}

class OrderNotifier extends StateNotifier<OrderState> {
  OrderNotifier(this._repository, this._socket, this._alerts)
      : super(const OrderState()) {
    _init();
  }

  final OrderRepository _repository;
  final SocketService _socket;
  final OrderAlerts _alerts;
  StreamSubscription<Map<String, dynamic>>? _socketSub;
  StreamSubscription<bool>? _connectionSub;
  Timer? _reconcileTimer;
  Timer? _deadlineTimer;

  /// The socket follows an order all the way, but frames sent while it is down
  /// are lost. A slow poll closes that gap; at this interval it costs well
  /// under the 100 req/min budget (SCRUM-53 §1, §11).
  static const Duration reconcileInterval = Duration(seconds: 90);

  /// How long before `accept_by` the alert sounds again.
  static const Duration answerWarning = Duration(minutes: 2);

  /// The backend closes unanswered orders in sweeps, so one can still be PLACED
  /// a little after its time. How often to look again until it is gone.
  static const Duration expiredRecheck = Duration(seconds: 15);

  /// The status each event implies when its frame carries none.
  /// `driver_assigned`, `driver_unassigned` and `status_updated` are not here:
  /// on their own they do not say where the order is.
  static const Map<String, String> _statusForEvent = {
    SocketEventType.orderPreparing: OrderStatus.preparing,
    SocketEventType.orderReady: OrderStatus.readyForPickup,
    SocketEventType.orderPickedUp: OrderStatus.driverPickedUp,
    SocketEventType.orderDelivered: OrderStatus.delivered,
    SocketEventType.orderCancelled: OrderStatus.cancelled,
    SocketEventType.deliveryFailed: OrderStatus.failedDelivery,
    SocketEventType.externallyDispatched: OrderStatus.externallyDispatched,
  };

  void _init() {
    addListener((_) => _watchDeadlines(), fireImmediately: false);
    fetchOrders();
    fetchHistory();
    _subscribeToSocket();
    _reconcileTimer =
        Timer.periodic(reconcileInterval, (_) => _reconcile());
  }

  void _subscribeToSocket() {
    _socketSub = _socket.stream.listen(handleSocketEvent);
    // Anything that happened while the socket was down was dropped, not
    // buffered — so a reconnect means refetching, not resuming.
    _connectionSub = _socket.connectionStatus.listen((connected) {
      if (connected) _reconcile();
    });
  }

  /// Pulls authoritative state back from the server. Failures are swallowed by
  /// the fetches themselves; this runs unattended.
  Future<void> _reconcile() async {
    if (!mounted) return;
    await Future.wait([fetchOrders(silent: true), fetchHistory()]);
  }

  // ─── The time to answer ───────────────────────────────────────────────

  /// Orders seen before their warning was due, so one first seen inside its
  /// last two minutes (its own alert has just sounded) does not ring twice.
  final Set<String> _warningDue = {};

  /// Sounds the warning for orders that reached it, and sleeps until the next
  /// moment that matters. Runs on every change of the list, and whenever the
  /// timer it leaves behind fires.
  void _watchDeadlines() {
    _deadlineTimer?.cancel();
    if (!mounted) return;

    final now = DateTime.now();
    final waiting = state.preparing
        .where((o) => o.status == OrderStatus.placed && o.acceptBy != null)
        .toList();
    _warningDue.retainAll(waiting.map((o) => o.id));

    DateTime? next;
    for (final order in waiting) {
      final end = order.acceptBy!;
      final warning = end.subtract(answerWarning);
      final DateTime at;
      if (warning.isAfter(now)) {
        _warningDue.add(order.id);
        at = warning;
      } else {
        if (_warningDue.remove(order.id) && end.isAfter(now)) {
          _alerts.ring(order.id);
        }
        at = end.isAfter(now) ? end : now.add(expiredRecheck);
      }
      if (next == null || at.isBefore(next)) next = at;
    }
    if (next == null) return;
    _deadlineTimer = Timer(next.difference(now), _onDeadline);
  }

  void _onDeadline() {
    if (!mounted) return;
    final now = DateTime.now();
    final expired = state.preparing.any((o) =>
        o.status == OrderStatus.placed &&
        o.acceptBy != null &&
        !o.acceptBy!.isAfter(now));
    // The backend closes the order, not the app: ask it.
    if (expired) unawaited(_reconcile());
    _watchDeadlines();
  }

  // ─── Socket frames ────────────────────────────────────────────────────

  /// Handles one server frame. `new_food_order` nests the order under `order`;
  /// every other event identifies it by `order_id`.
  ///
  /// The nested order is a `FoodOrderWSResponse`, which omits `food_total`,
  /// `delivery_fee` and friends — [Order.fromJson] defaults them. Nothing in
  /// the order list renders those, so no backfill fetch is issued; add one here
  /// if a screen starts needing them.
  void handleSocketEvent(Map<String, dynamic> event) {
    final type = event['type'];
    if (type is! String) return;

    if (type == SocketEventType.newFoodOrder) {
      final payload = event['order'];
      if (payload is! Map<String, dynamic>) return;
      final order = Order.fromJson(payload);
      _changes++;
      state = state.copyWith(
        preparing: [
          order,
          ...state.preparing.where((o) => o.id != order.id),
        ],
        hasNewOrder: true,
        newestIncomingOrder: order,
      );
      return;
    }

    final orderId = event['order_id'];
    if (orderId is! String) return;
    // Trust the server's own status when it sends one.
    final sent = event['status'];
    final status = sent is String ? sent : null;
    final nested = event['order'];
    final order = nested is Map<String, dynamic> ? nested : const {};

    switch (type) {
      case SocketEventType.driverAssigned:
        final driverId = event['driver_id'] ?? order['driver_id'];
        _patch(
          orderId,
          (o) => o
              .copyWith(status: status)
              .withDriver(driverId is String ? driverId : o.driverId),
        );
        // The frame has no name or plate; the list does.
        unawaited(fetchOrders(silent: true));

      case SocketEventType.driverUnassigned:
        _patch(
          orderId,
          (o) => o
              .copyWith(
                status: status ??
                    (o.status == OrderStatus.driverAssigned
                        ? OrderStatus.readyForPickup
                        : null),
              )
              .withDriver(null, findingNewDriver: true),
        );

      default:
        final next = status ?? _statusForEvent[type];
        if (next == null ||
            !(_statusForEvent.containsKey(type) ||
                type == SocketEventType.statusUpdated)) {
          return; // not an event this screen reacts to
        }
        String? text(Object? value) => value is String ? value : null;
        final before = _patch(
          orderId,
          (o) => OrderStatus.notDelivered.contains(next)
              ? o.copyWith(
                  status: next,
                  cancelledBy:
                      text(event['cancelled_by']) ?? text(order['cancelled_by']),
                  cancelReason:
                      text(event['reason']) ?? text(order['cancel_reason']),
                  cancelNote: text(order['cancel_note']),
                )
              : o.copyWith(status: next),
        );
        if (before != null) _announce(before, next);
    }
  }

  /// What the kitchen has to hear or stop hearing now that [before] is [next].
  void _announce(Order before, String next) {
    final over = OrderStatus.notDelivered.contains(next);
    if (over && before.status == OrderStatus.placed) {
      final others =
          state.preparing.any((o) => o.status == OrderStatus.placed);
      others ? _alerts.stopFor(before.id) : _alerts.stopAll();
    }

    final OrderNoticeKind kind;
    if (over && OrderStatus.cooking.contains(before.status)) {
      kind = OrderNoticeKind.stopCooking;
    } else if (next == OrderStatus.externallyDispatched &&
        before.status != next) {
      kind = OrderNoticeKind.handToCourier;
    } else {
      return;
    }
    final order = state.history.firstWhere((o) => o.id == before.id);
    state = state.copyWith(notices: [...state.notices, OrderNotice(kind, order)]);
  }

  void dismissNotice() {
    if (state.notices.isEmpty) return;
    state = state.copyWith(notices: state.notices.sublist(1));
  }

  // ─── The lists ────────────────────────────────────────────────────────

  /// Counts the changes made here, so a read that started before one is not
  /// allowed to undo it.
  int _changes = 0;

  /// Applies [change] to the order wherever it sits, and moves it to the bucket
  /// of its new status. An order that stays in its bucket keeps its place in
  /// it. Returns the order as it was, or null when nothing was done: it was
  /// never loaded, or the new status is not one this app knows.
  Order? _patch(String id, Order Function(Order) change) {
    if (!mounted) return null;
    // Even for an order not on the board: a read under way may bring it in as
    // it was.
    _changes++;

    final buckets = [
      state.preparing,
      state.ready,
      state.delivering,
      state.history,
    ];
    for (var from = 0; from < buckets.length; from++) {
      final index = buckets[from].indexWhere((o) => o.id == id);
      if (index == -1) continue;

      final before = buckets[from][index];
      final after = change(before);
      final to = _bucketOf(after.status);
      if (to == null) return null; // unrecognised: leave the order as it is

      if (to == from) {
        buckets[to] = [...buckets[to]]..[index] = after;
      } else {
        buckets[from] = [...buckets[from]]..removeAt(index);
        buckets[to] = [after, ...buckets[to]];
      }
      state = state.copyWith(
        preparing: buckets[0],
        ready: buckets[1],
        delivering: buckets[2],
        history: buckets[3],
      );
      return before;
    }
    return null;
  }

  static int? _bucketOf(String status) {
    if (OrderStatus.inKitchen.contains(status)) return 0;
    if (status == OrderStatus.readyForPickup) return 1;
    if (OrderStatus.withDriver.contains(status)) return 2;
    if (OrderStatus.finished.contains(status)) return 3;
    return null;
  }

  void _applyStatus(String id, String status) =>
      _patch(id, (o) => o.copyWith(status: status));

  /// Reads the active orders. [silent] keeps the current lists on screen while
  /// it runs, for reads the merchant did not ask for.
  Future<void> fetchOrders({bool silent = false}) async {
    if (!silent) state = state.copyWith(isLoading: true);
    try {
      List<Order> orders;
      int seen;
      do {
        seen = _changes;
        orders = await _repository.fetchPending();
        if (!mounted) return;
        // Something moved while this was on its way: it may already be stale.
      } while (seen != _changes);

      final finding = {
        for (final o in state.allActive)
          if (o.findingNewDriver) o.id,
      };
      orders = [
        for (final o in orders)
          finding.contains(o.id) && !o.hasDriver
              ? o.withDriver(null, findingNewDriver: true)
              : o,
      ];
      List<Order> bucket(int index) =>
          orders.where((o) => _bucketOf(o.status) == index).toList();

      state = state.copyWith(
        preparing: bucket(0),
        ready: bucket(1),
        delivering: bucket(2),
        isLoading: false,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false);
    }
  }

  static const int _historyPageSize = 20;
  bool _historyLoadingMore = false;

  /// The history tab was opened: reads both of its sources.
  Future<void> openHistory() =>
      Future.wait([fetchHistory(), _fetchUndelivered()]);

  Future<void> fetchHistory() async {
    try {
      final page = await _repository.fetchHistory(limit: _historyPageSize);
      if (!mounted) return;
      state = state.copyWith(
        history: _mergeHistory([...page.orders, ..._outsideHistory(true)]),
        historyHasMore: page.hasMore,
      );
    } catch (_) {}
  }

  /// The endings `/orders/history` leaves out. Unpaged, so not on the timer.
  Future<void> _fetchUndelivered() async {
    try {
      final orders = await _repository.fetchUndelivered();
      if (!mounted) return;
      state = state.copyWith(
        history: _mergeHistory([...orders, ..._outsideHistory(false)]),
      );
    } catch (_) {}
  }

  /// The half of the history list that `/orders/history` does not return
  /// ([outside]), or the half that it does.
  Iterable<Order> _outsideHistory(bool outside) => state.history.where(
      (o) => OrderStatus.outsideHistory.contains(o.status) == outside);

  /// Newest first, each order once; the first copy wins.
  static List<Order> _mergeHistory(List<Order> orders) {
    final seen = <String>{};
    return orders.where((o) => seen.add(o.id)).toList()
      ..sort((a, b) => b.placedTime.compareTo(a.placedTime));
  }

  /// Appends the next page of terminal orders (SCRUM-62 pagination).
  Future<void> loadMoreHistory() async {
    if (!state.historyHasMore || _historyLoadingMore) return;
    _historyLoadingMore = true;
    try {
      final page = await _repository.fetchHistory(
        limit: _historyPageSize,
        // Only what this endpoint returns counts towards its pages.
        offset: _outsideHistory(false).length,
      );
      if (!mounted) return;
      state = state.copyWith(
        history: _mergeHistory([...state.history, ...page.orders]),
        historyHasMore: page.hasMore,
      );
    } catch (_) {
      // keep what we have
    } finally {
      _historyLoadingMore = false;
    }
  }

  Future<void> acceptOrder(String id) async {
    try {
      await _repository.accept(id);
      _applyStatus(id, OrderStatus.restaurantAccepted);
      // Stop the loud order-alert push sound if it is still ringing.
      _alerts.stopAll();
    } catch (e) {
      throw await _answerFailure(e, 'ไม่สามารถรับออเดอร์ได้');
    }
  }

  /// [reason] is a [RejectReason] code; the customer reads [note] as written.
  Future<void> rejectOrder(String id, {String? reason, String? note}) async {
    try {
      await _repository.reject(id, reason: reason, note: note);
      _patch(
        id,
        (o) => o.copyWith(
          status: OrderStatus.restaurantRejected,
          cancelledBy: 'restaurant',
          cancelReason: reason,
          cancelNote: note,
        ),
      );
      _alerts.stopAll();
    } catch (e) {
      throw await _answerFailure(e, 'ไม่สามารถปฏิเสธออเดอร์ได้');
    }
  }

  /// A 400 means the order is no longer waiting for an answer: cancelled by the
  /// customer, or out of time. The lists are read again so the card goes.
  Future<AppFailure> _answerFailure(Object e, String message) async {
    if (e is! DioException || e.response?.statusCode != 400) {
      return AppFailure(message, e);
    }
    await _reconcile();
    return AppFailure('ออเดอร์นี้ถูกยกเลิกหรือหมดเวลาแล้ว', e);
  }

  Future<void> markPreparing(String id) async {
    try {
      await _repository.markPreparing(id);
      _applyStatus(id, OrderStatus.preparing);
    } catch (e) {
      throw AppFailure('ไม่สามารถอัปเดตสถานะเป็นกำลังเตรียมได้', e);
    }
  }

  Future<void> markReady(String id) async {
    try {
      await _repository.markReady(id);
      _applyStatus(id, OrderStatus.readyForPickup);
    } catch (e) {
      throw AppFailure('ไม่สามารถอัปเดตสถานะเป็นพร้อมส่งได้', e);
    }
  }

  /// Adjusts prep time and out-of-stock flags without changing the order's
  /// status, so the order stays in whichever bucket it is already in — unless
  /// nothing is left to make, which cancels it.
  Future<void> updateOps({
    required String id,
    required int prepTimeAdjustmentMin,
    required List<String> oosItemIds,
  }) async {
    try {
      await _repository.updateOps(
        id: id,
        prepTimeAdjustmentMin: prepTimeAdjustmentMin,
        oosOrderItemIds: oosItemIds,
      );
      var cancelled = false;
      _patch(id, (o) {
        cancelled = o.allOutOfStock(oosItemIds);
        return o.copyWith(
          prepTimeAdjustmentMin: prepTimeAdjustmentMin,
          oosItemIds: oosItemIds,
          status: cancelled ? OrderStatus.cancelled : null,
          cancelledBy: cancelled ? 'restaurant' : null,
          cancelReason: cancelled ? RejectReason.outOfStock.code : null,
        );
      });
      // The restaurant gets no frame for its own cancel.
      if (cancelled) unawaited(_reconcile());
    } catch (e) {
      throw AppFailure('ไม่สามารถอัปเดตออเดอร์ได้', e);
    }
  }

  void dismissNewOrderNotification() {
    state = state.copyWith(clearNew: true);
  }

  @override
  void dispose() {
    _socketSub?.cancel();
    _connectionSub?.cancel();
    _reconcileTimer?.cancel();
    _deadlineTimer?.cancel();
    super.dispose();
  }
}

final orderProvider = StateNotifierProvider<OrderNotifier, OrderState>(
  (ref) {
    // Rebuild on account change: tears down the old socket subscription and
    // refetches so one merchant never sees another's live orders.
    ref.watch(restaurantIdProvider);
    return OrderNotifier(
      ref.watch(orderRepositoryProvider),
      ref.watch(socketServiceProvider),
      ref.watch(orderAlertsProvider),
    );
  },
);
