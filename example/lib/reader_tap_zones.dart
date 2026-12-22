import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

/// Turns pages with a tap near the left or right edge and reports taps elsewhere.
///
/// It only watches pointers, so swipes, zoom, links and text selection of the `PdfView` in [child] keep working.
class ReaderTapZones extends StatefulWidget {
  const new({
    super.key,
    required this.controller,
    required this.turnsPages,
    required this.onCenterTap,
    required this.child,
  });

  final PdfViewController controller;

  /// False when the pages scroll; then a tap at the edge is like any other.
  final bool turnsPages;
  final VoidCallback onCenterTap;
  final Widget child;

  @override
  State<ReaderTapZones> createState() => _ReaderTapZonesState();
}

class _ReaderTapZonesState extends State<ReaderTapZones> {
  /// About the margin of a book page, so the zones rarely cover text or links.
  static const double _edgeShare = 0.12;
  static const double _minEdge = 48;

  /// A bit longer than the page waits, so a double tap, a link or a highlight wins over the center tap.
  static const Duration _centerDelay = Duration(milliseconds: 350);

  /// The only finger down, while its touch can still become a tap.
  PointerDownEvent? _down;
  int _pointers = 0;
  Timer? _centerTimer;

  /// Runs after a page turn. Fast taps then turn more pages instead of being a double tap on the page.
  Timer? _turnTimer;
  bool _isTurning = false;

  bool get _hasSelection => widget.controller.selection != null || widget.controller.activeHighlightId != null;

  @override
  void dispose() {
    _centerTimer?.cancel();
    _turnTimer?.cancel();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers++;
    final bool isSecondTap = _centerTimer?.isActive ?? false;
    _centerTimer?.cancel();
    // A tap while something is selected only clears the selection.
    _down = _pointers == 1 && !isSecondTap && !_hasSelection ? event : null;
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers = max(0, _pointers - 1);
    final PointerDownEvent? down = _down;
    _down = null;
    if (down == null ||
        (event.position - down.position).distance > kTouchSlop ||
        event.timeStamp - down.timeStamp >= kLongPressTimeout) {
      return;
    }
    if (!_turnPage(event.localPosition.dx)) {
      final int page = widget.controller.currentPage;
      _centerTimer = Timer(_centerDelay, () => _onCenterTap(page));
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers = max(0, _pointers - 1);
    _down = null;
  }

  /// Returns false when the tap is not at an edge, or there is no page to turn to.
  bool _turnPage(double x) {
    if (!widget.turnsPages || widget.controller.zoom > 1) {
      return false;
    }
    final double width = context.size!.width;
    final double edge = max(_minEdge, width * _edgeShare);
    final bool turned =
        (x < edge && widget.controller.previousPage()) || (x > width - edge && widget.controller.nextPage());
    if (turned) {
      _turnTimer?.cancel();
      _turnTimer = Timer(kDoubleTapTimeout, () => setState(() => _isTurning = false));
      setState(() => _isTurning = true);
    }
    return turned;
  }

  /// [page] is the page that was tapped. When it changed, the tap followed a link.
  void _onCenterTap(int page) {
    if (!_hasSelection && widget.controller.currentPage == page) {
      widget.onCenterTap();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _onPointerDown,
    onPointerUp: _onPointerUp,
    onPointerCancel: _onPointerCancel,
    child: AbsorbPointer(absorbing: _isTurning, child: widget.child),
  );
}
