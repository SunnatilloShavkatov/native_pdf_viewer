import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_destination.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_link.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/pdf_view_controller.dart';
import 'package:native_pdf_viewer/src/text/pdf_text_layer.dart';
import 'package:native_pdf_viewer/src/util/pdf_crop.dart';
import 'package:native_pdf_viewer/src/util/report_error.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_continuous_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_cropped_page.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_layout.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_theme.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_scroll_head.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_shortcuts.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_single_pages.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_tap_details.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_toolbars.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_view_labels.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_viewport.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_zoom.dart';

/// How a [PdfView] arranges the pages.
enum PdfLayoutMode {
  /// All pages in one scrolling list.
  continuous,

  /// One page at a time, turned with a swipe.
  single,

  /// Like an open book: two pages side by side when the view is wider than tall, otherwise the same as [single].
  /// The first page stands alone.
  spread,
}

/// Shows a [PdfDocument]. Text behaves like SelectableText: double tap or long press selects a word,
/// drag the handles to adjust, and use the toolbar to copy, highlight, select all, or clear.
/// Tap a saved highlight to get a delete button, or a link to follow it. Pinch to zoom.
///
/// Fills its parent, so give it a bounded size. Does not dispose [document] or [controller].
///
/// With a mouse, drag to select text and turn the wheel with cmd or ctrl to zoom. A focused view (it takes the focus
/// on a click, and on desktop also when nothing else has it) handles cmd/ctrl with C, A, +, - and 0, and Page Up,
/// Page Down, the arrows and Escape.
///
/// ```dart
/// PdfView(document: document, controller: controller)
/// ```
class PdfView extends StatefulWidget {
  /// Creates a view of an open [document]. The view does not dispose it.
  const new({
    super.key,
    required this.document,
    this.controller,
    this.layoutMode = PdfLayoutMode.continuous,
    this.pageTheme = PdfPageTheme.light,
    this.cropMargins = false,
    this.scrollDirection = Axis.vertical,
    this.initialPage = 0,
    this.initialZoom = pdfMinZoom,
    this.maxZoom = pdfMaxZoom,
    this.doubleTapToZoom = false,
    this.enableTextSelection = true,
    this.showScrollHead = true,
    this.pageSpacing = 12,
    this.highlightColor = const Color(0xFFFFEB3B),
    this.selectionColor = const Color(0xFF2196F3),
    this.searchColor = const Color(0xFFFFC107),
    this.currentSearchColor = const Color(0xFFFF5722),
    this.backgroundColor = const Color(0xFFE0E0E0),
    this.labels = const PdfViewLabels(),
    this.onPageChanged,
    this.onZoomChanged,
    this.onSelectionChanged,
    this.onLinkTap,
    this.onTap,
  }) : assert(initialPage >= 0, 'initialPage is zero-based'),
       assert(maxZoom >= pdfMinZoom, 'maxZoom must be at least 1');

  /// The PDF to show. Open one with [PdfDocument.openFile] and the like, or let a `PdfLoader` do it.
  final PdfDocument document;

  /// Optional. Pass one to navigate, zoom, search, or use the selection from outside the widget.
  final PdfViewController? controller;

  /// How the pages are arranged. Defaults to [PdfLayoutMode.continuous].
  final PdfLayoutMode layoutMode;

  /// Recolors the pages, everything drawn on them and [backgroundColor]. Toolbars follow the `Theme` of
  /// `package:material_ui` instead.
  /// Defaults to [PdfPageTheme.light].
  final PdfPageTheme pageTheme;

  /// Hides the empty margins of the pages, so the text is larger. A page with something in its margins shows them.
  /// Defaults to false.
  final bool cropMargins;

  /// Direction in which the pages follow each other. Defaults to [Axis.vertical].
  final Axis scrollDirection;

  /// Zero-based page shown first, clamped to the last page. Defaults to 0. [onPageChanged] is not called for it. A
  /// later change has an effect only together with a new [document]; use [PdfViewController.jumpToPage] to move.
  final int initialPage;

  /// Zoom at the start. Defaults to 1. A later change has an effect only together with a new [document].
  final double initialZoom;

  /// Largest zoom. Defaults to 4. The smallest is 1, where the page fits the view, or its width in a vertical
  /// [PdfLayoutMode.continuous] list.
  final double maxZoom;

  /// Makes a double tap zoom in and out instead of selecting a word. A long press still selects.
  /// Defaults to false.
  final bool doubleTapToZoom;

  /// Lets the user select text with a long press or a double tap, and then copy or highlight it. Defaults to true.
  ///
  /// When false, saved highlights are still shown and can be tapped to delete them, and [controller] can still select.
  /// This is not a protection of the content: the app can read the text either way.
  final bool enableTextSelection;

  /// Shows a draggable page indicator while the document scrolls. Defaults to true.
  final bool showScrollHead;

  /// Gap between pages in [PdfLayoutMode.continuous], in logical pixels. Defaults to 12.
  final double pageSpacing;

  /// Color used by the toolbar's highlight action. Defaults to yellow. [PdfViewController.highlightSelection] has its
  /// own.
  final Color highlightColor;

  /// Color of the selected text and its handles. Defaults to blue.
  final Color selectionColor;

  /// Color of the search matches. Defaults to amber.
  final Color searchColor;

  /// Color of the search match shown now. Defaults to deep orange.
  final Color currentSearchColor;

  /// Color behind the pages, before [pageTheme] recolors it. Not used with [PdfPageTheme.black]. Defaults to light
  /// grey.
  final Color backgroundColor;

  /// Texts of the toolbars, for example in the language of the app. Defaults to English.
  final PdfViewLabels labels;

  /// Called with the zero-based page when [PdfViewController.currentPage] changes. An animated jump can report the
  /// pages it passes.
  final ValueChanged<int>? onPageChanged;

  /// Called with the zoom while it changes, so many times during a pinch.
  final ValueChanged<double>? onZoomChanged;

  /// Called with the selected text, or null when the selection is cleared.
  final ValueChanged<String?>? onSelectionChanged;

  /// Called when the user taps a web, mail or phone link; the viewer never opens one itself, so without this callback
  /// such a tap does nothing. The address comes from
  /// the PDF, so check it (and ask the user) before opening. Links with other schemes are ignored. Links inside the
  /// document are followed without this callback.
  final ValueChanged<Uri>? onLinkTap;

  /// Called for a tap that had no other effect, for example to show or hide the bars of a reader.
  ///
  /// A tap on a link or a saved highlight, and one that clears the selection or stops moving pages, are not reported.
  /// While a double tap selects a word or zooms, the call waits a moment to see if a second tap follows.
  ///
  /// ```dart
  /// PdfView(document: document, onTap: (details) => setState(() => _showBars = !_showBars))
  /// ```
  final ValueChanged<PdfTapDetails>? onTap;

  @override
  State<PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends State<PdfView> with SingleTickerProviderStateMixin implements PdfViewport {
  /// Zoom a double tap goes to.
  static const double _doubleTapZoom = 2;

  /// One press of a zoom key.
  static const double _keyZoomFactor = 1.25;

  /// Logical pixels an arrow key scrolls.
  static const double _arrowStep = 50;

  /// Share of the view that Page Up and Page Down scroll. The rest stays visible, so the reader keeps the line.
  static const double _pageStep = 0.9;

  /// A trackpad reports small changes of scale also while two fingers only scroll.
  static const double _pinchSlop = 0.02;

  /// The wheel has no end event, so the pages are rendered again once it is quiet for this long.
  static const Duration _wheelSettleDelay = Duration(milliseconds: 150);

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

  /// Part of the pages to show. The whole page until the margins are known.
  Rect _crop = pdfFullPage;

  /// Waits until the pages stand still: they are replaced to crop them, which would stop a swipe.
  bool _isCropWaiting = false;

  /// Where the next arrangement starts, with a point of the whole page. Null for the start of [_page].
  ({int page, PdfAnchor anchor})? _start;

  /// True while two pages are side by side.
  bool _isSpread = false;

  final Map<int, Offset> _pointers = <int, Offset>{};
  bool _isPinching = false;

  /// True when the gesture that is going on, or the last one, was more than a tap: it had a second finger or stopped
  /// the pages. The recognizers of the pages do not see that.
  bool _isTapBlocked = false;

  /// True while the event that stopped the pages is handled.
  bool _hasJustStopped = false;
  double _pinchStartDistance = 0;
  double _pinchStartZoom = pdfMinZoom;
  Offset _pinchCenter = Offset.zero;

  /// True while two fingers zoom on a trackpad. They are not in [_pointers].
  bool _isTrackpadPinching = false;
  double _trackpadStartScale = 1;
  Timer? _wheelSettle;
  final FocusNode _focus = FocusNode(debugLabel: 'PdfView');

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
    unawaited(_updateCrop());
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
      if (documentChanged) {
        _pagesKey = GlobalKey<PdfPagesState<PdfPages>>();
      } else {
        _rearrange();
      }
    }
    if (documentChanged || oldWidget.cropMargins != widget.cropMargins) {
      if (documentChanged) {
        _crop = pdfFullPage;
      }
      unawaited(_updateCrop());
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
    if (oldWidget.enableTextSelection && !widget.enableTextSelection) {
      // Listeners must not rebuild while the view builds.
      scheduleMicrotask(() {
        if (mounted && _controller.selection != null) {
          _controller.clearSelection();
        }
      });
    }
  }

  @override
  void dispose() {
    _detach(widget.controller ?? _ownController);
    _ownController?.dispose();
    _zoomAnimation.dispose();
    _wheelSettle?.cancel();
    _focus.dispose();
    _position.dispose();
    super.dispose();
  }

  void _showDocument() {
    _zoomAnimation.stop();
    final int pageCount = widget.document.pageCount;
    _page = pageCount == 0 ? 0 : widget.initialPage.clamp(0, pageCount - 1);
    _start = null;
    _zoom = _clampZoom(widget.initialZoom);
    _renderZoom = renderZoomFor(_zoom);
  }

  /// A new arrangement starts where the old one is, with its zoom. Call it before a change to the page sizes.
  void _rearrange() {
    // Without a state the last arrangement was never shown, so its start still counts.
    if (_pagesKey.currentState case final PdfPagesState<PdfPages> pages when widget.document.pageCount > 0) {
      final (:int page, :PdfAnchor anchor) = pages.position;
      _start = (page: page, anchor: (page: anchor.page, point: _inWholePage(anchor.page, anchor.point)));
    }
    _pagesKey = GlobalKey<PdfPagesState<PdfPages>>();
  }

  Future<void> _updateCrop() async {
    final PdfDocument document = widget.document;
    final Rect crop = widget.cropMargins ? await document.marginCrop() : pdfFullPage;
    // Without cropping this runs at once, inside didUpdateWidget, where a build follows anyway.
    if (!mounted || document != widget.document || crop == _crop || (crop != pdfFullPage && !widget.cropMargins)) {
      return;
    }
    _isCropWaiting = _pointers.isNotEmpty || _isTrackpadPinching || (_pagesKey.currentState?.isScrolling ?? false);
    if (_isCropWaiting) {
      return;
    }
    setState(() {
      _rearrange();
      _crop = crop;
    });
  }

  /// Size of the shown part of [page], in PDF points.
  Size _pageSize(int page) {
    final Size size = pageSizeOrDefault(widget.document.pageSize(page));
    return Size(size.width * _crop.width, size.height * _crop.height);
  }

  /// Place of the whole [page] around its shown part, which has the size [slot].
  Rect _wholePage(int page, Size slot) => placePage(
    page: pageSizeOrDefault(widget.document.pageSize(page)),
    slot: slot,
    shown: widget.document.shownPartOf(page, _crop),
  );

  /// Opposite of [_inShownPart].
  Offset _inWholePage(int page, Offset point) {
    final Size slot = _pageSize(page);
    final Rect whole = _wholePage(page, slot);
    return Offset(
      (point.dx * slot.width - whole.left) / whole.width,
      (point.dy * slot.height - whole.top) / whole.height,
    );
  }

  /// Moves a point of the whole [page] (0..1) to the part of it that is shown. Outside of 0..1 in a hidden margin.
  Offset _inShownPart(int page, Offset point) {
    final Size slot = _pageSize(page);
    final Rect whole = _wholePage(page, slot);
    return Offset(
      (whole.left + point.dx * whole.width) / slot.width,
      (whole.top + point.dy * whole.height) / slot.height,
    );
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
    void show() {
      final Offset point = _inShownPart(page, Offset(x ?? 0, y));
      _pagesKey.currentState?.reveal(
        page,
        x: x == null ? null : point.dx.clamp(0, 1),
        y: point.dy.clamp(0, 1),
        alignment: alignment,
        animate: animate,
      );
    }

    if (_pagesKey.currentState != null) {
      show();
    } else {
      // Asked before the first layout, or while the view is collapsed.
      _start = (page: page, anchor: (page: page, point: Offset(x ?? 0, y)));
      WidgetsBinding.instance.addPostFrameCallback((_) => show());
    }
  }

  @override
  bool turn(int delta, {required bool animate}) {
    if (_pagesKey.currentState case final PdfPagesState<PdfPages> pages) {
      return pages.turn(_page, delta, animate: animate);
    }
    // Asked before the first layout.
    final int target = (_start?.page ?? _page) + delta;
    if (target < 0 || target >= widget.document.pageCount) {
      return false;
    }
    reveal(target);
    return true;
  }

  @override
  List<int> pagesWith(int page) => _pagesKey.currentState?.pagesWith(page) ?? <int>[page];

  void _onDoubleTapZoom(Offset globalPosition) {
    final Offset? at = _inView(globalPosition);
    if (at == null) {
      return;
    }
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

  Offset? _inView(Offset globalPosition) =>
      (_viewKey.currentContext?.findRenderObject() as RenderBox?)?.globalToLocal(globalPosition);

  void _onPageTap(int page, Offset globalPosition, Offset pagePosition) {
    if (_isTapBlocked) {
      return;
    }
    if (_inView(globalPosition) case final Offset at) {
      widget.onTap?.call(PdfTapDetails(localPosition: at, page: page, pagePosition: pagePosition));
    }
  }

  /// A tap beside the pages. On a page, the gestures of the page win, but moving pages get none.
  void _onOutsideTap(TapUpDetails details) {
    if (_isTapBlocked) {
      return;
    }
    if (_controller.selection != null || _controller.activeHighlightId != null) {
      _controller.clearSelection();
    } else if (_inView(details.globalPosition) case final Offset at) {
      widget.onTap?.call(PdfTapDetails(localPosition: at));
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (event.kind == PointerDeviceKind.mouse) {
      // Not for a finger: it would close the keyboard of a text field next to the view. After the event, because a text
      // field that loses the focus to a click outside hands it to its scope.
      scheduleMicrotask(() {
        if (mounted) {
          _focus.requestFocus();
        }
      });
    }
    // The scroll view hears about the finger first and has already stopped.
    _isTapBlocked = _pointers.length > 1 || _hasJustStopped || (_pagesKey.currentState?.isScrolling ?? false);
    if (_pointers.length == 2) {
      _zoomAnimation.stop();
      _startPinch();
      setState(() => _isPinching = true);
    }
  }

  /// Measures from the two fingers that are down now.
  void _startPinch() {
    _pinchStartDistance = _spread();
    _pinchStartZoom = _zoom;
    _pinchCenter = _center();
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
    } else if (_isPinching && _pointers.length == 2) {
      // A third finger left. The two that stay can be other ones, so the zoom must not jump to their distance.
      _startPinch();
    }
    _cropIfWaiting();
  }

  /// Two fingers on a trackpad scroll and zoom in one gesture. Scrolling is left to the scroll views until they zoom.
  void _onTrackpadUpdate(PointerPanZoomUpdateEvent event) {
    if (!_isTrackpadPinching) {
      if ((event.scale - 1).abs() < _pinchSlop) {
        return;
      }
      _zoomAnimation.stop();
      _pinchStartZoom = _zoom;
      _trackpadStartScale = event.scale;
      setState(() => _isTrackpadPinching = true);
      return;
    }
    final double zoom = zoomForPinch(
      startZoom: _pinchStartZoom,
      startDistance: _trackpadStartScale,
      distance: event.scale,
      maxZoom: widget.maxZoom,
    );
    _applyZoom(zoom, from: event.localPosition, to: event.localPosition + event.localPanDelta);
  }

  void _onTrackpadEnd(PointerPanZoomEndEvent _) {
    if (_isTrackpadPinching) {
      _isTrackpadPinching = false;
      _settleZoom();
    }
    _cropIfWaiting();
  }

  /// Claims the wheel before the scroll views when it should zoom.
  void _onPointerSignal(PointerSignalEvent event) {
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    if (event is PointerScrollEvent && (keyboard.isMetaPressed || keyboard.isControlPressed)) {
      GestureBinding.instance.pointerSignalResolver.register(event, _onZoomWheel);
    }
  }

  void _onZoomWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) {
      return;
    }
    _zoomAnimation.stop();
    final double zoom = _clampZoom(_zoom * exp(-event.scrollDelta.dy / kDefaultMouseScrollToScaleFactor));
    _applyZoom(zoom, from: event.localPosition, to: event.localPosition);
    _wheelSettle?.cancel();
    _wheelSettle = Timer(_wheelSettleDelay, _settleZoom);
  }

  /// Keys that change nothing here are left to the app, for example Escape to close a dialog.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final Size view = _viewKey.currentContext?.size ?? Size.zero;
    final Offset page = (widget.scrollDirection == Axis.vertical ? Offset(0, view.height) : Offset(view.width, 0));
    // A held key repeats faster than the animation runs.
    final bool animate = event is! KeyRepeatEvent;
    switch (keyActionFor(event)) {
      case null:
        return KeyEventResult.ignored;
      case PdfKeyAction.copy:
        if (_controller.selectedText == null) {
          return KeyEventResult.ignored;
        }
        unawaited(_controller.copySelection());
      case PdfKeyAction.selectAll:
        if (!widget.enableTextSelection) {
          return KeyEventResult.ignored;
        }
        unawaited(_selectAll());
      case PdfKeyAction.clearSelection:
        if (_controller.selection == null && _controller.activeHighlightId == null) {
          return KeyEventResult.ignored;
        }
        _controller.clearSelection();
      case PdfKeyAction.zoomIn:
        zoomTo(_zoom * _keyZoomFactor);
      case PdfKeyAction.zoomOut:
        zoomTo(_zoom / _keyZoomFactor);
      case PdfKeyAction.resetZoom:
        zoomTo(pdfMinZoom);
      case PdfKeyAction.pageUp:
        _scrollOrTurn(page * -_pageStep, animate: animate);
      case PdfKeyAction.pageDown:
        _scrollOrTurn(page * _pageStep, animate: animate);
      case PdfKeyAction.scrollUp:
        _scrollOrTurn(const Offset(0, -_arrowStep), animate: animate);
      case PdfKeyAction.scrollDown:
        _scrollOrTurn(const Offset(0, _arrowStep), animate: animate);
      case PdfKeyAction.scrollLeft:
        _scrollOrTurn(const Offset(-_arrowStep, 0), animate: animate);
      case PdfKeyAction.scrollRight:
        _scrollOrTurn(const Offset(_arrowStep, 0), animate: animate);
    }
    return KeyEventResult.handled;
  }

  void _scrollOrTurn(Offset delta, {required bool animate}) {
    final PdfPagesState<PdfPages>? pages = _pagesKey.currentState;
    if (pages != null && widget.document.pageCount > 0 && !pages.scrollBy(delta, animate: animate)) {
      pages.turn(_page, delta.dx + delta.dy > 0 ? 1 : -1, animate: true);
    }
  }

  /// Selects the text of the page with the selection, or of the current page.
  Future<void> _selectAll() async {
    if (_controller.selection != null) {
      _controller.selectAll();
      return;
    }
    final PdfDocument document = widget.document;
    final int page = _page;
    if (document.pageCount == 0) {
      return;
    }
    try {
      final PdfTextLayer layer = await document.textLayer(page);
      if (mounted && document == widget.document && widget.enableTextSelection) {
        _controller.selectPage(page, layer);
      }
    } on Object catch (error, stack) {
      if (mounted && document == widget.document) {
        reportPdfError(error, stack, 'while selecting the text of page $page');
      }
    }
  }

  void _cropIfWaiting() {
    if (_isCropWaiting && _pointers.isEmpty && !_isTrackpadPinching) {
      unawaited(_updateCrop());
    }
  }

  bool _onScrollEnd(ScrollEndNotification _) {
    _hasJustStopped = true;
    scheduleMicrotask(() => _hasJustStopped = false);
    if (_isCropWaiting) {
      // The scroll position still counts as moving here, and the view may be in layout.
      scheduleMicrotask(_cropIfWaiting);
    }
    return false;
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

  Widget _buildPage(BuildContext context, int page, Size size, double zoom) => _crop == pdfFullPage
      ? _buildWholePage(context, page, size, zoom)
      : PdfCroppedPage(
          key: ValueKey<int>(page),
          document: widget.document,
          page: page,
          size: size,
          crop: _crop,
          builder: (Size whole, ValueChanged<Uint8List> onImage) =>
              _buildWholePage(context, page, whole, zoom, onImage: onImage),
        );

  Widget _buildWholePage(BuildContext context, int page, Size size, double zoom, {ValueChanged<Uint8List>? onImage}) =>
      PdfPageView(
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
        enableTextSelection: widget.enableTextSelection,
        onTap: widget.onTap == null ? null : (Offset global, Offset point) => _onPageTap(page, global, point),
        onDoubleTapZoom: widget.doubleTapToZoom ? _onDoubleTapZoom : null,
        onImage: onImage,
      );

  Widget _pages(BuildContext context, BoxConstraints constraints) {
    if (constraints.biggest.isEmpty) {
      // Pages cannot be laid out in a collapsed view. They come back at the same place.
      _rearrange();
      return const SizedBox.expand();
    }
    final bool isSpread = widget.layoutMode == PdfLayoutMode.spread && constraints.maxWidth > constraints.maxHeight;
    if (isSpread != _isSpread) {
      // The device was turned.
      _isSpread = isSpread;
      _rearrange();
    }
    return _arrangement(constraints);
  }

  PdfAnchor? get _startAnchor => switch (_start?.anchor) {
    (:final int page, :final Offset point) => (page: page, point: _inShownPart(page, point)),
    null => null,
  };

  Widget _arrangement(BoxConstraints constraints) => switch (widget.layoutMode) {
    PdfLayoutMode.continuous => PdfContinuousPages(
      key: _pagesKey,
      document: widget.document,
      pageSize: _pageSize,
      viewport: constraints.biggest,
      axis: widget.scrollDirection,
      spacing: widget.pageSpacing,
      initialPage: _start?.page ?? _page,
      initialAnchor: _startAnchor,
      initialZoom: _zoom,
      scrollEnabled: !_isPinching && !_isTrackpadPinching,
      pageBuilder: _buildPage,
      onMoved: _onMoved,
    ),
    PdfLayoutMode.single || PdfLayoutMode.spread => PdfSinglePages(
      key: _pagesKey,
      isSpread: _isSpread,
      document: widget.document,
      pageSize: _pageSize,
      viewport: constraints.biggest,
      axis: widget.scrollDirection,
      spacing: widget.pageSpacing,
      initialPage: _start?.page ?? _page,
      initialAnchor: _startAnchor,
      initialZoom: _zoom,
      scrollEnabled: !_isPinching && !_isTrackpadPinching,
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
                labels: widget.labels,
                onDelete: () async {
                  await controller.deleteActiveHighlight();
                },
                onClose: controller.clearSelection,
              )
            : PdfSelectionToolbar(
                labels: widget.labels,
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
    final ColorFilter? filter = widget.pageTheme.colorFilter;
    final Widget book = ColoredBox(
      color: widget.pageTheme.backgroundFor(widget.backgroundColor),
      // Page geometry is physical, so it does not mirror in a right-to-left app.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Listener(
          // A global key, so the pages keep their state when the filter is added or removed.
          key: _viewKey,
          // Observes pointers without entering the gesture arena, so page gestures keep working.
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerEnd,
          onPointerPanZoomUpdate: _onTrackpadUpdate,
          onPointerPanZoomEnd: _onTrackpadEnd,
          child: NotificationListener<ScrollEndNotification>(
            onNotification: _onScrollEnd,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: widget.onTap == null ? null : _onOutsideTap,
              child: Stack(
                fit: StackFit.passthrough,
                children: <Widget>[
                  LayoutBuilder(builder: _pages),
                  // On top, so it hears about the wheel before the scroll views, and lets everything through to them.
                  Positioned.fill(
                    child: Listener(behavior: HitTestBehavior.translucent, onPointerSignal: _onPointerSignal),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final bool isDesktop = isDesktopPlatform;
    return Focus(
      focusNode: _focus,
      // On a phone the view stays out of the way of a D-pad and a screen reader.
      autofocus: isDesktop,
      skipTraversal: !isDesktop,
      includeSemantics: isDesktop,
      onKeyEvent: _onKey,
      child: Stack(
        children: <Widget>[
          // Not positioned: it gives the stack its size when the parent sets only a maximum, like Scaffold.body.
          if (filter == null) book else ColorFiltered(colorFilter: filter, child: book),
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
