import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

const double kBumpRestWidth = 2.5;
const double kBumpMaxWidth = 22.0;
const double kBumpMaxHeight = 110.0;

/// A thin line at the right edge that swells to the left into a rounded bump.
/// The bump eases into the line at the top and bottom, so it tapers on both sides.
Path bumpPath(Size size, double progress) {
  final w = size.width;
  final h = size.height;
  final bw = lerpDouble(kBumpRestWidth, w, progress)!;
  final nose = w - bw;
  final left = w - kBumpRestWidth;
  return Path()
    ..moveTo(left, 0)
    ..cubicTo(left, h * 0.22, nose, h * 0.28, nose, h * 0.5)
    ..cubicTo(nose, h * 0.72, left, h * 0.78, left, h)
    ..lineTo(w, h)
    ..lineTo(w, 0)
    ..close();
}

class BumpClipper extends CustomClipper<Path> {
  const BumpClipper(this.progress);

  final double progress;

  @override
  Path getClip(Size size) => bumpPath(size, progress);

  @override
  bool shouldReclip(BumpClipper oldClipper) => oldClipper.progress != progress;
}

class ScrollbarBumpPainter extends CustomPainter {
  const ScrollbarBumpPainter({
    required this.progress,
    required this.restColor,
    required this.glassColor,
    required this.borderColor,
  });

  final double progress;
  final Color restColor;
  final Color glassColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = bumpPath(size, progress);
    canvas.drawPath(path, Paint()..color = Color.lerp(restColor, glassColor, progress)!);

    if (progress <= 0) return;

    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.28 * progress),
            Colors.white.withValues(alpha: 0.04 * progress),
          ],
        ).createShader(path.getBounds()),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = borderColor.withValues(alpha: 0.35 * progress),
    );
  }

  @override
  bool shouldRepaint(ScrollbarBumpPainter old) =>
      old.progress != progress ||
      old.restColor != restColor ||
      old.glassColor != glassColor ||
      old.borderColor != borderColor;
}
