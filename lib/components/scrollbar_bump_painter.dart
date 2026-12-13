import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

const double kBumpRestWidth = 3.0;
const double kBumpMaxWidth = 34.0;
const double kBumpMaxHeight = 96.0;

/// Shape of the scroll bar: a thin line at the right edge of [size] that
/// widens to the left into a rounded bump as [progress] goes from 0 to 1.
RRect bumpRRect(Size size, double progress) {
  final width = lerpDouble(kBumpRestWidth, size.width, progress)!;
  final radius = (width < size.height ? width : size.height) / 2;
  const edge = Radius.circular(kBumpRestWidth / 2);
  return RRect.fromLTRBAndCorners(
    size.width - width,
    0,
    size.width,
    size.height,
    topLeft: Radius.circular(radius),
    bottomLeft: Radius.circular(radius),
    topRight: edge,
    bottomRight: edge,
  );
}

/// Clips a backdrop blur to the bump shape.
class BumpClipper extends CustomClipper<Path> {
  const BumpClipper(this.progress);

  final double progress;

  @override
  Path getClip(Size size) => Path()..addRRect(bumpRRect(size, progress));

  @override
  bool shouldReclip(BumpClipper oldClipper) => oldClipper.progress != progress;
}

/// Paints the line / frosted bump: a translucent tint, a soft highlight and a
/// thin rim. The blur itself is done by a BackdropFilter behind this painter.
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
    final rrect = bumpRRect(size, progress);
    canvas.drawRRect(rrect, Paint()..color = Color.lerp(restColor, glassColor, progress)!);

    if (progress <= 0) return;

    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.28 * progress),
            Colors.white.withValues(alpha: 0.04 * progress),
          ],
        ).createShader(rrect.outerRect),
    );

    canvas.drawRRect(
      rrect.deflate(0.5),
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
