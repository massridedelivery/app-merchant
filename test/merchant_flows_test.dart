import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/core/network/api_client.dart';
import 'package:merchant_app/core/services/socket_service.dart';
import 'package:merchant_app/features/ads/presentation/screens/ads_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_phone_screen.dart';
import 'package:merchant_app/features/home/presentation/screens/dashboard_screen.dart';
import 'package:merchant_app/features/orders/providers/order_provider.dart';
import 'package:merchant_app/features/finance/presentation/screens/bank_account_screen.dart';
import 'package:merchant_app/features/home/presentation/screens/main_screen.dart';
import 'package:merchant_app/features/menu/presentation/screens/menu_screen.dart';
import 'package:merchant_app/features/orders/presentation/screens/orders_screen.dart';
import 'package:merchant_app/features/restaurant/presentation/screens/opening_hours_screen.dart';
import 'package:merchant_app/main.dart';

import 'support/app_harness.dart';

/// What a merchant does in the app, screen by screen, on the mock backend.
void main() {
  setUpAll(loadAppFonts);

  late RecordingApi api;
  setUp(() => api = RecordingApi());

  Future<void> open(WidgetTester tester, Widget page) async {
    await usePhone(tester);
    await tester.pumpWidget(
        appPage(page, overrides: [apiClientProvider.overrideWithValue(api)]));
    await settle(tester);
  }

  Future<void> openApp(WidgetTester tester, {required bool signedIn}) async {
    await usePhone(tester, signedIn: signedIn);
    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MyApp(),
    ));
    await settle(tester, 4); // the splash holds for two seconds
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 4)); // the OTP countdown is longest
    releasePhone();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(target);
    await settle(tester);
  }

  group('signing in', () {
    Future<void> enterPhone(WidgetTester tester) async {
      await openApp(tester, signedIn: false);
      await tapText(tester, 'เข้าสู่ระบบ');
      await tester.enterText(find.byType(EditableText).first, '0812345678');
      await tester.pump();
      await tapText(tester, 'รับรหัส OTP');
      expect(find.text('ยืนยันตัวตน'), findsOneWidget);
    }

    testWidgets('the right code opens the shop', (tester) async {
      await enterPhone(tester);
      await tester.enterText(find.byType(EditableText).first, '123456');
      await settle(tester);
      expect(find.byType(MainScreen), findsOneWidget);
      await close(tester);
    });

    testWidgets('a wrong code says so and stays', (tester) async {
      await enterPhone(tester);
      await tester.enterText(find.byType(EditableText).first, '111111');
      await settle(tester, 1);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.byType(MainScreen), findsNothing);
      await close(tester);
    });
  });

  group('the signed-in app', () {
    testWidgets('opens every tab', (tester) async {
      await openApp(tester, signedIn: true);
      for (final (tab, content) in [
        ('คำสั่งซื้อ', 'กำลังเตรียม'),
        ('เมนู', 'กลุ่มเมนูและรายการ'),
        ('การเงิน', 'ยอดคงเหลือในระบบ'),
        ('บัญชี', 'เอกสารยืนยันตัวตน'),
        ('หน้าแรก', 'ยอดขายวันนี้'),
      ]) {
        await tapText(tester, tab);
        expect(find.text(content).hitTestable(), findsWidgets, reason: tab);
      }
      await close(tester);
    });

    testWidgets('opens every page of the account tab', (tester) async {
      await openApp(tester, signedIn: true);
      await tapText(tester, 'บัญชี');
      for (final (card, content) in [
        ('ร้าน', 'เลขประจำตัวผู้เสียภาษี'),
        ('เวลาเปิด-ปิด', 'จันทร์'),
        ('เอกสารยืนยันตัวตน', 'อัปโหลด'),
        ('บัญชีธนาคาร', 'บัญชีรับเงิน'),
        ('แจ้งถอนเงิน', 'ถอนทั้งหมด'),
        ('โปรโมทร้านค้า (Ads)', 'การตั้งค่าแคมเปญ'),
      ]) {
        await tapText(tester, card);
        expect(find.text(content), findsWidgets, reason: card);
        await tester.pageBack();
        await settle(tester, 1);
      }
      await close(tester);
    });

    testWidgets('signs out to the welcome screen', (tester) async {
      await openApp(tester, signedIn: true);
      await tapText(tester, 'บัญชี');
      await tapText(tester, 'ออกจากระบบ');
      await tapText(tester, 'ออกจากระบบ'); // the dialog's button
      expect(api.bodies('POST', '/auth/logout'), hasLength(1));
      expect(find.text('สมัครสมาชิกใหม่'), findsOneWidget);
      await close(tester);
    });

    testWidgets('opens the shop from the home tab', (tester) async {
      await openApp(tester, signedIn: true);
      await tapText(tester, 'สถานะ: หยุดชั่วคราว');
      await tapText(tester, 'เปิดให้บริการ');
      await tapText(tester, 'ยืนยัน');
      expect(api.bodies('POST', '/restaurant/open') +
          api.bodies('PUT', '/restaurant/open'), [
        {'is_open': true}
      ]);
      await close(tester);
    });
  });

  group('the menu', () {
    testWidgets('a new category needs a name', (tester) async {
      await open(tester, const MenuScreen());
      await tapText(tester, 'เพิ่มเมนู');
      await tapText(tester, 'เพิ่มหมวดหมู่ใหม่');
      await tapText(tester, 'เพิ่ม');
      expect(find.text('กรุณากรอกชื่อหมวดหมู่'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'ของว่าง');
      await tapText(tester, 'เพิ่ม');
      final sent = api.bodies('POST', '/restaurant/menu/categories');
      expect(sent.single, containsPair('name', 'ของว่าง'));
      expect(find.text('ของว่าง'), findsOneWidget);
      await close(tester);
    });
  });

  group('the bank account', () {
    testWidgets('a number that is too short is not sent', (tester) async {
      await open(tester, const BankAccountScreen());
      await tester.enterText(find.byType(EditableText).first, '12345');
      await tapText(tester, 'บันทึกบัญชี');
      expect(find.text('เลขบัญชีต้องมี 10–15 หลัก'), findsOneWidget);
      expect(api.bodies('PUT', '/restaurant/bank-account'), isEmpty);
      await close(tester);
    });

    testWidgets('a whole number is saved', (tester) async {
      await open(tester, const BankAccountScreen());
      await tester.enterText(find.byType(EditableText).first, '1234567890');
      await tapText(tester, 'บันทึกบัญชี');
      expect(api.bodies('PUT', '/restaurant/bank-account').single,
          containsPair('account_number', '1234567890'));
      await close(tester);
    });
  });

  testWidgets('opening hours save all seven days', (tester) async {
    await open(tester, const OpeningHoursScreen());
    await tapText(tester, 'บันทึก');
    final body = api.bodies('PUT', '/restaurant/hours').single as Map;
    expect(body.values.whereType<List>().single, hasLength(7));
    await close(tester);
  });

  group('opening hours', () {
    /// The shop closes at 23:59, a time the half-hour list does not have.
    void serveHours({required bool fail}) {
      api.dio.interceptors.insert(1, InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method != 'GET' ||
              !options.path.endsWith('/restaurant/hours')) {
            return handler.next(options);
          }
          if (fail) {
            return handler.reject(DioException(requestOptions: options));
          }
          handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
            'timezone': 'Asia/Bangkok',
            'days': [
              for (var d = 0; d < 7; d++)
                {
                  'day_of_week': d,
                  'open_time': '08:15',
                  'close_time': '23:59',
                  'is_closed': false,
                },
            ],
          }));
        },
      ));
    }

    testWidgets('a time off the half hour is saved as it was', (tester) async {
      serveHours(fail: false);
      await open(tester, const OpeningHoursScreen());
      await tapText(tester, 'บันทึก');
      final body = api.bodies('PUT', '/restaurant/hours').single as Map;
      expect((body['days'] as List).first, containsPair('open_time', '08:15'));
      expect((body['days'] as List).first, containsPair('close_time', '23:59'));
      await close(tester);
    });

    testWidgets('hours that did not load cannot be saved over', (tester) async {
      serveHours(fail: true);
      await open(tester, const OpeningHoursScreen());
      expect(find.text('ลองใหม่'), findsOneWidget);
      expect(find.text('จันทร์'), findsNothing);
      expect(find.text('บันทึก'), findsNothing);
      await close(tester);
    });
  });

  testWidgets('a forgotten password leads to signing in with a code',
      (tester) async {
    await openApp(tester, signedIn: false);
    await tapText(tester, 'เข้าสู่ระบบ');
    await tapText(tester, 'เข้าสู่ระบบด้วยอีเมล');
    await tapText(tester, 'ลืมรหัสผ่าน?');
    expect(find.textContaining('065-6924555'), findsOneWidget);
    await tapText(tester, 'เข้าสู่ระบบด้วยรหัส OTP');
    expect(find.text('รับรหัส OTP'), findsOneWidget);
    await close(tester);
  });

  testWidgets('sign-up says it has three steps', (tester) async {
    await open(tester, const AuthPhoneScreen(flow: 'register'));
    expect(find.text('ขั้นตอนที่ 1 จาก 3'), findsOneWidget);
    await close(tester);
  });

  group('the sales of today on the home screen', () {
    void serveEarnings({bool fail = false}) {
      api.dio.interceptors.insert(1, InterceptorsWrapper(
        onRequest: (options, handler) {
          if (!options.path.endsWith('/restaurant/finance/earnings')) {
            return handler.next(options);
          }
          if (fail) {
            return handler.reject(DioException(requestOptions: options));
          }
          handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
            'today': {'gross_food': 1234.0, 'net_earnings': 900.0, 'orders': 17},
          }));
        },
      ));
    }

    testWidgets('come from the earnings, not the profile', (tester) async {
      serveEarnings();
      await openApp(tester, signedIn: true);
      expect(find.text('1234'), findsOneWidget);
      expect(find.text('17 รายการ'), findsOneWidget);
      await close(tester);
    });

    testWidgets('are read again when an order ends', (tester) async {
      await openApp(tester, signedIn: true);
      final orders = ProviderScope.containerOf(
              tester.element(find.byType(DashboardScreen)))
          .read(orderProvider.notifier);
      int reads() => api.bodies('GET', '/restaurant/finance/earnings').length;
      final before = reads();
      orders.handleSocketEvent({
        'type': 'new_food_order',
        'order': {'id': 'o-new', 'status': 'PREPARING'},
      });
      await settle(tester);
      expect(reads(), before);
      orders.handleSocketEvent({
        'type': 'order_delivered',
        'order_id': 'o-new',
        'status': 'DELIVERED',
      });
      await settle(tester);
      expect(reads(), before + 1);
      await close(tester);
    });

    testWidgets('are not shown as zero when they did not load', (tester) async {
      serveEarnings(fail: true);
      await openApp(tester, signedIn: true);
      expect(find.text('0'), findsNothing);
      expect(find.text('-'), findsOneWidget);
      await close(tester);
    });
  });

  testWidgets('nothing on screen is made up or does nothing', (tester) async {
    await openApp(tester, signedIn: true);
    expect(find.text('สำหรับคุณโดยเฉพาะ', skipOffstage: false), findsNothing);
    expect(find.text('9'), findsNothing); // a count of notifications
    await tapText(tester, 'การเงิน');
    expect(find.byIcon(Icons.qr_code_scanner_rounded), findsNothing);
    await tapText(tester, 'บัญชี');
    await tapText(tester, 'ร้าน');
    expect(find.text('เลขประจำตัวผู้เสียภาษี'), findsOneWidget);
    for (final gone in [
      'GrabFood',
      'รหัสร้านค้า',
      'สร้างรหัส OTP',
      'รูปกินที่ร้าน',
      'ประเภทอาหารและการรับรอง',
    ]) {
      expect(find.text(gone, skipOffstage: false), findsNothing, reason: gone);
    }
    await close(tester);
  });

  testWidgets('an ad campaign saves the new budget', (tester) async {
    await open(tester, const AdsScreen());
    await tester.enterText(find.byType(EditableText).first, '750');
    await tapText(tester, 'บันทึกการเปลี่ยนแปลง');
    expect('${api.sent.last.data ?? api.sent[api.sent.length - 2].data}',
        contains('750'));
    expect(find.text('บันทึกแคมเปญแล้ว'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the new-order banner does not cover the refuse button',
      (tester) async {
    final socket = SocketService();
    await usePhone(tester);
    await tester.pumpWidget(appPage(const OrdersScreen(), overrides: [
      apiClientProvider.overrideWithValue(api),
      socketServiceProvider.overrideWithValue(socket),
    ]));
    await settle(tester);
    socket.simulateNewOrder();
    await settle(tester, 1);
    expect(find.byType(SnackBar), findsOneWidget);

    await tester.tap(find.text('ปฏิเสธ').first);
    await settle(tester, 1);
    expect(find.text('ยืนยันปฏิเสธออเดอร์').hitTestable(), findsOneWidget);
    await close(tester);
    socket.dispose();
  });
}
