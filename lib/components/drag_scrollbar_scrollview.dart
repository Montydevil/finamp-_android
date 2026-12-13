import 'dart:ui' show lerpDouble;

import 'package:finamp/components/padded_custom_scrollview.dart';
import 'package:flutter/material.dart';

const double _restThickness = 3.0;
const double _dragThickness = 8.0;
const double _minThumbLength = 72.0;
const double _touchStripWidth = 40.0;

/// A [PaddedCustomScrollview] with a draggable scroll bar. It replaces the app's
/// default scroll bar, and its thumb is slim at rest and smoothly grows while it
/// is being touched.
class DragScrollbarScrollview extends StatefulWidget {
  const DragScrollbarScrollview({super.key, required this.slivers});

  final List<Widget> slivers;

  @override
  State<DragScrollbarScrollview> createState() => _DragScrollbarScrollviewState();
}

class _DragScrollbarScrollviewState extends State<DragScrollbarScrollview> with SingleTickerProviderStateMixin {
  final ScrollController _controller = ScrollController();
  late final AnimationController _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  int? _activePointer;

  @override
  void dispose() {
    _grow.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.globalToLocal(event.position);
    if (pos.dx >= box.size.width - _touchStripWidth) {
      _activePointer = event.pointer;
      _grow.forward();
    }
  }

  void _onPointerEnd(PointerEvent event) {
    if (_activePointer == event.pointer) {
      _activePointer = null;
      _grow.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final thumbColor = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
    // Switch off the app-wide scroll bar so only this one is drawn.
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerEnd,
        onPointerCancel: _onPointerEnd,
        child: _GrowScrollbar(
          controller: _controller,
          thumbColor: thumbColor,
          grow: _grow,
          child: PaddedCustomScrollview(controller: _controller, slivers: widget.slivers),
        ),
      ),
    );
  }
}

class _GrowScrollbar extends RawScrollbar {
  const _GrowScrollbar({required super.child, required super.controller, super.thumbColor, required this.grow})
    : super(
        interactive: true,
        radius: const Radius.circular(8),
        thickness: _restThickness,
        minThumbLength: _minThumbLength,
      );

  final Animation<double> grow;

  @override
  RawScrollbarState<_GrowScrollbar> createState() => _GrowScrollbarState();
}

class _GrowScrollbarState extends RawScrollbarState<_GrowScrollbar> {
  @override
  void initState() {
    super.initState();
    widget.grow.addListener(updateScrollbarPainter);
  }

  @override
  void updateScrollbarPainter() {
    super.updateScrollbarPainter();
    scrollbarPainter.thickness = lerpDouble(
      _restThickness,
      _dragThickness,
      Curves.easeOutCubic.transform(widget.grow.value),
    )!;
  }

  @override
  void dispose() {
    widget.grow.removeListener(updateScrollbarPainter);
    super.dispose();
  }
}
