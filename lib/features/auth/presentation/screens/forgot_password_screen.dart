import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:merchant_app/core/assets/app_icons.dart';
import 'package:merchant_app/core/config/support_contact.dart';
import 'package:merchant_app/core/theme/app_colors.dart';
import 'package:merchant_app/core/theme/app_typography.dart';
import 'package:merchant_app/core/widgets/app_icon.dart';
import 'package:url_launcher/url_launcher.dart';

/// The backend has no way to reset a merchant's password, so this leads to the
/// sign-in that needs none, and to the office for a shop with no phone on file.
class ForgotPasswordScreen extends ConsumerWidget {
  const ForgotPasswordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.watch(supportPhoneProvider).valueOrNull;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const AppIcon(AppIcons.chevronLeftLine,
              size: 20, color: Colors.black),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'ลืมรหัสผ่าน?',
                style: AppTypography.heading3.copyWith(
                  color: AppColors.semanticGrayNeutralFgHigh,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'เข้าสู่ระบบด้วยเบอร์โทรที่ลงทะเบียนร้านไว้ได้เลย '
                'ระบบจะส่งรหัส OTP ให้ ไม่ต้องใช้รหัสผ่าน',
                style: AppTypography.body2.copyWith(
                  color: AppColors.semanticGrayNeutralFgMidOnWhite,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: () {
                  context.go('/welcome'); // where back leads from there
                  context.push('/login/phone');
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  'เข้าสู่ระบบด้วยรหัส OTP',
                  style: AppTypography.label1.copyWith(color: Colors.white),
                ),
              ),
              if (phone != null) ...[
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => launchUrl(Uri(
                      scheme: 'tel',
                      path: phone.replaceAll(RegExp('[^0-9+]'), ''))),
                  child: Text(
                    'ใช้เบอร์เดิมไม่ได้แล้ว โทรหาเรา $phone',
                    textAlign: TextAlign.center,
                    style: AppTypography.label2
                        .copyWith(color: AppColors.primary),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
