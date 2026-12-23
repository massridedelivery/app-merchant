import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:merchant_app/core/theme/app_colors.dart';
import 'package:merchant_app/core/theme/app_typography.dart';
import 'package:merchant_app/core/utils/clock_text.dart';
import 'package:merchant_app/features/orders/models/order.dart';
import 'package:merchant_app/features/orders/providers/order_provider.dart';

/// Something the kitchen must not miss about an order. Closes only on its own
/// button; [show] returns whether that is how it closed.
class OrderNoticeDialog extends StatelessWidget {
  const OrderNoticeDialog({super.key, required this.notice});

  final OrderNotice notice;

  static Future<bool> show(BuildContext context, OrderNotice notice) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        // The ticket covers the whole screen and keeps clear of the edges itself.
        useSafeArea: false,
        builder: (_) => OrderNoticeDialog(notice: notice),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: switch (notice.kind) {
        OrderNoticeKind.stopCooking => _CancelledTicket(order: notice.order),
        OrderNoticeKind.handToCourier => _CourierNotice(order: notice.order),
      },
    );
  }
}

/// The order's kitchen ticket, stamped as cancelled, over the whole screen.
class _CancelledTicket extends StatelessWidget {
  const _CancelledTicket({required this.order});

  final Order order;

  static const _stamp = AppColors.primaryDark;

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF374151),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Text(
                'ออเดอร์นี้ถูกยกเลิกแล้ว ไม่ต้องเตรียมอาหารต่อ',
                textAlign: TextAlign.center,
                style: AppTypography.heading5.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 20),
              Expanded(child: SingleChildScrollView(child: _buildTicket())),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(60),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  'ทิ้งตั๋วนี้ หยุดทำแล้ว',
                  style: AppTypography.heading4.copyWith(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTicket() {
    const ink = AppColors.semanticGrayNeutralFgHigh;
    final acceptedAt = order.acceptedAt;
    final ending = order.endingText;
    final note = order.cancelNote?.trim() ?? '';
    return ClipPath(
      clipper: const _TornEdge(),
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '#${order.shortId}',
                style: AppTypography.heading1.copyWith(color: ink),
              ),
            ),
            if (acceptedAt != null)
              Text(
                'รับออเดอร์ ${clockText(acceptedAt)}',
                style: AppTypography.body2.copyWith(
                  color: AppColors.semanticGrayNeutralFgMidOnWhite,
                ),
              ),
            const _DashedLine(),
            for (final item in order.items) _buildItem(item),
            const SizedBox(height: 12),
            Center(
              child: Transform.rotate(
                angle: -0.12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: _stamp, width: 4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'ยกเลิก',
                    style: AppTypography.heading1.copyWith(color: _stamp),
                  ),
                ),
              ),
            ),
            if (ending != null || note.isNotEmpty) ...[
              const SizedBox(height: 12),
              const _DashedLine(),
              if (ending != null)
                Text(ending, style: AppTypography.label1.copyWith(color: ink)),
              if (note.isNotEmpty)
                Text(note, style: AppTypography.body2.copyWith(color: ink)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildItem(OrderItem item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 40,
            child: Text(
              '${item.quantity}×',
              style: AppTypography.heading4.copyWith(color: AppColors.primary),
            ),
          ),
          Expanded(
            child: Text(
              item.name,
              style: AppTypography.heading4.copyWith(
                color: AppColors.semanticGrayNeutralFgHigh,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Not bad news, so a plain dialog: someone else will collect the food.
class _CourierNotice extends StatelessWidget {
  const _CourierNotice({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      icon: const Icon(
        Icons.local_shipping,
        size: 56,
        color: AppColors.primary,
      ),
      title: Text(
        'ส่งต่อให้ผู้ให้บริการขนส่งภายนอก',
        textAlign: TextAlign.center,
        style: AppTypography.heading5.copyWith(
          color: AppColors.primary,
          fontWeight: FontWeight.w900,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '#${order.shortId}',
            style: AppTypography.heading6.copyWith(
              color: AppColors.semanticGrayNeutralFgHigh,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            order.items.map((i) => '${i.quantity}× ${i.name}').join(', '),
            textAlign: TextAlign.center,
            style: AppTypography.body3.copyWith(
              color: AppColors.semanticGrayNeutralFgMidOnWhite,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'เมื่อมีผู้มารับ ให้ส่งมอบอาหารได้เลย',
            textAlign: TextAlign.center,
            style: AppTypography.body1.copyWith(
              color: AppColors.semanticGrayNeutralFgHigh,
            ),
          ),
        ],
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: const Text(
              'รับทราบ',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }
}

/// Bites half-circles out of the top, as paper torn off a printer.
class _TornEdge extends CustomClipper<Path> {
  const _TornEdge();

  static const _radius = 7.0;

  @override
  Path getClip(Size size) {
    final count = (size.width / (_radius * 4)).floor();
    final step = size.width / count;
    final holes = Path();
    for (var i = 0; i < count; i++) {
      holes.addOval(
        Rect.fromCircle(center: Offset(step * (i + .5), 0), radius: _radius),
      );
    }
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      holes,
    );
  }

  @override
  bool shouldReclip(_TornEdge oldClipper) => false;
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 14),
    child: SizedBox(
      height: 2,
      width: double.infinity,
      child: CustomPaint(painter: _DashPainter()),
    ),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF94A3B8);
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 6, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}
