import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:finamp/components/padded_custom_scrollview.dart';
import 'package:finamp/components/scrollbar_bump_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

const double _minThumbLength = 72.0;
const double _hitWidth = 40.0;
const double _bottomGap = 8.0;
const Duration _bumpDuration = Duration(milliseconds: 180);
const Duration _hideDelay = Duration(milliseconds: 1200);
const String _logoAsset = 'assets/icon/icon_white_noborder.png';

// Smoothing time while dragging. Lower is snappier, higher is floatier.
const double _glideSeconds = 0.07;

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
  late final Ticker _glide = createTicker(_onGlide);
  Timer? _hideTimer;
  bool _dragging = false;
  double _target = 0;
  Duration _lastTick = Duration.zero;

  @override
  void dispose() {
    _hideTimer?.cancel();
    _glide.dispose();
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

  void _startGlide() {
    if (!_controller.hasClients) return;
    _target = _controller.position.pixels;
    _lastTick = Duration.zero;
    if (!_glide.isActive) _glide.start();
  }

  void _onGlide(Duration elapsed) {
    if (!_controller.hasClients) {
      _glide.stop();
      return;
    }
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastTick = elapsed;
    final pos = _controller.position;
    final target = _target.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final diff = target - pos.pixels;
    if (diff.abs() < 0.5) {
      _controller.jumpTo(target);
      if (!_dragging) _glide.stop();
      return;
    }
    final k = 1 - math.exp(-dt / _glideSeconds);
    _controller.jumpTo(pos.pixels + diff * k);
  }

  void _setDragging(bool value) {
    _dragging = value;
    if (value) {
      _hideTimer?.cancel();
      _fade.forward();
      _bumpController.forward();
      _startGlide();
    } else {
      _bumpController.reverse();
      _scheduleHide();
    }
  }

  void _dragBy(double dy, double maxExtent, double track) {
    if (!_controller.hasClients || track <= 0) return;
    if (!_glide.isActive) _startGlide();
    _target = (_target + dy * maxExtent / track).clamp(0.0, maxExtent);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final padding = MediaQuery.paddingOf(context);
    final topInset = padding.top + kToolbarHeight;
    final bottomInset = padding.bottom + _bottomGap;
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
          child: Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            child: LayoutBuilder(
              builder: (context, constraints) => AnimatedBuilder(
                animation: Listenable.merge([_controller, _tick, _bump, _fade]),
                builder: (context, _) => _buildBar(constraints.maxHeight, scheme),
              ),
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
                      child: Center(
                        child: Image.asset(
                          _logoAsset,
                          width: 14,
                          height: 14,
                          color: scheme.onSurface.withValues(alpha: 0.9),
                          colorBlendMode: BlendMode.srcIn,
                          filterQuality: FilterQuality.high,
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
