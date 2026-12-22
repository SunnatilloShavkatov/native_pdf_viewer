import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_layout.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_zoom.dart';

/// One page at a time; a swipe along [axis] turns the page. While zoomed in, a swipe moves the page instead.
class PdfSinglePages extends PdfPages {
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
  State<PdfSinglePages> createState() => _PdfSinglePagesState();
}

class _PdfSinglePagesState extends PdfPagesState<PdfSinglePages> {
  late final PageController _pages = PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;
  late double _zoom = widget.initialZoom;

  /// The page views built now, by page.
  final Map<int, _PannablePageState> _built = <int, _PannablePageState>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _report();
      }
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _report() {
    final int last = widget.document.pageCount - 1;
    if (last >= 0) {
      widget.onMoved(_page, last == 0 ? 0 : _page / last);
    }
  }

  @override
  void setZoom(double zoom, {required Offset from, required Offset to}) {
    for (final MapEntry<int, _PannablePageState> entry in _built.entries) {
      final Size fit = _fit(entry.key);
      entry.value.rescale(fit * _zoom, fit * zoom, from: from, to: to);
    }
    setState(() => _zoom = zoom);
  }

  @override
  void reveal(int page, {double? x, double y = 0, double alignment = 0, bool animate = false}) {
    unawaited(_reveal(page, Offset(x ?? 0, y), alignment, animate));
  }

  Future<void> _reveal(int page, Offset point, double alignment, bool animate) async {
    if (page != _page) {
      if (animate) {
        await _pages.animateToPage(
          page,
          duration: PdfPagesState.animationDuration,
          curve: PdfPagesState.animationCurve,
        );
      } else {
        _pages.jumpToPage(page);
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    if (mounted) {
      _built[page]?.show(point, _fit(page) * _zoom, alignment, animate: animate);
    }
  }

  @override
  void scrollTo(double progress) => _pages.jumpToPage((progress * (widget.document.pageCount - 1)).round());

  Size _fit(int page) => fitPage(widget.document.pageSize(page), widget.viewport);

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _pages,
    scrollDirection: widget.axis,
    physics: _zoom > pdfMinZoom ? const NeverScrollableScrollPhysics() : widget.physics,
    // Builds the neighbours too, so a swipe shows a rendered page.
    allowImplicitScrolling: true,
    onPageChanged: (int page) {
      _page = page;
      _report();
    },
    itemCount: widget.document.pageCount,
    itemBuilder: (BuildContext context, int page) {
      final Size size = _fit(page) * _zoom;
      return _PannablePage(
        key: ValueKey<int>(page),
        page: page,
        built: _built,
        viewport: widget.viewport,
        size: size,
        physics: widget.physics,
        child: widget.pageBuilder(context, page, size, _zoom),
      );
    },
  );
}

/// A page that scrolls both ways when it is larger than the view.
class _PannablePage extends StatefulWidget {
  const new({
    super.key,
    required this.page,
    required this.built,
    required this.viewport,
    required this.size,
    required this.physics,
    required this.child,
  });

  final int page;

  /// Where the state registers itself while it is alive.
  final Map<int, _PannablePageState> built;
  final Size viewport;
  final Size size;
  final ScrollPhysics? physics;
  final Widget child;

  @override
  State<_PannablePage> createState() => _PannablePageState();
}

class _PannablePageState extends State<_PannablePage> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.built[widget.page] = this;
  }

  @override
  void dispose() {
    if (identical(widget.built[widget.page], this)) {
      widget.built.remove(widget.page);
    }
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  /// Keeps the content under [from] under [to] while the page grows from [oldSize] to [newSize].
  void rescale(Size oldSize, Size newSize, {required Offset from, required Offset to}) {
    void correct(
      ScrollController controller,
      double from,
      double to,
      double viewport,
      double oldExtent,
      double newExtent,
    ) => controller.position.correctPixels(
      zoomedOffset(
        offset: controller.offset,
        from: from,
        to: to,
        viewport: viewport,
        oldExtent: oldExtent,
        newExtent: newExtent,
      ),
    );

    final Size view = widget.viewport;
    correct(_horizontal, from.dx, to.dx, view.width, oldSize.width, newSize.width);
    correct(_vertical, from.dy, to.dy, view.height, oldSize.height, newSize.height);
  }

  /// Scrolls so that [point] of the page (0..1) sits at [alignment] of the view, as far as the page reaches.
  void show(Offset point, Size size, double alignment, {required bool animate}) {
    void move(ScrollController controller, double at, double extent, double viewport) {
      final double end = max(0, extent - viewport);
      movePdfScroll(controller, (at * extent - alignment * viewport).clamp(0, end), animate: animate);
    }

    move(_horizontal, point.dx, size.width, widget.viewport.width);
    move(_vertical, point.dy, size.height, widget.viewport.height);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _horizontal,
    scrollDirection: Axis.horizontal,
    physics: widget.physics,
    child: SingleChildScrollView(
      controller: _vertical,
      physics: widget.physics,
      child: SizedBox(
        width: max(widget.size.width, widget.viewport.width),
        height: max(widget.size.height, widget.viewport.height),
        child: Center(child: widget.child),
      ),
    ),
  );
}
