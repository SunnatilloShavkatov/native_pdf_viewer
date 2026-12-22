import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_destination.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_link.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/pdf_view_controller.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_continuous_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_scroll_head.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_single_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_toolbars.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_viewport.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_zoom.dart';

/// How a [PdfView] arranges the pages.
enum PdfLayoutMode {
  /// All pages in one scrolling list.
  continuous,

  /// One page at a time, turned with a swipe.
  single,
}

/// Shows a [PdfDocument]. Text behaves like SelectableText: double tap or long press selects a word,
/// drag the handles to adjust, and use the toolbar to copy, highlight, select all, or clear.
/// Tap a saved highlight to delete it, or a link to follow it. Pinch to zoom.
///
/// ```dart
/// PdfView(document: document, controller: controller)
/// ```
class PdfView extends StatefulWidget {
  const new({
    super.key,
    required this.document,
    this.controller,
    this.layoutMode = PdfLayoutMode.continuous,
    this.scrollDirection = Axis.vertical,
    this.initialPage = 0,
    this.initialZoom = pdfMinZoom,
    this.maxZoom = pdfMaxZoom,
    this.doubleTapToZoom = false,
    this.showScrollHead = true,
    this.pageSpacing = 12,
    this.highlightColor = const Color(0xFFFFEB3B),
    this.selectionColor = const Color(0xFF2196F3),
    this.searchColor = const Color(0xFFFFC107),
    this.currentSearchColor = const Color(0xFFFF5722),
    this.backgroundColor = const Color(0xFFE0E0E0),
    this.onPageChanged,
    this.onZoomChanged,
    this.onSelectionChanged,
    this.onLinkTap,
  }) : assert(initialPage >= 0, 'initialPage is zero-based'),
       assert(maxZoom >= pdfMinZoom, 'maxZoom must be at least 1');

  final PdfDocument document;

  /// Optional. Pass one to navigate, zoom, search, or use the selection from outside the widget.
  final PdfViewController? controller;
  final PdfLayoutMode layoutMode;
  final Axis scrollDirection;

  /// Zero-based page and zoom shown first. Later changes have an effect only together with a new [document].
  final int initialPage;
  final double initialZoom;

  /// Largest zoom. The smallest is 1, where the page fits the view.
  final double maxZoom;

  /// Makes a double tap zoom in and out instead of selecting a word. A long press still selects.
  final bool doubleTapToZoom;

  /// Shows a draggable page indicator while the document scrolls.
  final bool showScrollHead;

  /// Gap between pages in [PdfLayoutMode.continuous].
  final double pageSpacing;

  /// Color used by the toolbar's highlight action.
  final Color highlightColor;
  final Color selectionColor;

  /// Colors of the search matches and of the one shown now.
  final Color searchColor;
  final Color currentSearchColor;
  final Color backgroundColor;

  /// Called with the zero-based page.
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<double>? onZoomChanged;

  /// Called with the selected text, or null when the selection is cleared.
  final ValueChanged<String?>? onSelectionChanged;

  /// Called when the user taps a web, mail or phone link; the viewer never opens one itself. The address comes from
  /// the PDF, so check it (and ask the user) before opening. Links with other schemes are ignored. Links inside the
  /// document are followed without this callback.
  final ValueChanged<Uri>? onLinkTap;

  @override
  State<PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends State<PdfView> with SingleTickerProviderStateMixin implements PdfViewport {
  /// Zoom a double tap goes to.
  static const double _doubleTapZoom = 2;

  PdfViewController? _ownController;
  GlobalKey<PdfPagesState<PdfPages>> _pagesKey = GlobalKey<PdfPagesState<PdfPages>>();
  final GlobalKey _viewKey = GlobalKey();
  final ValueNotifier<(int, double)> _position = ValueNotifier<(int, double)>((0, 0));
  late final AnimationController _zoomAnimation;
  VoidCallback? _onZoomTick;

  int _page = 0;
  double _zoom = pdfMinZoom;

  /// Zoom the page images are rendered for. Follows [_zoom] once a gesture ends.
  double _renderZoom = pdfMinZoom;
  String? _selectedText;

  final Map<int, Offset> _pointers = <int, Offset>{};
  bool _isPinching = false;
  double _pinchStartDistance = 0;
  double _pinchStartZoom = pdfMinZoom;
  Offset _pinchCenter = Offset.zero;

  PdfViewController get _controller => widget.controller ?? (_ownController ??= PdfViewController());

  @override
  void initState() {
    super.initState();
    _zoomAnimation = AnimationController(vsync: this, duration: PdfPagesState.animationDuration)
      ..addListener(() => _onZoomTick?.call())
      ..addStatusListener((AnimationStatus status) {
        if (status.isCompleted) {
          _settleZoom();
        }
      });
    _showDocument();
    _attach();
  }

  @override
  void didUpdateWidget(PdfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool documentChanged = oldWidget.document != widget.document;
    if (documentChanged) {
      _showDocument();
    }
    if (documentChanged ||
        oldWidget.layoutMode != widget.layoutMode ||
        oldWidget.scrollDirection != widget.scrollDirection) {
      // A new arrangement starts from the current page and zoom.
      _pagesKey = GlobalKey<PdfPagesState<PdfPages>>();
    }
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller ?? _ownController);
      if (widget.controller != null) {
        _ownController?.dispose();
        _ownController = null;
      }
    }
    if (documentChanged || oldWidget.controller != widget.controller) {
      _attach();
    }
  }

  @override
  void dispose() {
    _detach(widget.controller ?? _ownController);
    _ownController?.dispose();
    _zoomAnimation.dispose();
    _position.dispose();
    super.dispose();
  }

  void _showDocument() {
    _zoomAnimation.stop();
    final int pageCount = widget.document.pageCount;
    _page = pageCount == 0 ? 0 : widget.initialPage.clamp(0, pageCount - 1);
    _zoom = _clampZoom(widget.initialZoom);
    _renderZoom = renderZoomFor(_zoom);
  }

  void _attach() {
    _controller
      ..removeListener(_onControllerChanged)
      ..addListener(_onControllerChanged)
      ..attach(widget.document)
      ..attachViewport(this, page: _page, zoom: _zoom);
  }

  void _detach(PdfViewController? controller) => controller
    ?..removeListener(_onControllerChanged)
    ..detachViewport(this);

  void _onControllerChanged() {
    final String? text = _controller.selectedText;
    if (text != _selectedText) {
      _selectedText = text;
      widget.onSelectionChanged?.call(text);
    }
  }

  double _clampZoom(double zoom) => zoom.clamp(pdfMinZoom, widget.maxZoom);

  /// Scrolling can end while the view is laid out; listeners hear about it after the frame.
  void _onMoved(int page, double progress) {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _onMoved(page, progress);
        }
      });
      return;
    }
    final bool pageChanged = page != _page;
    _page = page;
    _position.value = (page, progress);
    _controller.reportView(page: page, zoom: _zoom);
    if (pageChanged) {
      widget.onPageChanged?.call(page);
    }
  }

  void _applyZoom(double zoom, {required Offset from, required Offset to}) {
    final bool zoomChanged = zoom != _zoom;
    _zoom = zoom;
    _pagesKey.currentState?.setZoom(zoom, from: from, to: to);
    _controller.reportView(page: _page, zoom: zoom);
    if (zoomChanged) {
      widget.onZoomChanged?.call(zoom);
    }
  }

  /// Renders the pages for the final zoom.
  void _settleZoom() => setState(() => _renderZoom = renderZoomFor(_zoom));

  @override
  void zoomTo(double zoom) {
    _zoomAnimation.stop();
    final Offset center = (_viewKey.currentContext?.size ?? Size.zero).center(Offset.zero);
    _applyZoom(_clampZoom(zoom), from: center, to: center);
    _settleZoom();
  }

  @override
  void reveal(int page, {double? x, double y = 0, double alignment = 0, bool animate = false}) {
    void show() => _pagesKey.currentState?.reveal(page, x: x, y: y, alignment: alignment, animate: animate);

    if (_pagesKey.currentState != null) {
      show();
    } else {
      // Asked before the first layout.
      WidgetsBinding.instance.addPostFrameCallback((_) => show());
    }
  }

  void _onDoubleTapZoom(Offset globalPosition) {
    final RenderBox? box = _viewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) {
      return;
    }
    final Offset at = box.globalToLocal(globalPosition);
    final Tween<double> zoom = Tween<double>(
      begin: _zoom,
      end: _zoom > pdfMinZoom ? pdfMinZoom : _clampZoom(_doubleTapZoom),
    );
    _onZoomTick = () =>
        _applyZoom(zoom.transform(PdfPagesState.animationCurve.transform(_zoomAnimation.value)), from: at, to: at);
    _zoomAnimation.forward(from: 0);
  }

  void _onLinkTap(PdfLink link) {
    final PdfDestination? destination = link.destination;
    final Uri? uri = link.uri;
    if (destination != null) {
      _controller.goTo(destination);
    } else if (uri != null) {
      widget.onLinkTap?.call(uri);
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) {
      _zoomAnimation.stop();
      _pinchStartDistance = _spread();
      _pinchStartZoom = _zoom;
      _pinchCenter = _center();
      setState(() => _isPinching = true);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) {
      return;
    }
    _pointers[event.pointer] = event.localPosition;
    if (!_isPinching || _pointers.length != 2) {
      return;
    }
    final double zoom = zoomForPinch(
      startZoom: _pinchStartZoom,
      startDistance: _pinchStartDistance,
      distance: _spread(),
      maxZoom: widget.maxZoom,
    );
    final Offset center = _center();
    _applyZoom(zoom, from: _pinchCenter, to: center);
    _pinchCenter = center;
  }

  void _onPointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_isPinching && _pointers.length < 2) {
      _isPinching = false;
      _settleZoom();
    }
  }

  /// Distance between the two tracked pointers. Only valid while exactly two are down.
  double _spread() {
    final List<Offset> points = _pointers.values.toList();
    return (points[0] - points[1]).distance;
  }

  /// Middle of the two tracked pointers. Only valid while exactly two are down.
  Offset _center() {
    final List<Offset> points = _pointers.values.toList();
    return (points[0] + points[1]) / 2;
  }

  Widget _buildPage(BuildContext context, int page, Size size, double zoom) => PdfPageView(
    key: ValueKey<int>(page),
    document: widget.document,
    controller: _controller,
    page: page,
    size: size,
    pixelWidth: pixelWidthFor(size * (_renderZoom / zoom), MediaQuery.devicePixelRatioOf(context)),
    selectionColor: widget.selectionColor,
    searchColor: widget.searchColor,
    currentSearchColor: widget.currentSearchColor,
    onLinkTap: _onLinkTap,
    onDoubleTapZoom: widget.doubleTapToZoom ? _onDoubleTapZoom : null,
  );

  Widget _pages(BuildContext context, BoxConstraints constraints) => switch (widget.layoutMode) {
    PdfLayoutMode.continuous => PdfContinuousPages(
      key: _pagesKey,
      document: widget.document,
      viewport: constraints.biggest,
      axis: widget.scrollDirection,
      spacing: widget.pageSpacing,
      initialPage: _page,
      initialZoom: _zoom,
      scrollEnabled: !_isPinching,
      pageBuilder: _buildPage,
      onMoved: _onMoved,
    ),
    PdfLayoutMode.single => PdfSinglePages(
      key: _pagesKey,
      document: widget.document,
      viewport: constraints.biggest,
      axis: widget.scrollDirection,
      spacing: widget.pageSpacing,
      initialPage: _page,
      initialZoom: _zoom,
      scrollEnabled: !_isPinching,
      pageBuilder: _buildPage,
      onMoved: _onMoved,
    ),
  };

  Widget _toolbar(PdfViewController controller) {
    final String? highlightId = controller.activeHighlightId;
    if (controller.selection == null && highlightId == null) {
      return const SizedBox.shrink();
    }
    return Positioned(
      left: 0,
      right: 0,
      bottom: 16,
      child: Center(
        child: highlightId != null
            ? PdfHighlightToolbar(
                onDelete: () async {
                  await controller.deleteActiveHighlight();
                },
                onClose: controller.clearSelection,
              )
            : PdfSelectionToolbar(
                onCopy: controller.copySelection,
                onHighlight: () async {
                  await controller.highlightSelection(color: widget.highlightColor.toARGB32());
                },
                onSelectAll: controller.selectAll,
                onClear: controller.clearSelection,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PdfViewController controller = _controller;
    return ColoredBox(
      color: widget.backgroundColor,
      child: Stack(
        children: <Widget>[
          // Page geometry is physical, so it does not mirror in a right-to-left app.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Listener(
              key: _viewKey,
              // Observes pointers without entering the gesture arena, so page gestures keep working.
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerEnd,
              onPointerCancel: _onPointerEnd,
              child: LayoutBuilder(builder: _pages),
            ),
          ),
          if (widget.showScrollHead && widget.document.pageCount > 1)
            Positioned.fill(
              child: PdfScrollHead(
                position: _position,
                pageCount: widget.document.pageCount,
                axis: widget.scrollDirection,
                onDrag: (double progress) => _pagesKey.currentState?.scrollTo(progress),
              ),
            ),
          ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? child) => _toolbar(controller),
          ),
        ],
      ),
    );
  }
}
