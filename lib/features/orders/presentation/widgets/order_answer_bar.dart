import 'dart:async';

import 'package:flutter/material.dart';
import 'package:merchant_app/core/theme/app_colors.dart';
import 'package:merchant_app/core/theme/app_typography.dart';
import 'package:merchant_app/features/orders/providers/order_provider.dart';

/// Accept and refuse, with the time left to do either.
///
/// At zero both buttons close. Taking the order off the board is the backend's
/// doing — `OrderNotifier` reads the list again then.
class OrderAnswerBar extends StatefulWidget {
  const OrderAnswerBar({
    super.key,
    required this.acceptBy,
    required this.onAccept,
    required this.onReject,
    this.now = DateTime.now,
  });

  /// Null when the restaurant has no time limit: no countdown then.
  final DateTime? acceptBy;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final DateTime Function() now;

  @override
  State<OrderAnswerBar> createState() => _OrderAnswerBarState();
}

class _OrderAnswerBarState extends State<OrderAnswerBar> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _startTicking();
  }

  @override
  void didUpdateWidget(OrderAnswerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.acceptBy != widget.acceptBy) _startTicking();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _startTicking() {
    _tick?.cancel();
    if (widget.acceptBy == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_left! <= Duration.zero) timer.cancel();
      setState(() {});
    });
  }

  Duration? get _left => widget.acceptBy?.difference(widget.now());

  static String _clock(Duration left) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(left.inMinutes)}:${two(left.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    final open = left == null || left > Duration.zero;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (left != null) ...[
          _buildCountdown(left),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: open ? widget.onReject : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF64748B),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text(
                  'ปฏิเสธ',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: open ? widget.onAccept : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  elevation: 0,
                ),
                child: const Text(
                  'รับออเดอร์',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCountdown(Duration left) {
    final urgent = left <= OrderNotifier.answerWarning;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: urgent ? AppColors.semanticErrorFgHigh : AppColors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        left > Duration.zero
            ? 'กรุณาตอบรับภายใน ${_clock(left)} นาที'
            : 'หมดเวลาตอบรับออเดอร์',
        textAlign: TextAlign.center,
        style: AppTypography.label2.copyWith(
          color: urgent ? Colors.white : AppColors.semanticGrayNeutralFgHigh,
          fontWeight: FontWeight.bold,
          // Digits of one width, so the text does not shake every second.
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
