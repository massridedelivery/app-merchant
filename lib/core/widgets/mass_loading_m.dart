import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:merchant_app/core/widgets/mass_logo.dart';

/// Brand loading indicator: the Mass Merchant mark filling left-to-right.
///
/// A faint mark is always visible; red "liquid" with a rippling edge sweeps
/// across it on a seamless loop.
class MassLoadingM extends StatefulWidget {
  const MassLoadingM({
    super.key,
    this.size = 96,
    this.color = const Color(0xFFC0343E),
    this.emptyColor,
    this.duration = const Duration(milliseconds: 2000),
  });

  final double size;
  final Color color;

  /// The unfilled mark. Defaults to [color] at 22% opacity.
  final Color? emptyColor;
  final Duration duration;

  @override
  State<MassLoadingM> createState() => _MassLoadingMState();
}

class _MassLoadingMState extends State<MassLoadingM>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration)..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _mark(Color color) => Image.asset(
        massMarkAsset,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        color: color,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: RepaintBoundary(
        child: Stack(
          alignment: Alignment.topLeft,
          children: [
            _mark(widget.emptyColor ?? widget.color.withValues(alpha: 0.22)),
            ClipPath(clipper: _Liquid(_c), child: _mark(widget.color)),
          ],
        ),
      ),
    );
  }
}

/// The part of the mark already filled: everything left of a rippling edge that
/// sweeps to the right and back.
class _Liquid extends CustomClipper<Path> {
  _Liquid(this.t) : super(reclip: t);

  final Animation<double> t; // 0..1 loop position

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final phase = t.value * 2 * math.pi;
    final progress = (1 - math.cos(phase)) / 2; // seamless breathing
    final level = w * (-0.05 + 1.1 * progress);
    final path = Path()..moveTo(-w, 0);
    for (var i = 0; i <= 64; i++) {
      final y = h * i / 64;
      path.lineTo(level + w * 0.016 * math.sin(y / h * 18.6 + phase), y);
    }
    return path
      ..lineTo(-w, h)
      ..close();
  }

  @override
  bool shouldReclip(_Liquid old) => old.t != t;
}
