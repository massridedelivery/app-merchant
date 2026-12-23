import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/network/api_client.dart';
import 'package:merchant_app/core/notifications/order_alerts.dart';
import 'package:merchant_app/core/router/app_router_holder.dart';
import 'package:merchant_app/core/services/socket_service.dart';
import 'package:merchant_app/core/theme/app_colors.dart';
import 'package:merchant_app/features/orders/data/order_repository.dart';
import 'package:merchant_app/features/orders/models/order.dart';
import 'package:merchant_app/features/orders/presentation/screens/orders_screen.dart';
import 'package:merchant_app/features/orders/presentation/widgets/order_answer_bar.dart';
import 'package:merchant_app/features/orders/presentation/widgets/order_notice_dialog.dart';
import 'package:merchant_app/features/orders/providers/order_provider.dart';
import 'package:merchant_app/features/restaurant/data/restaurant_repository.dart';
import 'package:merchant_app/features/restaurant/models/restaurant_profile.dart';
import 'package:merchant_app/features/restaurant/providers/restaurant_provider.dart';

Order order(String id, String status, [Map<String, dynamic> extra = const {}]) =>
    Order.fromJson({
      'id': id,
      'status': status,
      'placed_at': '2026-12-23T10:00:00Z',
      'items': [
        {'id': '$id-a', 'name': 'Pad Thai', 'quantity': 1},
        {'id': '$id-b', 'name': 'Tom Yum', 'quantity': 1},
      ],
      ...extra,
    });

class FakeRepository extends OrderRepository {
  FakeRepository() : super(ApiClient());

  List<Order> pending = [];
  List<Order> history = [];
  List<Order> undelivered = [];
  Map<String, Object?>? lastReject;
  List<String>? lastOos;

  @override
  Future<List<Order>> fetchPending() async => pending;
  @override
  Future<({List<Order> orders, bool hasMore})> fetchHistory(
          {int limit = 20, int offset = 0}) async =>
      (orders: history, hasMore: false);
  @override
  Future<List<Order>> fetchUndelivered() async => undelivered;
  @override
  Future<void> reject(String id, {String? reason, String? note}) async {
    lastReject = {'reason': reason, 'note': note};
    pending = [];
  }

  @override
  Future<void> updateOps({
    required String id,
    required int prepTimeAdjustmentMin,
    required List<String> oosOrderItemIds,
  }) async {
    lastOos = oosOrderItemIds;
    if (oosOrderItemIds.length == 2) pending = [];
  }
}

class FakeRestaurantRepository extends RestaurantRepository {
  FakeRestaurantRepository() : super(ApiClient());

  bool isOpen = true;
  bool pauseFails = false;
  final pauses = <int?>[];

  @override
  Future<RestaurantProfile> fetchProfile() async =>
      RestaurantProfile.fromJson({'restaurant_name': 'ร้าน', 'is_open': isOpen});

  @override
  Future<void> setBusy(bool isBusy, {int? durationMin}) async {
    if (pauseFails) throw Exception('offline');
    pauses.add(durationMin);
    isOpen = !isBusy;
  }
}

class _OfflineApiClient extends ApiClient {
  @override
  late final Dio dio = Dio()
    ..interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) => handler
          .reject(DioException(requestOptions: options, error: 'offline')),
    ));
}

class SilentAlerts implements OrderAlerts {
  @override
  void ring(String orderId) {}
  @override
  void stopFor(String orderId) {}
  @override
  void stopAll() {}
}

void main() {
  late FakeRepository repo;
  late FakeRestaurantRepository shop;
  late ProviderContainer container;

  setUp(() {
    repo = FakeRepository();
    shop = FakeRestaurantRepository();
    pendingOrder = null;
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    container = ProviderContainer(overrides: [
      orderRepositoryProvider.overrideWithValue(repo),
      restaurantRepositoryProvider.overrideWithValue(shop),
      socketServiceProvider.overrideWithValue(SocketService()),
      orderAlertsProvider.overrideWithValue(SilentAlerts()),
      apiClientProvider.overrideWithValue(_OfflineApiClient()),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: OrdersScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// The notifier's timers outlive the widget tree otherwise.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }

  void frame(Map<String, dynamic> event) =>
      container.read(orderProvider.notifier).handleSocketEvent(event);

  group('OrderAnswerBar', () {
    var now = DateTime(2026, 12, 23, 10);
    setUp(() => now = DateTime(2026, 12, 23, 10));

    Future<void> pump(WidgetTester tester, DateTime? acceptBy) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: OrderAnswerBar(
              acceptBy: acceptBy,
              now: () => now,
              onAccept: () {},
              onReject: () {},
            ),
          ),
        ));

    bool enabled(WidgetTester tester) =>
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled &&
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).enabled;

    testWidgets('counts down, turns red, and closes at zero', (tester) async {
      await pump(tester, now.add(const Duration(minutes: 9, seconds: 41)));
      final text = find.text('กรุณาตอบรับภายใน 09:41 นาที');
      expect(text, findsOneWidget);
      final calm = tester.widget<Text>(text).style!.color;
      expect(enabled(tester), isTrue);

      now = now.add(const Duration(minutes: 7, seconds: 41));
      await tester.pump(const Duration(seconds: 1));
      final late = find.text('กรุณาตอบรับภายใน 02:00 นาที');
      expect(tester.widget<Text>(late).style!.color, isNot(calm));
      // Red is for the last two minutes only, or it says nothing by then.
      expect(calm, AppColors.semanticGrayNeutralFgHigh);
      expect(enabled(tester), isTrue);

      now = now.add(const Duration(minutes: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('หมดเวลาตอบรับออเดอร์'), findsOneWidget);
      expect(enabled(tester), isFalse);
    });

    testWidgets('already passed: closed from the start', (tester) async {
      await pump(tester, now.subtract(const Duration(seconds: 1)));
      expect(enabled(tester), isFalse);
    });

    testWidgets('no accept_by: no countdown, buttons work', (tester) async {
      await pump(tester, null);
      expect(find.textContaining('กรุณาตอบรับภายใน'), findsNothing);
      expect(enabled(tester), isTrue);
    });
  });

  testWidgets('a rider on a cooking order shows on its card', (tester) async {
    repo.pending = [
      order('o1', 'PREPARING', {
        'driver_id': 'd1',
        'driver_info': {'full_name': 'สมชาย ใจดี', 'vehicle_plate': '1กข 234'},
      }),
    ];
    await open(tester);
    expect(find.textContaining('มีไรเดอร์รับงานแล้ว'), findsOneWidget);
    expect(find.textContaining('สมชาย ใจดี'), findsOneWidget);
    expect(find.textContaining('1กข 234'), findsOneWidget);

    frame({'type': 'driver_unassigned', 'order_id': 'o1', 'status': 'PREPARING'});
    await tester.pump();
    expect(find.text('กำลังหาไรเดอร์คนใหม่'), findsOneWidget);
    expect(find.textContaining('มีไรเดอร์รับงานแล้ว'), findsNothing);
    await close(tester);
  });

  testWidgets('an order cancelled while it is cooked has to be acknowledged',
      (tester) async {
    repo.pending = [
      order('o1', 'PREPARING', {'accepted_at': '2026-12-23T10:02:00Z'}),
    ];
    await open(tester);
    frame({
      'type': 'order_cancelled',
      'order_id': 'o1',
      'status': 'CANCELLED',
      'cancelled_by': 'admin',
      'reason': 'admin_cancelled',
    });
    await tester.pumpAndSettle();
    Finder onTicket(String text) => find.descendant(
        of: find.byType(OrderNoticeDialog), matching: find.text(text));
    expect(onTicket('ออเดอร์นี้ถูกยกเลิกแล้ว ไม่ต้องเตรียมอาหารต่อ'),
        findsOneWidget);
    expect(onTicket('#o1'), findsOneWidget);
    expect(onTicket('Pad Thai'), findsOneWidget);
    expect(onTicket('Tom Yum'), findsOneWidget);
    expect(onTicket('ผู้ดูแลระบบยกเลิกออเดอร์นี้'), findsOneWidget);
    final accepted = DateTime.utc(2026, 12, 23, 10, 2).toLocal();
    expect(
        onTicket('รับออเดอร์ '
            '${accepted.hour.toString().padLeft(2, '0')}:02 น.'),
        findsOneWidget);

    await tester.tapAt(const Offset(10, 10)); // outside: stays
    await tester.pumpAndSettle();
    expect(find.byType(OrderNoticeDialog), findsOneWidget);

    await tester.tap(find.text('ทิ้งตั๋วนี้ หยุดทำแล้ว'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderNoticeDialog), findsNothing);
    await close(tester);
  });

  testWidgets('two at once are shown one after the other', (tester) async {
    repo.pending = [order('o1', 'PREPARING'), order('o2', 'PREPARING')];
    await open(tester);
    for (final id in ['o1', 'o2']) {
      frame({'type': 'order_cancelled', 'order_id': id, 'status': 'CANCELLED'});
    }
    await tester.pumpAndSettle();
    expect(find.byType(OrderNoticeDialog), findsOneWidget);
    await tester.tap(find.text('ทิ้งตั๋วนี้ หยุดทำแล้ว'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderNoticeDialog), findsOneWidget);
    await tester.tap(find.text('ทิ้งตั๋วนี้ หยุดทำแล้ว'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderNoticeDialog), findsNothing);
    await close(tester);
  });

  testWidgets('a long cancelled order scrolls, its button always in reach',
      (tester) async {
    repo.pending = [
      order('o1', 'PREPARING', {
        'items': [
          for (var i = 0; i < 40; i++)
            {'id': 'i$i', 'name': 'Dish $i', 'quantity': 1, 'notes': 'no chili'},
        ],
      }),
    ];
    await open(tester);
    frame({'type': 'order_cancelled', 'order_id': 'o1', 'status': 'CANCELLED'});
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('ทิ้งตั๋วนี้ หยุดทำแล้ว'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderNoticeDialog), findsNothing);
    await close(tester);
  });

  testWidgets('history says who ended an order, and what they wrote',
      (tester) async {
    repo.history = [
      order('o1', 'CANCELLED', {
        'cancelled_by': 'customer',
        'cancel_reason': 'changed_mind',
        'cancel_note': 'ไปกินข้างนอก',
      }),
    ];
    repo.undelivered = [order('o2', 'EXTERNALLY_DISPATCHED')];
    await open(tester);
    await tester.ensureVisible(find.text('ประวัติ'));
    await tester.tap(find.text('ประวัติ'));
    await tester.pumpAndSettle();
    expect(find.text('ลูกค้ายกเลิก: เปลี่ยนใจ'), findsOneWidget);
    expect(find.textContaining('ไปกินข้างนอก'), findsOneWidget);
    expect(find.text('ส่งต่อให้ผู้ให้บริการขนส่งภายนอก'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a tapped push selects its order in history', (tester) async {
    repo.history = [
      for (var i = 0; i < 12; i++)
        order('o$i', 'DELIVERED',
            {'placed_at': '2026-12-23T10:${59 - i}:00Z'}),
    ];
    await open(tester);
    pendingOrder = const PendingOrder('o9', inHistory: true);
    pendingOpen.notify();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selected-order')), findsOneWidget);
    expect(find.text('o9').hitTestable(), findsOneWidget);
    expect(pendingOrder, isNull);
    await close(tester);
  });

  testWidgets('one already waiting when the screen opens is honoured',
      (tester) async {
    repo.pending = [order('o1', 'PLACED'), order('o2', 'PLACED')];
    pendingOrder = const PendingOrder('o2', inHistory: false);
    await open(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('selected-order')),
            matching: find.text('o2')),
        findsOneWidget);
    await close(tester);
  });

  group('refusing', () {
    testWidgets('sends the chosen reason and note', (tester) async {
      repo.pending = [order('o1', 'PLACED')];
      await open(tester);
      await tester.tap(find.text('ปฏิเสธ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ลูกค้าจะเห็นข้อความนี้'), findsOneWidget);

      // Nothing goes out before a reason is chosen.
      await tester.tap(find.text('ยืนยันปฏิเสธออเดอร์'));
      await tester.pumpAndSettle();
      expect(repo.lastReject, isNull);

      await tester.tap(find.text('ร้านใกล้ปิด'));
      await tester.enterText(find.byType(TextField), ' พรุ่งนี้เปิด 9 โมง ');
      await tester.pump();
      await tester.tap(find.text('ยืนยันปฏิเสธออเดอร์'));
      await tester.pumpAndSettle();
      expect(repo.lastReject,
          {'reason': 'closing_soon', 'note': 'พรุ่งนี้เปิด 9 โมง'});
      await close(tester);
    });

    testWidgets('the note stops at what the backend keeps', (tester) async {
      repo.pending = [order('o1', 'PLACED')];
      await open(tester);
      await tester.tap(find.text('ปฏิเสธ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('อื่นๆ'));
      // 3 code points each, 1 character on screen.
      await tester.enterText(find.byType(TextField), 'ที่' * 400);
      await tester.pump();
      await tester.tap(find.text('ยืนยันปฏิเสธออเดอร์'));
      await tester.pumpAndSettle();
      expect((repo.lastReject!['note'] as String).runes.length, 500);
      await close(tester);
    });

    Future<void> openRefusal(WidgetTester tester) async {
      repo.pending = [order('o1', 'PLACED')];
      await open(tester);
      await tester.tap(find.text('ปฏิเสธ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ออเดอร์เยอะ ทำไม่ทัน'));
      await tester.pump();
    }

    testWidgets('does not pause the shop unless asked', (tester) async {
      await openRefusal(tester);
      expect(find.text('30 นาที'), findsNothing);
      await tester.tap(find.text('ยืนยันปฏิเสธออเดอร์'));
      await tester.pumpAndSettle();
      expect(repo.lastReject, isNotNull);
      expect(shop.pauses, isEmpty);
      await close(tester);
    });

    testWidgets('can pause the shop for a while with it', (tester) async {
      await openRefusal(tester);
      await tester.tap(find.text('พักรับออเดอร์ด้วย'));
      await tester.pump();
      expect(find.text('ปฏิเสธและพักร้าน 30 นาที'), findsOneWidget);
      await tester.tap(find.text('15 นาที'));
      await tester.pump();
      expect(find.textContaining('ร้านเปิดรับเองอีกครั้งเวลา'), findsOneWidget);
      await tester.tap(find.text('ปฏิเสธและพักร้าน 15 นาที'));
      await tester.pumpAndSettle();
      expect(repo.lastReject!['reason'], 'too_busy');
      expect(shop.pauses, [15]);
      expect(container.read(restaurantProfileProvider).value!.status,
          RestaurantStatus.paused);

      shop.isOpen = true; // the backend, when the time is up
      await tester.pump(const Duration(minutes: 16));
      await tester.pump();
      expect(container.read(restaurantProfileProvider).value!.status,
          RestaurantStatus.open);
      await close(tester);
    });

    testWidgets('says so when only the pause failed', (tester) async {
      shop.pauseFails = true;
      await openRefusal(tester);
      await tester.tap(find.text('พักรับออเดอร์ด้วย'));
      await tester.pump();
      await tester.tap(find.text('ปฏิเสธและพักร้าน 30 นาที'));
      await tester.pumpAndSettle();
      expect(repo.lastReject, isNotNull);
      expect(find.text('ปฏิเสธออเดอร์แล้ว แต่พักร้านไม่สำเร็จ'), findsOneWidget);
      await close(tester);
    });

    // The backend opens the shop when a pause ends, also one that was closed.
    testWidgets('a closed shop is not offered a pause', (tester) async {
      shop.isOpen = false;
      await openRefusal(tester);
      expect(find.text('พักรับออเดอร์ด้วย'), findsNothing);
      await close(tester);
    });
  });

  group('out of stock', () {
    Future<void> flag(WidgetTester tester, List<String> items) async {
      repo.pending = [order('o1', 'PREPARING')];
      await open(tester);
      await tester.tap(find.text('ปรับเวลา / ของหมด'));
      await tester.pumpAndSettle();
      for (final item in items) {
        await tester.tap(find.text('1× $item'));
      }
      await tester.pump();
      await tester.tap(find.text('บันทึก'));
      await tester.pumpAndSettle();
    }

    const question = 'อาหารทุกรายการหมด ออเดอร์นี้จะถูกยกเลิก';

    testWidgets('every item asks first, and no means no', (tester) async {
      await flag(tester, ['Pad Thai', 'Tom Yum']);
      expect(find.text(question), findsOneWidget);
      await tester.tap(find.text('กลับไปแก้ไข'));
      await tester.pumpAndSettle();
      expect(repo.lastOos, isNull);
      await close(tester);
    });

    testWidgets('confirmed, the card goes', (tester) async {
      await flag(tester, ['Pad Thai', 'Tom Yum']);
      await tester.tap(find.text('ยกเลิกออเดอร์'));
      await tester.pumpAndSettle();
      expect(repo.lastOos, hasLength(2));
      expect(container.read(orderProvider).preparing, isEmpty);
      await close(tester);
    });

    testWidgets('one item does not ask', (tester) async {
      await flag(tester, ['Pad Thai']);
      expect(find.text(question), findsNothing);
      expect(repo.lastOos, ['o1-a']);
      await close(tester);
    });
  });
}
