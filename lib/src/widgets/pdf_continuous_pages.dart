import 'dart:async';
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
    required super.pageSize,
    required super.viewport,
    required super.axis,
    required super.spacing,
    required super.initialPage,
    required super.initialZoom,
    required super.scrollEnabled,
    required super.pageBuilder,
    required super.onMoved,
    super.initialAnchor,
  });

  @override
  State<PdfContinuousPages> createState() => _PdfContinuousPagesState();
}

class _PdfContinuousPagesState extends PdfPagesState<PdfContinuousPages> {
  late PdfPageLayout _layout = _createLayout(widget.initialZoom);
  late final ScrollController _main = ScrollController(initialScrollOffset: _initialOffset());
  late final ScrollController _cross = ScrollController(initialScrollOffset: _initialCross());

  /// Page shown on request and the offset it was shown at. Short pages near the end cannot reach the top of the view,
  /// so until the user scrolls the requested page counts as the current one.
  (int page, double offset)? _revealed;

  /// Same as [_revealed] while the list still moves there.
  (int page, double offset)? _movingTo;

  bool get _isVertical => widget.axis == Axis.vertical;

  double _mainOf(Offset offset) => _isVertical ? offset.dy : offset.dx;

  double _crossOf(Offset offset) => _isVertical ? offset.dx : offset.dy;

  double get _crossViewport => _isVertical ? widget.viewport.width : widget.viewport.height;

  double get _crossExtent => _crossViewport * _layout.zoom;

  PdfPageLayout _createLayout(double zoom) => PdfPageLayout(
    pageCount: widget.document.pageCount,
    pageSize: widget.pageSize,
    viewport: widget.viewport,
    axis: widget.axis,
    zoom: zoom,
    spacing: widget.spacing,
  );

  double _mainLength(int page) => _mainOf(_layout.sizeOf(page).bottomRight(Offset.zero));

  double _crossLength(int page) => _crossOf(_layout.sizeOf(page).bottomRight(Offset.zero));

  double get _crossEnd => max(0, _crossExtent - _crossViewport);

  /// Starts at the anchor, or shows the start of the first page with the gap before it.
  double _initialOffset() {
    final PdfAnchor anchor = widget.initialAnchor ?? (page: widget.initialPage, point: Offset.zero);
    return _layout.clampOffset(
      _layout.startOf(anchor.page) + _mainOf(anchor.point) * _mainLength(anchor.page) - widget.spacing,
    );
  }

  double _initialCross() {
    final PdfAnchor? anchor = widget.initialAnchor;
    if (anchor == null) {
      return 0;
    }
    final double length = _crossLength(anchor.page);
    return ((_crossExtent - length) / 2 + _crossOf(anchor.point) * length).clamp(0, _crossEnd);
  }

  @override
  ({int page, PdfAnchor anchor}) get position {
    final double offset = _movingTo?.$2 ?? _main.offset;
    final (int page, double offset)? revealed = _revealed;
    final int page = _layout.pageAt(offset + widget.spacing);
    final double main = ((offset + widget.spacing - _layout.startOf(page)) / _mainLength(page)).clamp(0, 1);
    final double length = _crossLength(page);
    final double cross = ((_cross.offset - (_crossExtent - length) / 2) / length).clamp(0, 1);
    return (
      page: revealed != null && (revealed.$2 - offset).abs() < 1 ? revealed.$1 : _layout.currentPageAt(offset),
      anchor: (page: page, point: _isVertical ? Offset(cross, main) : Offset(main, cross)),
    );
  }

  @override
  bool get isScrolling =>
      _main.hasClients && (_main.position.isScrollingNotifier.value || _cross.position.isScrollingNotifier.value);

  @override
  bool turn(int page, int delta, {required bool animate}) => super.turn(_movingTo?.$1 ?? page, delta, animate: animate);

  @override
  void initState() {
    super.initState();
    _revealed = (widget.initialPage, _initialOffset());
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
    final (int, double) target = (page, offset);
    _revealed = target;
    _movingTo = animate ? target : null;
    unawaited(
      movePdfScroll(_main, offset, animate: animate).whenComplete(() {
        if (_movingTo == target) {
          _movingTo = null;
        }
      }),
    );
    if (cross != null) {
      final double inset = (_crossExtent - pageCross) / 2;
      final double at = inset + cross * pageCross - alignment * _crossViewport;
      unawaited(movePdfScroll(_cross, at.clamp(0, _crossEnd), animate: animate));
    }
    _report();
  }

  /// Along the list there is always a next place to scroll to, or an end. Sideways only a zoomed page scrolls.
  @override
  bool scrollBy(Offset delta, {required bool animate}) {
    if (_mainOf(delta) != 0) {
      scrollPdfBy(_main, _mainOf(delta), animate: animate);
      return true;
    }
    scrollPdfBy(_cross, _crossOf(delta), animate: animate);
    return _crossEnd > 0;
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
