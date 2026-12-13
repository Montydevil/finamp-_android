import 'package:finamp/components/padded_custom_scrollview.dart';
import 'package:flutter/material.dart';

/// A [PaddedCustomScrollview] with a draggable scroll bar. The thumb is thin at
/// rest and widens while it is being dragged.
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
    return ScrollbarTheme(
      data: ScrollbarTheme.of(context).copyWith(
        thickness: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.dragged) ? 14.0 : 4.0),
        radius: const Radius.circular(8),
      ),
      child: Scrollbar(
        controller: _controller,
        interactive: true,
        child: PaddedCustomScrollview(controller: _controller, slivers: widget.slivers),
      ),
    );
  }
}
