import 'dart:ui' show lerpDouble;

import 'package:finamp/components/padded_custom_scrollview.dart';
import 'package:flutter/material.dart';

const double _restThickness = 3.0;
const double _dragThickness = 8.0;

/// A [PaddedCustomScrollview] with a draggable scroll bar. It replaces the app's
/// default scroll bar, and its thumb is slim at rest and smoothly grows while it
/// is being dragged.
class DragScrollbarScrollview extends StatefulWidget {
  const DragScrollbarScrollview({super.key, required this.slivers});

  final List<Widget> slivers;

  @override
  State<DragScrollbarScrollview> createState() => _DragScrollbarScrollviewState();
}

class _DragScrollbarScrollviewState extends State<DragScrollbarScrollview> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thumbColor = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
    // Switch off the app-wide scroll bar so only this one is drawn.
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: _GrowScrollbar(
        controller: _controller,
        thumbColor: thumbColor,
        child: PaddedCustomScrollview(controller: _controller, slivers: widget.slivers),
      ),
    );
  }
}

class _GrowScrollbar extends RawScrollbar {
  const _GrowScrollbar({required super.child, required super.controller, super.thumbColor})
    : super(interactive: true, radius: const Radius.circular(8), thickness: _restThickness);

  @override
  RawScrollbarState<_GrowScrollbar> createState() => _GrowScrollbarState();
}

class _GrowScrollbarState extends RawScrollbarState<_GrowScrollbar> {
  late final AnimationController _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 180))
    ..addListener(updateScrollbarPainter);

  @override
  void updateScrollbarPainter() {
    super.updateScrollbarPainter();
    scrollbarPainter.thickness = lerpDouble(
      _restThickness,
      _dragThickness,
      Curves.easeOutCubic.transform(_grow.value),
    )!;
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    _grow.forward();
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    _grow.reverse();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }
}
