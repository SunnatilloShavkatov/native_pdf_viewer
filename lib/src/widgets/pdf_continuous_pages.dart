import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_layout.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_zoom.dart';

/// All pages in one list along [axis]. Zoomed pages also scroll across it.
class PdfContinuousPages extends PdfPages {
  const new({
    super.key,
    required super.document,
    required super.viewport,
    required super.axis,
    required super.spacing,
    required super.initialPage,
    required super.initialZoom,
    required super.scrollEnabled,
    required super.pageBuilder,
    required super.onMoved,
  });

  @override
  State<PdfContinuousPages> createState() => _PdfContinuousPagesState();
}

class _PdfContinuousPagesState extends PdfPagesState<PdfContinuousPages> {
  late PdfPageLayout _layout = _createLayout(widget.initialZoom);
  late final ScrollController _main = ScrollController(initialScrollOffset: _targetOf(widget.initialPage));
  final ScrollController _cross = ScrollController();

  /// Page shown on request and the offset it was shown at. Short pages near the end cannot reach the top of the view,
  /// so until the user scrolls the requested page counts as the current one.
  (int page, double offset)? _revealed;

  bool get _isVertical => widget.axis == Axis.vertical;

  double _mainOf(Offset offset) => _isVertical ? offset.dy : offset.dx;

  double _crossOf(Offset offset) => _isVertical ? offset.dx : offset.dy;

  double get _crossViewport => _isVertical ? widget.viewport.width : widget.viewport.height;

  double get _crossExtent => _crossViewport * _layout.zoom;

  PdfPageLayout _createLayout(double zoom) => PdfPageLayout(
    pageCount: widget.document.pageCount,
    pageSize: widget.document.pageSize,
    viewport: widget.viewport,
    axis: widget.axis,
    zoom: zoom,
    spacing: widget.spacing,
  );

  /// Offset that shows the start of [page], with the gap before it.
  double _targetOf(int page) => _layout.clampOffset(_layout.startOf(page) - widget.spacing);

  @override
  void initState() {
    super.initState();
    _revealed = (widget.initialPage, _targetOf(widget.initialPage));
    _reportAfterFrame();
  }

  @override
  void didUpdateWidget(PdfContinuousPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewport != widget.viewport) {
      final PdfPageLayout old = _layout;
      _layout = _createLayout(old.zoom);
      _main.position.correctPixels(_layout.offsetFrom(old, _main.offset));
      _cross.position.correctPixels(min(_cross.offset, _crossExtent - _crossViewport));
      _reportAfterFrame();
    }
  }

  @override
  void dispose() {
    _main.dispose();
    _cross.dispose();
    super.dispose();
  }

  void _reportAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      _report();
    }
  });

  void _report() {
    if (widget.document.pageCount == 0 || !_main.hasClients) {
      return;
    }
    final ScrollPosition position = _main.position;
    final (int page, double offset)? revealed = _revealed;
    final bool isRevealed = revealed != null && (revealed.$2 - position.pixels).abs() < 1;
    final double end = position.hasContentDimensions ? position.maxScrollExtent : 0;
    widget.onMoved(
      isRevealed ? revealed.$1 : _layout.currentPageAt(position.pixels),
      end <= 0 ? 0 : (position.pixels / end).clamp(0, 1),
    );
  }

  @override
  void setZoom(double zoom, {required Offset from, required Offset to}) {
    final PdfPageLayout old = _layout;
    final double oldCross = _crossExtent;
    setState(() => _layout = _createLayout(zoom));
    _main.position.correctPixels(_layout.offsetFrom(old, _main.offset, from: _mainOf(from), to: _mainOf(to)));
    _cross.position.correctPixels(
      zoomedOffset(
        offset: _cross.offset,
        from: _crossOf(from),
        to: _crossOf(to),
        viewport: _crossViewport,
        oldExtent: oldCross,
        newExtent: _crossExtent,
      ),
    );
    _report();
  }

  @override
  void reveal(int page, {double? x, double y = 0, double alignment = 0, bool animate = false}) {
    final Size size = _layout.sizeOf(page);
    final double? main = _isVertical ? y : x;
    final double? cross = _isVertical ? x : y;
    final double pageMain = _isVertical ? size.height : size.width;
    final double pageCross = _isVertical ? size.width : size.height;
    final double viewMain = _isVertical ? widget.viewport.height : widget.viewport.width;
    final double gap = alignment == 0 ? widget.spacing : 0;

    final double offset = _layout.clampOffset(
      _layout.startOf(page) + (main ?? 0) * pageMain - alignment * viewMain - gap,
    );
    _revealed = (page, offset);
    movePdfScroll(_main, offset, animate: animate);
    if (cross != null) {
      final double inset = (_crossExtent - pageCross) / 2;
      final double target = inset + cross * pageCross - alignment * _crossViewport;
      movePdfScroll(_cross, target.clamp(0, _crossExtent - _crossViewport), animate: animate);
    }
    _report();
  }

  @override
  void scrollTo(double progress) => _main.jumpTo(progress * _main.position.maxScrollExtent);

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _cross,
    scrollDirection: flipAxis(widget.axis),
    physics: widget.physics,
    child: SizedBox(
      width: _isVertical ? _crossExtent : widget.viewport.width,
      height: _isVertical ? widget.viewport.height : _crossExtent,
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification _) {
          _report();
          return false;
        },
        child: ListView.builder(
          controller: _main,
          scrollDirection: widget.axis,
          physics: widget.physics,
          padding: _isVertical ? EdgeInsets.only(top: widget.spacing) : EdgeInsets.only(left: widget.spacing),
          itemCount: widget.document.pageCount,
          itemExtentBuilder: (int page, SliverLayoutDimensions _) =>
              page < widget.document.pageCount ? _layout.extentOf(page) : null,
          itemBuilder: (BuildContext context, int page) => Padding(
            key: ValueKey<int>(page),
            padding: _isVertical ? EdgeInsets.only(bottom: widget.spacing) : EdgeInsets.only(right: widget.spacing),
            child: Center(child: widget.pageBuilder(context, page, _layout.sizeOf(page), _layout.zoom)),
          ),
        ),
      ),
    ),
  );
}
