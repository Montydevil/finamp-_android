import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:finamp/components/padded_custom_scrollview.dart';
import 'package:finamp/components/scrollbar_bump_painter.dart';
import 'package:flutter/material.dart';

const double _minThumbLength = 72.0;
const double _hitWidth = 40.0;
const Duration _bumpDuration = Duration(milliseconds: 180);
const Duration _hideDelay = Duration(milliseconds: 1200);
const String _logoAsset = 'assets/icon/icon_white_noborder.png';

class DragScrollbarScrollview extends StatefulWidget {
  const DragScrollbarScrollview({super.key, required this.slivers});

  final List<Widget> slivers;

  @override
  State<DragScrollbarScrollview> createState() => _DragScrollbarScrollviewState();
}

class _DragScrollbarScrollviewState extends State<DragScrollbarScrollview> with TickerProviderStateMixin {
  final ScrollController _controller = ScrollController();
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  late final AnimationController _bumpController = AnimationController(vsync: this, duration: _bumpDuration);
  late final Animation<double> _bump = CurvedAnimation(
    parent: _bumpController,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late final AnimationController _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 200));
  Timer? _hideTimer;
  bool _dragging = false;

  @override
  void dispose() {
    _hideTimer?.cancel();
    _bumpController.dispose();
    _fade.dispose();
    _tick.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDelay, () {
      if (mounted && !_dragging) _fade.reverse();
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification || n is ScrollUpdateNotification) {
      _hideTimer?.cancel();
      _fade.forward();
    } else if (n is ScrollEndNotification && !_dragging) {
      _scheduleHide();
    }
    return false;
  }

  void _setDragging(bool value) {
    _dragging = value;
    if (value) {
      _hideTimer?.cancel();
      _fade.forward();
      _bumpController.forward();
    } else {
      _bumpController.reverse();
      _scheduleHide();
    }
  }

  void _dragBy(double dy, double maxExtent, double track) {
    if (!_controller.hasClients || track <= 0) return;
    final target = (_controller.position.pixels + dy * maxExtent / track).clamp(0.0, maxExtent);
    _controller.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            _tick.value++;
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: PaddedCustomScrollview(controller: _controller, slivers: widget.slivers),
            ),
          ),
        ),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) => AnimatedBuilder(
              animation: Listenable.merge([_controller, _tick, _bump, _fade]),
              builder: (context, _) => _buildBar(constraints.maxHeight, scheme),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBar(double height, ColorScheme scheme) {
    if (!_controller.hasClients || height <= 0) return const SizedBox.shrink();
    final position = _controller.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) return const SizedBox.shrink();

    final maxExtent = position.maxScrollExtent;
    final length = math.min(height, math.max(_minThumbLength, height * height / (height + maxExtent)));
    final track = height - length;
    final lineTop = track > 0 ? (position.pixels / maxExtent).clamp(0.0, 1.0) * track : 0.0;

    final p = _bump.value;
    final bumpHeight = math.min(height, lerpDouble(length, math.max(length, kBumpMaxHeight), p)!);
    final bumpTop = (lineTop - (bumpHeight - length) / 2).clamp(0.0, height - bumpHeight);
    final logoOpacity = ((p - 0.5) / 0.5).clamp(0.0, 1.0);

    return Opacity(
      opacity: _fade.value,
      child: Stack(
        children: [
          Positioned(
            right: 2,
            top: bumpTop,
            width: kBumpMaxWidth,
            height: bumpHeight,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (p > 0.01)
                    ClipPath(
                      clipper: BumpClipper(p),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  CustomPaint(
                    painter: ScrollbarBumpPainter(
                      progress: p,
                      restColor: scheme.onSurface.withValues(alpha: 0.5),
                      glassColor: scheme.onSurface.withValues(alpha: 0.14),
                      borderColor: scheme.onSurface,
                    ),
                  ),
                  if (logoOpacity > 0)
                    Opacity(
                      opacity: logoOpacity,
                      child: Padding(
                        padding: const EdgeInsets.only(right: kBumpRestWidth),
                        child: Center(
                          child: Image.asset(
                            _logoAsset,
                            width: 20,
                            height: 20,
                            color: scheme.onSurface.withValues(alpha: 0.9),
                            colorBlendMode: BlendMode.srcIn,
                            filterQuality: FilterQuality.high,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_fade.value > 0.05)
            Positioned(
              right: 0,
              top: lineTop,
              width: _hitWidth,
              height: length,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragDown: (_) => _setDragging(true),
                onVerticalDragUpdate: (d) => _dragBy(d.delta.dy, maxExtent, track),
                onVerticalDragEnd: (_) => _setDragging(false),
                onVerticalDragCancel: () => _setDragging(false),
              ),
            ),
        ],
      ),
    );
  }
}