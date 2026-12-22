import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Draggable page indicator along the trailing edge. It appears while the document moves and fades out after that.
class PdfScrollHead extends StatefulWidget {
  const new({super.key, required this.position, required this.pageCount, required this.axis, required this.onDrag});

  /// Current page and scroll progress (0..1).
  final ValueListenable<(int page, double progress)> position;
  final int pageCount;
  final Axis axis;

  /// Called with the new progress (0..1) while the head is dragged.
  final ValueChanged<double> onDrag;

  @override
  State<PdfScrollHead> createState() => _PdfScrollHeadState();
}

class _PdfScrollHeadState extends State<PdfScrollHead> {
  static const Size _size = Size(76, 36);
  static const Duration _visibleFor = Duration(milliseconds: 1500);
  static const Duration _fade = Duration(milliseconds: 200);

  Timer? _hideTimer;
  bool _visible = false;

  /// Progress under the finger, or null when the head is not dragged.
  double? _dragged;

  bool get _isVertical => widget.axis == Axis.vertical;

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_onMoved);
  }

  @override
  void didUpdateWidget(PdfScrollHead oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      oldWidget.position.removeListener(_onMoved);
      widget.position.addListener(_onMoved);
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_onMoved);
    _hideTimer?.cancel();
    super.dispose();
  }

  void _onMoved() {
    setState(() => _visible = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_visibleFor, () {
      if (_dragged == null) {
        setState(() => _visible = false);
      }
    });
  }

  void _onDragUpdate(DragUpdateDetails details, double track) {
    final double delta = (_isVertical ? details.delta.dy : details.delta.dx) / track;
    final double progress = ((_dragged ?? widget.position.value.$2) + delta).clamp(0, 1);
    setState(() => _dragged = progress);
    widget.onDrag(progress);
  }

  void _onDragEnd() {
    setState(() => _dragged = null);
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints constraints) {
      final double track = _isVertical ? constraints.maxHeight - _size.height : constraints.maxWidth - _size.width;
      if (track <= 0) {
        return const SizedBox.shrink();
      }
      final (int page, double progress) = widget.position.value;
      final double at = (_dragged ?? progress) * track;
      return Stack(
        children: <Widget>[
          Positioned(
            top: _isVertical ? at : null,
            right: _isVertical ? 4 : null,
            left: _isVertical ? null : at,
            bottom: _isVertical ? null : 4,
            width: _size.width,
            height: _size.height,
            child: IgnorePointer(
              ignoring: !_visible,
              child: AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: _fade,
                child: GestureDetector(
                  onPanStart: (DragStartDetails _) => setState(() => _dragged = progress),
                  onPanUpdate: (DragUpdateDetails details) => _onDragUpdate(details, track),
                  onPanEnd: (DragEndDetails _) => _onDragEnd(),
                  onPanCancel: _onDragEnd,
                  child: _label(context, page),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _label(BuildContext context, int page) {
    final ThemeData theme = Theme.of(context);
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(_size.height / 2),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text('${page + 1} / ${widget.pageCount}', style: theme.textTheme.labelLarge),
          ),
        ),
      ),
    );
  }
}
