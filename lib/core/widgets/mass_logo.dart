import 'package:flutter/material.dart';
import 'package:merchant_app/core/theme/app_colors.dart';

/// The Mass Merchant mark in white on transparent, without the wordmark.
const String massMarkAsset = 'assets/icon/icon_m_mark.png';

/// The logo as the app shows it before sign-in: the mark on a brand-red tile.
class MassLogoTile extends StatelessWidget {
  const MassLogoTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 120,
      height: 120,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryDark, AppColors.primary],
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.35),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Image.asset(
        massMarkAsset,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
