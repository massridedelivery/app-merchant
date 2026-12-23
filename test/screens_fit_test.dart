import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/features/ads/presentation/screens/ads_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_bank_info_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_business_info_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_business_type_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_confirmation_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_email_password_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_personal_info_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/auth_phone_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:merchant_app/features/auth/presentation/screens/welcome_screen.dart';
import 'package:merchant_app/features/finance/presentation/screens/bank_account_screen.dart';
import 'package:merchant_app/features/finance/presentation/screens/finance_screen.dart';
import 'package:merchant_app/features/finance/presentation/screens/withdraw_screen.dart';
import 'package:merchant_app/features/home/presentation/screens/dashboard_screen.dart';
import 'package:merchant_app/features/menu/presentation/screens/menu_screen.dart';
import 'package:merchant_app/features/orders/presentation/screens/orders_screen.dart';
import 'package:merchant_app/features/profile/presentation/screens/profile_screen.dart';
import 'package:merchant_app/features/restaurant/presentation/screens/kyc_documents_screen.dart';
import 'package:merchant_app/features/restaurant/presentation/screens/opening_hours_screen.dart';
import 'package:merchant_app/features/restaurant/models/restaurant_profile.dart';
import 'package:merchant_app/features/restaurant/presentation/screens/store_details_screen.dart';
import 'package:merchant_app/features/restaurant/presentation/screens/store_onboarding_screen.dart';

import 'support/app_harness.dart';

/// Every screen with data on it, on a small phone. A row that does not fit
/// fails the test: Flutter reports the overflow as an error.
///
/// The text on each line proves the screen got past loading.
final Map<String, (Widget, String)> _screens = {
  'welcome': (const WelcomeScreen(), 'สมัครสมาชิกใหม่'),
  'phone login': (const AuthPhoneScreen(flow: 'login'), 'รับรหัส OTP'),
  'register 1, phone': (const AuthPhoneScreen(flow: 'register'), 'รับรหัส OTP'),
  'email login': (const AuthEmailPasswordScreen(), 'ลืมรหัสผ่าน?'),
  'register 2, password': (const AuthEmailPasswordScreen(flow: 'register'), 'ถัดไป'),
  'forgot password': (const ForgotPasswordScreen(), 'เข้าสู่ระบบด้วยรหัส OTP'),
  'register 3, shop': (const AuthBusinessInfoScreen(), 'เลือกหมุดร้านค้าของคุณ'),
  'register 4, type': (const AuthBusinessTypeScreen(), 'เลือกประเภทธุรกิจ'),
  'register 5, person': (const AuthPersonalInfoScreen(), 'วว/ดด/ปปปป'),
  'register 6, bank': (const AuthBankInfoScreen(), 'ข้อมูลธนาคาร'),
  'register 7, terms': (const AuthConfirmationScreen(), 'การยืนยันข้อมูล'),
  'shop set-up': (
    StoreOnboardingScreen(
        profile: RestaurantProfile.fromJson({'restaurant_name': 'New Restaurant'})),
    'บันทึกและเริ่มใช้งาน'
  ),
  'home': (const DashboardScreen(), 'ยอดขายวันนี้'),
  'orders': (const OrdersScreen(), 'รับออเดอร์'),
  'menu': (const MenuScreen(), 'เครื่องดื่ม'),
  'finance': (const FinanceScreen(), 'ยอดคงเหลือในระบบ'),
  'profile': (const ProfileScreen(), 'ออกจากระบบ'),
  'shop details': (const StoreDetailsScreen(), 'เมย์ ใจดี'),
  'opening hours': (const OpeningHoursScreen(), 'บันทึก'),
  'ads': (const AdsScreen(), 'บันทึกการเปลี่ยนแปลง'),
  'bank account': (const BankAccountScreen(), 'บันทึกบัญชี'),
  'withdraw': (const WithdrawScreen(), 'ถอนทั้งหมด'),
  'documents': (const KycDocumentsScreen(), 'อัปโหลด'),
};

void main() {
  setUpAll(loadAppFonts);

  for (final MapEntry(key: name, value: (screen, text)) in _screens.entries) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$name fits at text size $scale', (tester) async {
        await usePhone(tester, textScale: scale);
        await tester.pumpWidget(appPage(screen));
        await settle(tester);

        expect(find.text(text, skipOffstage: false), findsWidgets);

        // Down to the end, so the rows below the fold are laid out too.
        final list = find.byType(Scrollable);
        if (list.evaluate().isNotEmpty) {
          for (var i = 0; i < 6; i++) {
            await tester.drag(list.first, const Offset(0, -500),
                warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 1)); // timers left running
        releasePhone();
      });
    }
  }
}
