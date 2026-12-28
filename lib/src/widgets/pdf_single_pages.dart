import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_layout.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_zoom.dart';

extension on Rect {
  Rect operator *(double scale) => Rect.fromLTRB(left * scale, top * scale, right * scale, bottom * scale);
}

/// One page at a time, or two like an open book; a swipe along [axis] turns the page. While zoomed in, a swipe moves
/// the page instead.
class PdfSinglePages extends PdfPages {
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
    this.isSpread = false,
  });

  /// Shows two pages side by side. The first page stands alone, like a cover, so left and right pages stay together.
  final bool isSpread;

  @override
  State<PdfSinglePages> createState() => _PdfSinglePagesState();
}

class _PdfSinglePagesState extends PdfPagesState<PdfSinglePages> {
  late final PageController _pages = PageController(initialPage: _itemOf(widget.initialPage));
  late int _page = widget.initialPage;
  late double _zoom = widget.initialZoom;

  /// Where the view is turning to on request. Its page becomes the current one also when it is the right page of its
  /// spread, and the next turn starts from it.
  ({int page, PdfAnchor anchor})? _movingTo;

  /// Grows with every request, so an older one does not move a page that a newer one shows.
  int _requests = 0;

  /// The views built now, by item: a page, or a spread.
  final Map<int, _PannablePageState> _built = <int, _PannablePageState>{};

  /// True after the first frame, when a page that is built again starts at its top.
  bool _isAnchorUsed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isAnchorUsed = true;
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

  int get _itemCount => widget.document.pageCount == 0 ? 0 : _itemOf(widget.document.pageCount - 1) + 1;

  int _itemOf(int page) => widget.isSpread ? (page + 1) ~/ 2 : page;

  int _firstPageOf(int item) => widget.isSpread ? max(0, item * 2 - 1) : item;

  /// The current page after the user turned to [item]: its first one. At the end it is the last page of the document,
  /// so that a finished book counts as finished.
  int _pageOf(int item) => item == _itemCount - 1 ? widget.document.pageCount - 1 : _firstPageOf(item);

  @override
  List<int> pagesWith(int page) => <int>[for (final (int shown, Rect _) in _placesIn(_itemOf(page))) shown];

  /// Moves [point] of [page] (0..1) to its item (0..1).
  Offset _inItem(int page, Offset point) {
    final int item = _itemOf(page);
    final Size size = _sizeOf(item);
    final Rect place = _placeOf(page);
    return Offset(
      (place.left + point.dx * place.width) / size.width,
      (place.top + point.dy * place.height) / size.height,
    );
  }

  Rect _placeOf(int page) => _placesIn(_itemOf(page)).firstWhere(((int, Rect) entry) => entry.$1 == page).$2;

  @override
  ({int page, PdfAnchor anchor}) get position {
    if (_movingTo case final ({int page, PdfAnchor anchor}) target) {
      return target;
    }
    if (_zoom <= pdfMinZoom) {
      // The whole item is visible.
      return (page: _page, anchor: (page: _page, point: Offset.zero));
    }
    // The reader looks at the page that takes most of the view, which can be the one beside the current page.
    final int item = _itemOf(_page);
    final Rect view = (_built[item]?.offset ?? Offset.zero) & widget.viewport;
    final Size size = _sizeOf(item) * _zoom;
    final double inset = max(0, (widget.viewport.width - size.width) / 2);
    int page = _page;
    Rect shown = _placeOf(page) * _zoom;
    double visible(Rect place) => min(place.right + inset, view.right) - max(place.left + inset, view.left);
    for (final (int other, Rect place) in _placesIn(item)) {
      if (visible(place * _zoom) > visible(shown) + 0.01) {
        page = other;
        shown = place * _zoom;
      }
    }
    // Outside of 0..1 when the corner of the view is beside the page.
    final Offset corner = view.topLeft - shown.topLeft;
    return (page: page, anchor: (page: page, point: Offset(corner.dx / shown.width, corner.dy / shown.height)));
  }

  /// Pages of [item] with their place in it at zoom 1. They stand next to each other, centered on a line.
  List<(int page, Rect place)> _placesIn(int item) {
    final int first = _firstPageOf(item);
    final List<(int, Size)> sizes = <(int, Size)>[
      (first, _fit(first)),
      if (widget.isSpread && item > 0 && first + 1 < widget.document.pageCount) (first + 1, _fit(first + 1)),
    ];
    final double height = sizes.map(((int, Size) entry) => entry.$2.height).reduce(max);
    double left = 0;
    return <(int, Rect)>[
      for (final (int page, Size size) in sizes)
        (page, Offset((left += size.width) - size.width, (height - size.height) / 2) & size),
    ];
  }

  /// Size of [item] at zoom 1.
  Size _sizeOf(int item) =>
      _placesIn(item).map(((int, Rect) entry) => entry.$2).reduce((Rect a, Rect b) => a.expandToInclude(b)).size;

  void _report() {
    final int last = _itemCount - 1;
    if (last >= 0) {
      widget.onMoved(_page, last == 0 ? 0 : _itemOf(_page) / last);
    }
  }

  @override
  bool turn(int page, int delta, {required bool animate}) {
    final int item = _itemOf(_movingTo?.page ?? page) + delta;
    if (item < 0 || item >= _itemCount) {
      return false;
    }
    // Shows a spread from its left page, whichever page counts as the current one.
    unawaited(_reveal(_firstPageOf(item), Offset.zero, 0, animate, current: _pageOf(item)));
    return true;
  }

  @override
  void setZoom(double zoom, {required Offset from, required Offset to}) {
    for (final MapEntry<int, _PannablePageState> entry in _built.entries) {
      final Size fit = _sizeOf(entry.key);
      entry.value.rescale(fit * _zoom, fit * zoom, from: from, to: to);
    }
    setState(() => _zoom = zoom);
  }

  @override
  void reveal(int page, {double? x, double y = 0, double alignment = 0, bool animate = false}) {
    unawaited(_reveal(page, Offset(x ?? 0, y), alignment, animate));
  }

  /// [current] is the page to report, when it is not [page].
  Future<void> _reveal(int page, Offset point, double alignment, bool animate, {int? current}) async {
    final int reported = current ?? page;
    final int item = _itemOf(page);
    final int request = ++_requests;
    // A new request also replaces a turn that is still running, even back to the page it started from.
    if (_movingTo != null || item != _itemOf(_page)) {
      _movingTo = (page: reported, anchor: (page: page, point: point));
      if (animate) {
        await _pages.animateToPage(
          item,
          duration: PdfPagesState.animationDuration,
          curve: PdfPagesState.animationCurve,
        );
      } else {
        _pages.jumpToPage(item);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted || request != _requests) {
        return;
      }
      _movingTo = null;
      if (item != _itemOf(_page)) {
        // The user stopped the turn.
        return;
      }
    }
    if (reported != _page) {
      _page = reported;
      _report();
    }
    _built[item]?.show(_inItem(page, point), _sizeOf(item) * _zoom, alignment, animate: animate);
  }

  /// The first frame shows the anchor, or the start of the first page, which can be the right one of its spread.
  Offset _initialPointOf(int item) {
    final PdfAnchor anchor = widget.initialAnchor ?? (page: widget.initialPage, point: Offset.zero);
    return !_isAnchorUsed && _itemOf(anchor.page) == item ? _inItem(anchor.page, anchor.point) : Offset.zero;
  }

  @override
  bool get isScrolling =>
      (_pages.hasClients && _pages.position.isScrollingNotifier.value) ||
      _built.values.any((_PannablePageState item) => item.isScrolling);

  /// At the edge of the page a key turns it.
  @override
  bool scrollBy(Offset delta, {required bool animate}) =>
      _movingTo == null && (_built[_itemOf(_page)]?.scrollBy(delta, animate: animate) ?? false);

  @override
  void scrollTo(double progress) => _pages.jumpToPage((progress * (_itemCount - 1)).round());

  Size _fit(int page) => fitPage(
    widget.pageSize(page),
    widget.isSpread ? Size(widget.viewport.width / 2, widget.viewport.height) : widget.viewport,
  );

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _pages,
    scrollDirection: widget.axis,
    physics: _zoom > pdfMinZoom ? const NeverScrollableScrollPhysics() : widget.physics,
    // Builds the neighbours too, so a swipe shows a rendered page.
    allowImplicitScrolling: true,
    onPageChanged: (int item) {
      final int? requested = _movingTo?.page;
      _page = requested != null && _itemOf(requested) == item ? requested : _pageOf(item);
      _report();
    },
    itemCount: _itemCount,
    itemBuilder: (BuildContext context, int item) => _PannablePage(
      key: ValueKey<int>(item),
      item: item,
      built: _built,
      viewport: widget.viewport,
      size: _sizeOf(item) * _zoom,
      physics: widget.physics,
      initialPoint: _initialPointOf(item),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (int page, Rect place) in _placesIn(item))
            widget.pageBuilder(context, page, place.size * _zoom, _zoom),
        ],
      ),
    ),
  );
}

/// A page or a spread that scrolls both ways when it is larger than the view.
class _PannablePage extends StatefulWidget {
  const new({
    super.key,
    required this.item,
    required this.built,
    required this.viewport,
    required this.size,
    required this.physics,
    required this.initialPoint,
    required this.child,
  });

  final int item;

  /// Where the state registers itself while it is alive.
  final Map<int, _PannablePageState> built;
  final Size viewport;
  final Size size;
  final ScrollPhysics? physics;

  /// Point of the item (0..1) at the top left of the view at first.
  final Offset initialPoint;
  final Widget child;

  @override
  State<_PannablePage> createState() => _PannablePageState();
}

class _PannablePageState extends State<_PannablePage> {
  late final ScrollController _horizontal = ScrollController(
    initialScrollOffset: _offsetAt(widget.initialPoint.dx, widget.size.width, widget.viewport.width),
  );
  late final ScrollController _vertical = ScrollController(
    initialScrollOffset: _offsetAt(widget.initialPoint.dy, widget.size.height, widget.viewport.height),
  );

  static double _offsetAt(double at, double extent, double viewport) =>
      (at * extent).clamp(0, max(0, extent - viewport));

  /// How far the item is scrolled.
  Offset get offset => Offset(_horizontal.offset, _vertical.offset);

  @override
  void initState() {
    super.initState();
    widget.built[widget.item] = this;
  }

  @override
  void dispose() {
    if (identical(widget.built[widget.item], this)) {
      widget.built.remove(widget.item);
    }
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  bool get isScrolling =>
      _horizontal.position.isScrollingNotifier.value || _vertical.position.isScrollingNotifier.value;

  bool scrollBy(Offset delta, {required bool animate}) => delta.dx != 0
      ? scrollPdfBy(_horizontal, delta.dx, animate: animate)
      : scrollPdfBy(_vertical, delta.dy, animate: animate);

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

  /// Scrolls so that [point] of the item (0..1) sits at [alignment] of the view, as far as the page reaches.
  void show(Offset point, Size size, double alignment, {required bool animate}) {
    void move(ScrollController controller, double at, double extent, double viewport) {
      final double end = max(0, extent - viewport);
      unawaited(movePdfScroll(controller, (at * extent - alignment * viewport).clamp(0, end), animate: animate));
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
