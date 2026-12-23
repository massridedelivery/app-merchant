import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/errors/app_failure.dart';
import 'package:merchant_app/core/network/api_client.dart';
import 'package:merchant_app/core/notifications/order_alerts.dart';
import 'package:merchant_app/core/services/socket_service.dart';
import 'package:merchant_app/features/orders/data/order_repository.dart';
import 'package:merchant_app/features/orders/models/order.dart';
import 'package:merchant_app/features/orders/models/order_ending.dart';
import 'package:merchant_app/features/orders/providers/order_provider.dart';

Map<String, dynamic> orderJson(
  String id,
  String status, {
  DateTime? acceptBy,
  String placedAt = '2026-12-23T10:00:00Z',
  String? driverId,
  Map<String, dynamic>? driverInfo,
}) =>
    {
      'id': id,
      'status': status,
      'placed_at': placedAt,
      'accept_by': ?acceptBy?.toUtc().toIso8601String(),
      'driver_id': ?driverId,
      'driver_info': ?driverInfo,
      'items': [
        {'id': '$id-a', 'name': 'Pad Thai', 'quantity': 1},
        {'id': '$id-b', 'name': 'Tom Yum', 'quantity': 1},
      ],
    };

DioException badRequest([int code = 400]) {
  final options = RequestOptions(path: '/');
  return DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: code),
  );
}

/// A tiny server: what the three reads return, and what the writes do.
class FakeServer extends OrderRepository {
  FakeServer() : super(ApiClient());

  List<Map<String, dynamic>> pending = [];
  List<Map<String, dynamic>> history = [];
  List<Map<String, dynamic>> undelivered = [];
  bool historyHasMore = false;

  int pendingReads = 0;
  int undeliveredReads = 0;
  final List<int> historyOffsets = [];
  Object? answerError;
  Map<String, Object?>? lastReject;

  /// When set, reads of the active orders wait on it after taking their answer.
  Completer<void>? holdPending;

  @override
  Future<List<Order>> fetchPending() async {
    pendingReads++;
    final answer = pending.map(Order.fromJson).toList();
    final hold = holdPending;
    if (hold != null) await hold.future;
    return answer;
  }

  @override
  Future<({List<Order> orders, bool hasMore})> fetchHistory({
    int limit = 20,
    int offset = 0,
  }) async {
    historyOffsets.add(offset);
    return (
      orders: history.skip(offset).map(Order.fromJson).toList(),
      hasMore: historyHasMore,
    );
  }

  @override
  Future<List<Order>> fetchUndelivered() async {
    undeliveredReads++;
    return undelivered.map(Order.fromJson).toList();
  }

  @override
  Future<void> accept(String id) async {
    if (answerError != null) throw answerError!;
  }

  @override
  Future<void> reject(String id, {String? reason, String? note}) async {
    if (answerError != null) throw answerError!;
    lastReject = {'id': id, 'reason': reason, 'note': note};
  }

  @override
  Future<void> markReady(String id) async {}

  @override
  Future<void> updateOps({
    required String id,
    required int prepTimeAdjustmentMin,
    required List<String> oosOrderItemIds,
  }) async {}
}

class FakeAlerts implements OrderAlerts {
  final List<String> log = [];
  @override
  void ring(String orderId) => log.add('ring $orderId');
  @override
  void stopFor(String orderId) => log.add('stop $orderId');
  @override
  void stopAll() => log.add('stop all');
}

void main() {
  late FakeServer server;
  late FakeAlerts alerts;
  late ProviderContainer container;

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<OrderNotifier> start() async {
    container = ProviderContainer(overrides: [
      orderRepositoryProvider.overrideWithValue(server),
      socketServiceProvider.overrideWithValue(SocketService()),
      orderAlertsProvider.overrideWithValue(alerts),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(orderProvider.notifier);
    await settle();
    return notifier;
  }

  OrderState state() => container.read(orderProvider);
  List<String> ids(List<Order> orders) => orders.map((o) => o.id).toList();

  setUp(() {
    server = FakeServer();
    alerts = FakeAlerts();
  });

  group('Order.fromJson', () {
    test('reads accept_by as an instant, and leaves it null when absent', () {
      final at = DateTime.utc(2026, 12, 23, 10, 40);
      expect(
        Order.fromJson(orderJson('o1', 'PLACED', acceptBy: at)).acceptBy,
        at,
      );
      expect(Order.fromJson(orderJson('o1', 'PLACED')).acceptBy, isNull);
    });

    test('a fractional ETA does not break the whole list', () {
      // `*float64` server-side: whole numbers arrive as ints, the rest do not.
      final order = Order.fromJson({'id': 'o1', 'original_eta_min': 25.6});
      expect(order.originalEtaMin, 26);
    });

    test('reads who ended the order and why', () {
      final order = Order.fromJson({
        'id': 'o1',
        'status': 'CANCELLED',
        'cancelled_by': 'customer',
        'cancel_reason': 'other',
        'cancel_note': 'going out',
      });
      expect(order.cancelledBy, 'customer');
      expect(order.cancelReason, 'other');
      expect(order.cancelNote, 'going out');
    });
  });

  group('orderEndingText', () {
    const known = {
      ('customer', 'changed_mind'): 'ลูกค้ายกเลิก: เปลี่ยนใจ',
      ('customer', 'ordered_by_mistake'): 'ลูกค้ายกเลิก: สั่งผิด',
      ('customer', 'wrong_address'): 'ลูกค้ายกเลิก: ที่อยู่ไม่ถูกต้อง',
      ('customer', 'wait_too_long'): 'ลูกค้ายกเลิก: รอนานเกินไป',
      ('customer', 'other'): 'ลูกค้ายกเลิกออเดอร์นี้',
      ('customer', null): 'ลูกค้ายกเลิกออเดอร์นี้',
      ('customer', 'brand_new_code'): 'ลูกค้ายกเลิกออเดอร์นี้',
      ('restaurant', 'out_of_stock'): 'ร้านยกเลิก: อาหารหมด',
      ('restaurant', 'too_busy'): 'ร้านปฏิเสธออเดอร์นี้',
      ('restaurant', null): 'ร้านปฏิเสธออเดอร์นี้',
      ('system', 'restaurant_timeout'): 'หมดเวลาตอบรับออเดอร์',
      ('system', 'no_driver'): 'ไม่มีไรเดอร์รับออเดอร์นี้',
      ('driver', 'customer_no_show'): 'ไรเดอร์ติดต่อลูกค้าไม่ได้',
      ('admin', 'admin_cancelled'): 'ผู้ดูแลระบบยกเลิกออเดอร์นี้',
      ('admin', null): 'ผู้ดูแลระบบยกเลิกออเดอร์นี้',
      // Not in the brief's table; both can really arrive.
      ('system', 'payment_failed'): 'ระบบยกเลิกออเดอร์นี้',
      ('driver', 'brand_new_code'): 'ไรเดอร์ส่งออเดอร์นี้ไม่สำเร็จ',
      // Any of the fields can be missing.
      (null, 'restaurant_timeout'): 'หมดเวลาตอบรับออเดอร์',
      (null, 'no_driver'): 'ไม่มีไรเดอร์รับออเดอร์นี้',
      (null, 'brand_new_code'): null,
      (null, null): null,
    };
    known.forEach((key, text) {
      test('${key.$1} / ${key.$2}', () {
        expect(orderEndingText(by: key.$1, reason: key.$2), text);
      });
    });
  });

  group('the time to answer', () {
    test('accepting too late says so and takes the card off the board',
        () async {
      server.pending = [orderJson('o1', 'PLACED')];
      final notifier = await start();
      expect(ids(state().preparing), ['o1']);

      server
        ..answerError = badRequest()
        ..pending = [];
      await expectLater(
        notifier.acceptOrder('o1'),
        throwsA(isA<AppFailure>().having((f) => f.message, 'message',
            'ออเดอร์นี้ถูกยกเลิกหรือหมดเวลาแล้ว')),
      );
      expect(state().preparing, isEmpty);
    });

    test('refusing too late says the same', () async {
      server.pending = [orderJson('o1', 'PLACED')];
      final notifier = await start();
      server
        ..answerError = badRequest()
        ..pending = [];
      await expectLater(
        notifier.rejectOrder('o1', reason: 'too_busy'),
        throwsA(isA<AppFailure>().having((f) => f.message, 'message',
            'ออเดอร์นี้ถูกยกเลิกหรือหมดเวลาแล้ว')),
      );
      expect(state().preparing, isEmpty);
    });

    test('another failure keeps the card and the old message', () async {
      server.pending = [orderJson('o1', 'PLACED')];
      final notifier = await start();
      server.answerError = badRequest(500);
      await expectLater(
        notifier.acceptOrder('o1'),
        throwsA(isA<AppFailure>().having(
            (f) => f.message, 'message', 'ไม่สามารถรับออเดอร์ได้')),
      );
      expect(ids(state().preparing), ['o1']);
    });

    test('the alert sounds again two minutes before the end', () async {
      server.pending = [
        orderJson('o1', 'PLACED',
            acceptBy: DateTime.now()
                .add(const Duration(minutes: 2, milliseconds: 150))),
      ];
      await start();
      expect(alerts.log, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(alerts.log, ['ring o1']);
    });

    test('an accepted order does not sound again', () async {
      server.pending = [
        orderJson('o1', 'PLACED',
            acceptBy: DateTime.now()
                .add(const Duration(minutes: 2, milliseconds: 150))),
      ];
      final notifier = await start();
      await notifier.acceptOrder('o1');
      alerts.log.clear();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(alerts.log, isEmpty);
    });

    test('at zero the list is read again', () async {
      server.pending = [
        orderJson('o1', 'PLACED',
            acceptBy: DateTime.now().add(const Duration(milliseconds: 150))),
      ];
      await start();
      final before = server.pendingReads;
      server.pending = [];
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(server.pendingReads, before + 1);
      expect(state().preparing, isEmpty);
    });

    test('no accept_by: nothing is timed', () async {
      server.pending = [orderJson('o1', 'PLACED')];
      await start();
      final before = server.pendingReads;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.pendingReads, before);
      expect(alerts.log, isEmpty);
    });
  });

  group('driver_assigned', () {
    test('leaves a PREPARING card in the kitchen; ready works from there',
        () async {
      server.pending = [
        orderJson('o1', 'PREPARING'),
        orderJson('o2', 'PREPARING'),
      ];
      final notifier = await start();
      server.pending[1] = orderJson('o2', 'PREPARING',
          driverId: 'd1',
          driverInfo: {'full_name': 'สมชาย', 'vehicle_plate': '1กข 234'});

      notifier.handleSocketEvent(
          {'type': 'driver_assigned', 'order_id': 'o2', 'driver_id': 'd1'});
      // Same place, before the re-read lands.
      expect(ids(state().preparing), ['o1', 'o2']);
      expect(state().preparing[1].hasDriver, isTrue);

      await settle();
      expect(state().preparing[1].driverInfo?.fullName, 'สมชาย');
      expect(state().preparing[1].driverInfo?.vehiclePlate, '1กข 234');

      await notifier.markReady('o2');
      expect(ids(state().ready), ['o2']);
    });

    test('uses the status when the frame has one', () async {
      server.pending = [orderJson('o1', 'READY_FOR_PICKUP')];
      final notifier = await start();
      server.pending = [orderJson('o1', 'DRIVER_ASSIGNED', driverId: 'd1')];
      notifier.handleSocketEvent({
        'type': 'driver_assigned',
        'order_id': 'o1',
        'status': 'DRIVER_ASSIGNED',
        'order': {'id': 'o1', 'driver_id': 'd1'},
      });
      expect(ids(state().delivering), ['o1']);
      expect(state().delivering.single.hasDriver, isTrue);
    });

    test('twice with two riders ends on the second', () async {
      Map<String, dynamic> withRider(String id, String name) =>
          orderJson('o1', 'PREPARING',
              driverId: id, driverInfo: {'full_name': name});
      server.pending = [orderJson('o1', 'PREPARING')];
      final notifier = await start();

      server.pending = [withRider('d1', 'คนแรก')];
      notifier.handleSocketEvent(
          {'type': 'driver_assigned', 'order_id': 'o1', 'driver_id': 'd1'});
      await settle();
      expect(state().preparing.single.driverInfo?.fullName, 'คนแรก');

      server.pending = [withRider('d2', 'คนที่สอง')];
      notifier.handleSocketEvent(
          {'type': 'driver_assigned', 'order_id': 'o1', 'driver_id': 'd2'});
      // Never the first rider's name on the second rider's job.
      expect(state().preparing.single.driverInfo, isNull);
      await settle();
      expect(state().preparing.single.driverInfo?.fullName, 'คนที่สอง');
    });

    test('the re-read does not blank the screen', () async {
      server.pending = [orderJson('o1', 'PREPARING')];
      final notifier = await start();
      notifier.handleSocketEvent(
          {'type': 'driver_assigned', 'order_id': 'o1', 'driver_id': 'd1'});
      expect(state().isLoading, isFalse);
    });
  });

  test('a read overtaken by a frame does not undo it', () async {
    server.pending = [orderJson('o1', 'PREPARING')];
    final notifier = await start();

    final hold = server.holdPending = Completer<void>();
    final read = notifier.fetchOrders(silent: true); // answers PREPARING, later
    server
      ..holdPending = null
      ..pending = [orderJson('o1', 'READY_FOR_PICKUP')];
    notifier.handleSocketEvent({
      'type': 'order_ready',
      'order_id': 'o1',
      'status': 'READY_FOR_PICKUP',
    });
    hold.complete();
    await read;

    expect(state().preparing, isEmpty);
    expect(ids(state().ready), ['o1']);
  });

  test('an order the list already has is not shown twice', () async {
    server.pending = [orderJson('o1', 'PLACED')];
    final notifier = await start();
    notifier.handleSocketEvent(
        {'type': 'new_food_order', 'order': orderJson('o1', 'PLACED')});
    expect(ids(state().preparing), ['o1']);
  });

  group('who cancelled, and why', () {
    for (final status in ['CANCELLED', 'FAILED_DISPATCH', 'RESTAURANT_REJECTED']) {
      test('order_cancelled with $status goes to history', () async {
        server.pending = [orderJson('o1', 'PLACED')];
        final notifier = await start();
        notifier.handleSocketEvent({
          'type': 'order_cancelled',
          'order_id': 'o1',
          'status': status,
          'cancelled_by': 'customer',
          'reason': 'other',
          'order': {'id': 'o1', 'cancel_note': 'เปลี่ยนแผน'},
        });
        final order = state().history.single;
        expect(order.status, status);
        expect(order.cancelledBy, 'customer');
        expect(order.cancelReason, 'other');
        expect(order.cancelNote, 'เปลี่ยนแผน');
      });
    }

    test('ending while it is cooked raises a notice with the reason',
        () async {
      server.pending = [orderJson('o1', 'PREPARING')];
      final notifier = await start();
      notifier.handleSocketEvent({
        'type': 'order_cancelled',
        'order_id': 'o1',
        'status': 'CANCELLED',
        'cancelled_by': 'admin',
        'reason': 'admin_cancelled',
      });
      final notice = state().notices.single;
      expect(notice.kind, OrderNoticeKind.stopCooking);
      expect(notice.order.endingText, 'ผู้ดูแลระบบยกเลิกออเดอร์นี้');

      notifier.dismissNotice();
      expect(state().notices, isEmpty);
    });

    test('a frame with no reason still raises it', () async {
      server.pending = [orderJson('o1', 'RESTAURANT_ACCEPTED')];
      final notifier = await start();
      notifier.handleSocketEvent(
          {'type': 'order_cancelled', 'order_id': 'o1', 'status': 'CANCELLED'});
      expect(state().notices.single.order.endingText, isNull);
    });

    test('an order nobody was cooking raises none', () async {
      server.pending = [
        orderJson('o1', 'PLACED'),
        orderJson('o2', 'READY_FOR_PICKUP'),
      ];
      final notifier = await start();
      for (final id in ['o1', 'o2']) {
        notifier.handleSocketEvent(
            {'type': 'order_cancelled', 'order_id': id, 'status': 'CANCELLED'});
      }
      expect(state().notices, isEmpty);
    });

    test('a new order cancelled stops its alert', () async {
      server.pending = [orderJson('o1', 'PLACED')];
      final notifier = await start();
      notifier.handleSocketEvent(
          {'type': 'order_cancelled', 'order_id': 'o1', 'status': 'CANCELLED'});
      expect(alerts.log, ['stop all']);
    });

    test('but not the alert of another order still waiting', () async {
      server.pending = [orderJson('o1', 'PLACED'), orderJson('o2', 'PLACED')];
      final notifier = await start();
      notifier.handleSocketEvent(
          {'type': 'order_cancelled', 'order_id': 'o1', 'status': 'CANCELLED'});
      expect(alerts.log, ['stop o1']);
    });
  });

  group('after the kitchen', () {
    test('order_picked_up moves the order to delivering', () async {
      server.pending = [orderJson('o1', 'READY_FOR_PICKUP', driverId: 'd1')];
      final notifier = await start();
      notifier.handleSocketEvent({
        'type': 'order_picked_up',
        'order_id': 'o1',
        'status': 'DRIVER_PICKED_UP',
      });
      expect(state().delivering.single.status, 'DRIVER_PICKED_UP');
    });

    test('driver_unassigned moves the card back and looks for a new rider',
        () async {
      server.pending = [
        orderJson('o1', 'DRIVER_ASSIGNED',
            driverId: 'd1', driverInfo: {'full_name': 'คนแรก'}),
      ];
      final notifier = await start();
      notifier.handleSocketEvent({
        'type': 'driver_unassigned',
        'order_id': 'o1',
        'status': 'READY_FOR_PICKUP',
        'reason': 'vehicle_breakdown',
      });
      var order = state().ready.single;
      expect(order.hasDriver, isFalse);
      expect(order.driverInfo, isNull);
      expect(order.findingNewDriver, isTrue);
      // The rider's reason for leaving is not a reason the order ended.
      expect(order.cancelReason, isNull);

      // Still looking after a refresh, which knows nothing of it.
      server.pending = [orderJson('o1', 'READY_FOR_PICKUP')];
      await notifier.fetchOrders();
      expect(state().ready.single.findingNewDriver, isTrue);

      // Found.
      server.pending = [orderJson('o1', 'READY_FOR_PICKUP', driverId: 'd2')];
      notifier.handleSocketEvent(
          {'type': 'driver_assigned', 'order_id': 'o1', 'driver_id': 'd2'});
      await settle();
      order = state().ready.single;
      expect(order.findingNewDriver, isFalse);
      expect(order.hasDriver, isTrue);
    });

    test('delivery_failed goes to history with the reason', () async {
      server.pending = [orderJson('o1', 'DRIVER_PICKED_UP', driverId: 'd1')];
      final notifier = await start();
      notifier.handleSocketEvent({
        'type': 'delivery_failed',
        'order_id': 'o1',
        'status': 'FAILED_DELIVERY',
        'cancelled_by': 'driver',
        'reason': 'customer_no_show',
      });
      expect(state().history.single.status, 'FAILED_DELIVERY');
      expect(state().history.single.endingText, 'ไรเดอร์ติดต่อลูกค้าไม่ได้');
    });

    test('externally_dispatched tells the restaurant who takes the food',
        () async {
      server.pending = [orderJson('o1', 'READY_FOR_PICKUP')];
      final notifier = await start();
      notifier.handleSocketEvent({
        'type': 'externally_dispatched',
        'order_id': 'o1',
        'status': 'EXTERNALLY_DISPATCHED',
      });
      expect(ids(state().history), ['o1']);
      expect(state().notices.single.kind, OrderNoticeKind.handToCourier);
    });

    test('status_updated follows the status of the frame', () async {
      server.pending = [orderJson('o1', 'PREPARING')];
      final notifier = await start();
      notifier.handleSocketEvent({
        'type': 'status_updated',
        'order_id': 'o1',
        'status': 'READY_FOR_PICKUP',
      });
      expect(ids(state().ready), ['o1']);
      // Without one there is nothing to follow.
      notifier.handleSocketEvent({'type': 'status_updated', 'order_id': 'o1'});
      expect(ids(state().ready), ['o1']);
    });
  });

  group('history', () {
    test('failed and external orders are still there after a refresh',
        () async {
      server
        ..history = [
          orderJson('h1', 'DELIVERED', placedAt: '2026-12-23T09:00:00Z'),
          orderJson('h2', 'DELIVERED', placedAt: '2026-12-23T07:00:00Z'),
        ]
        ..undelivered = [
          orderJson('u1', 'FAILED_DISPATCH', placedAt: '2026-12-23T10:00:00Z'),
          orderJson('u2', 'FAILED_DELIVERY', placedAt: '2026-12-23T08:00:00Z'),
        ];
      final notifier = await start();
      // Unpaged, so only when the tab is opened.
      expect(server.undeliveredReads, 0);

      await notifier.openHistory();
      expect(ids(state().history), ['u1', 'h1', 'u2', 'h2']);

      await notifier.fetchHistory(); // the 90 second refresh
      expect(ids(state().history), ['u1', 'h1', 'u2', 'h2']);
      expect(server.undeliveredReads, 1);
    });

    test('they do not shift the paging', () async {
      server
        ..history = [
          orderJson('h1', 'DELIVERED', placedAt: '2026-12-23T09:00:00Z'),
          orderJson('h2', 'DELIVERED', placedAt: '2026-12-23T07:00:00Z'),
        ]
        ..historyHasMore = true
        ..undelivered = [
          orderJson('u1', 'FAILED_DISPATCH', placedAt: '2026-12-23T10:00:00Z'),
        ];
      final notifier = await start();
      await notifier.openHistory();
      await notifier.loadMoreHistory();
      expect(server.historyOffsets.last, 2);
    });

    test('one older than the pages read so far waits for its page', () async {
      server
        ..history = [
          orderJson('h1', 'DELIVERED', placedAt: '2026-12-23T09:00:00Z'),
        ]
        ..historyHasMore = true
        ..undelivered = [
          orderJson('u1', 'FAILED_DISPATCH', placedAt: '2026-01-01T10:00:00Z'),
        ];
      final notifier = await start();
      await notifier.openHistory();
      expect(ids(state().visibleHistory), ['h1']);

      server.historyHasMore = false;
      await notifier.fetchHistory();
      expect(ids(state().visibleHistory), ['h1', 'u1']);
    });
  });

  group('refusing', () {
    test('keeps the reason and note on the order', () async {
      server.pending = [orderJson('o1', 'PLACED')];
      final notifier = await start();
      await notifier.rejectOrder('o1', reason: 'too_busy', note: 'กลับมาหกโมง');
      expect(server.lastReject,
          {'id': 'o1', 'reason': 'too_busy', 'note': 'กลับมาหกโมง'});
      final order = state().history.single;
      expect(order.status, 'RESTAURANT_REJECTED');
      expect(order.cancelledBy, 'restaurant');
      expect(order.cancelReason, 'too_busy');
      expect(order.cancelNote, 'กลับมาหกโมง');
    });

    test('works without a reason', () async {
      server.pending = [orderJson('o1', 'PLACED')];
      final notifier = await start();
      await notifier.rejectOrder('o1');
      expect(server.lastReject, {'id': 'o1', 'reason': null, 'note': null});
    });

    test('every item out of stock takes the order off the board', () async {
      server.pending = [orderJson('o1', 'PREPARING')];
      final notifier = await start();
      server.pending = [];
      await notifier.updateOps(
        id: 'o1',
        prepTimeAdjustmentMin: 0,
        oosItemIds: ['o1-a', 'o1-b'],
      );
      expect(state().preparing, isEmpty);
      expect(state().history.single.endingText, 'ร้านยกเลิก: อาหารหมด');
      // Their own doing: no "stop cooking" notice.
      expect(state().notices, isEmpty);
    });
  });

  group('OrderRepository', () {
    late List<RequestOptions> sent;
    late OrderRepository repo;

    setUp(() {
      sent = [];
      repo = OrderRepository(_SpyApiClient(sent));
    });

    test('refusing with a reason sends it', () async {
      await repo.reject('o1', reason: 'other', note: 'ไฟดับ');
      expect(sent.single.path, '/api/food/restaurant/orders/o1/reject');
      expect(sent.single.data, {'reason': 'other', 'note': 'ไฟดับ'});
    });

    test('refusing without one sends no body', () async {
      await repo.reject('o1');
      expect(sent.single.data, isNull);
    });

    test('the endings outside history are asked of /pending', () async {
      await repo.fetchUndelivered();
      expect(
        sent.single.uri.queryParameters['status'],
        'FAILED_DISPATCH,FAILED_DELIVERY,EXTERNALLY_DISPATCHED',
      );
      expect(sent.single.uri.path, '/api/food/restaurant/orders/pending');
    });
  });
}

class _SpyApiClient extends ApiClient {
  _SpyApiClient(this.sent);
  final List<RequestOptions> sent;

  @override
  late final Dio dio = Dio(BaseOptions(baseUrl: 'http://test'))
    ..interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        sent.add(options);
        handler.resolve(
            Response(requestOptions: options, data: <dynamic>[], statusCode: 200));
      },
    ));
}
