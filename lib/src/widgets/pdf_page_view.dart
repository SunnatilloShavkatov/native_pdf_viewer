import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_link.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/pdf_view_controller.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_match.dart';
import 'package:native_pdf_viewer/src/text/pdf_glyph_search.dart';
import 'package:native_pdf_viewer/src/text/pdf_text_layer.dart';
import 'package:native_pdf_viewer/src/util/report_error.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_overlay_painter.dart';

/// One page: the rendered image, SelectableText-like selection (double tap or long press to select a word,
/// drag the handles to adjust; a mouse also selects by dragging), and saved highlights, search matches and links on
/// top. Tapping a highlight picks it for deletion.
class PdfPageView extends StatefulWidget {
  const new({
    super.key,
    required this.document,
    required this.controller,
    required this.page,
    required this.size,
    required this.pixelWidth,
    required this.selectionColor,
    required this.searchColor,
    required this.currentSearchColor,
    required this.onLinkTap,
    this.enableTextSelection = true,
    this.onTap,
    this.onDoubleTapZoom,
    this.onImage,
  });

  final PdfDocument document;
  final PdfViewController controller;
  final int page;

  /// Size of the page in logical pixels.
  final Size size;

  /// Width of the rendered image in physical pixels.
  final int pixelWidth;
  final Color selectionColor;
  final Color searchColor;
  final Color currentSearchColor;
  final ValueChanged<PdfLink> onLinkTap;

  /// When false, gestures select no text. Saved highlights and links can still be tapped.
  final bool enableTextSelection;

  /// Called for a tap that had no other effect, with its global position and its position on the page (0..1).
  final void Function(Offset globalPosition, Offset pagePosition)? onTap;

  /// Called with the global position of a double tap. When null, a double tap selects a word.
  final ValueChanged<Offset>? onDoubleTapZoom;

  /// Called with every image of the page that is shown.
  final ValueChanged<Uint8List>? onImage;

  @override
  State<PdfPageView> createState() => _PdfPageViewState();
}

class _PdfPageViewState extends State<PdfPageView> {
  static const double _handleSize = 24;
  static const double _handleDot = 12;

  /// A page that leaves the screen sooner is never loaded, so a fast scroll does not queue work for every page it
  /// passes.
  static const Duration _loadDelay = Duration(milliseconds: 50);

  Timer? _loadTimer;
  Uint8List? _image;
  bool _imageFailed = false;
  PdfTextLayer? _layer;
  List<PdfLink> _links = const <PdfLink>[];

  /// Grow with every load, so a result for a page or size we no longer show is dropped.
  int _pageRequest = 0;
  int _imageRequest = 0;

  final GlobalKey _pageKey = GlobalKey();
  TapDownDetails? _lastTap;

  /// Glyph index that stays put while a selection handle is dragged.
  int? _dragFixed;
  PdfSelection? _pressedWord;

  /// Everything but a mouse. Holding a mouse button still must not select a word: the drag that follows selects.
  static final Set<PointerDeviceKind> _longPressDevices = PointerDeviceKind.values.toSet()
    ..remove(PointerDeviceKind.mouse);
  static const Set<PointerDeviceKind> _mouse = <PointerDeviceKind>{PointerDeviceKind.mouse};

  /// Glyph where a mouse drag began, or null when none is going on.
  int? _mouseAnchor;

  /// False until a mouse drag reaches text, so that a drag in an empty margin selects nothing.
  bool _isMouseSelecting = false;
  MouseCursor _cursor = MouseCursor.defer;

  /// Boxes of the search matches on this page, computed once per result list.
  List<PdfTextMatch> _matches = const <PdfTextMatch>[];
  List<List<Rect>> _matchRects = const <List<Rect>>[];

  @override
  void initState() {
    super.initState();
    _loadPage();
  }

  @override
  void didUpdateWidget(PdfPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document != widget.document || oldWidget.page != widget.page) {
      _loadPage();
    } else if (oldWidget.pixelWidth != widget.pixelWidth && !(_loadTimer?.isActive ?? false)) {
      unawaited(_loadImage());
    }
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
    super.dispose();
  }

  void _loadPage() {
    _pageRequest++;
    _imageRequest++;
    _image = null;
    _imageFailed = false;
    _layer = null;
    _links = const <PdfLink>[];
    _mouseAnchor = null;
    _isMouseSelecting = false;
    _cursor = MouseCursor.defer;
    _matches = const <PdfTextMatch>[];
    _matchRects = const <List<Rect>>[];
    _loadTimer?.cancel();
    if (widget.document.isPageRendered(widget.page, width: widget.pixelWidth)) {
      _loadContents();
    } else {
      _loadTimer = Timer(_loadDelay, _loadContents);
    }
  }

  void _loadContents() => unawaited(_loadImageThenParts());

  /// The native side works on one thing at a time, so the image goes first. A page that is turned before its image is
  /// ready does not extract its text at all.
  Future<void> _loadImageThenParts() async {
    final int request = _pageRequest;
    await _loadImage();
    if (!mounted || request != _pageRequest) {
      return;
    }
    unawaited(
      _loadPart('extracting the text layer', widget.document.textLayer, (PdfTextLayer layer) => _layer = layer),
    );
    unawaited(_loadPart('reading the links', widget.document.links, (List<PdfLink> links) => _links = links));
  }

  /// The previous image stays on screen, stretched, until the new one is ready.
  Future<void> _loadImage() async {
    final int request = ++_imageRequest;
    Uint8List? image;
    try {
      image = await widget.document.renderPage(widget.page, width: widget.pixelWidth);
    } on Object catch (error, stack) {
      if (mounted && request == _imageRequest) {
        reportPdfError(error, stack, 'while rendering page ${widget.page}');
      }
    }
    if (mounted && request == _imageRequest) {
      setState(() {
        // A page that was shown before stays readable when only the sharper image failed.
        _image = image ?? _image;
        _imageFailed = _image == null;
      });
      if (image != null) {
        widget.onImage?.call(image);
      }
    }
  }

  /// Loads a part the page can be shown without, so a failure is only reported.
  Future<void> _loadPart<T>(String action, Future<T> Function(int page) load, ValueChanged<T> show) async {
    final int request = _pageRequest;
    final int page = widget.page;
    try {
      final T value = await load(page);
      if (mounted && request == _pageRequest) {
        setState(() => show(value));
      }
    } on Object catch (error, stack) {
      if (mounted && request == _pageRequest) {
        reportPdfError(error, stack, 'while $action of page $page');
      }
    }
  }

  void _onTapUp(TapUpDetails details) {
    final Offset point = _normalize(details.localPosition);
    for (final PdfHighlight highlight in widget.document.highlightsForPage(widget.page)) {
      if (highlight.rects.any((Rect rect) => rect.contains(point))) {
        widget.controller.selectHighlight(highlight.id);
        return;
      }
    }
    final bool hadSelection = widget.controller.selection != null || widget.controller.activeHighlightId != null;
    widget.controller.clearSelection();
    for (final PdfLink link in _links) {
      if (link.rect.contains(point)) {
        widget.onLinkTap(link);
        return;
      }
    }
    if (!hadSelection) {
      widget.onTap?.call(details.globalPosition, point);
    }
  }

  void _onDoubleTap() {
    final TapDownDetails? tap = _lastTap;
    if (tap == null) {
      return;
    }
    final ValueChanged<Offset>? zoom = widget.onDoubleTapZoom;
    if (zoom != null) {
      zoom(tap.globalPosition);
    } else {
      _selectWordAt(tap.localPosition);
    }
  }

  void _selectWordAt(Offset local) {
    final PdfTextLayer? layer = _layer;
    final int? index = layer?.indexAt(_normalize(local));
    if (layer != null && index != null) {
      widget.controller.selectWord(widget.page, layer, index);
    }
  }

  void _onLongPressStart(LongPressStartDetails details) {
    _selectWordAt(details.localPosition);
    final PdfSelection? selection = widget.controller.selection;
    _pressedWord = selection?.page == widget.page ? selection : null;
  }

  /// Extends the selection word by word. The word pressed first always stays selected.
  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    final PdfSelection? pressed = _pressedWord;
    final PdfTextLayer? layer = _layer;
    final int? index = layer?.indexAt(_normalize(details.localPosition));
    if (pressed == null || layer == null || index == null) {
      return;
    }
    final (int start, int end) = layer.wordBounds(index);
    if (start < pressed.start) {
      widget.controller.dragSelectionEdge(pressed.end, start);
    } else {
      widget.controller.dragSelectionEdge(pressed.start, max(end, pressed.end));
    }
  }

  void _onMouseDragStart(DragStartDetails details) {
    final PdfTextLayer? layer = _layer;
    final Offset point = _normalize(details.localPosition);
    _isMouseSelecting = false;
    _mouseAnchor = layer == null ? null : glyphNearest(layer, point);
    if (layer?.indexAt(point) == null) {
      widget.controller.clearSelection();
    } else {
      _startMouseSelection();
    }
  }

  void _startMouseSelection() {
    if ((_layer, _mouseAnchor) case (final PdfTextLayer layer, final int anchor)) {
      _isMouseSelecting = true;
      widget.controller.startSelection(widget.page, layer, anchor);
    }
  }

  void _onMouseDragUpdate(DragUpdateDetails details) {
    final PdfTextLayer? layer = _layer;
    final RenderBox? box = _pageKey.currentContext?.findRenderObject() as RenderBox?;
    if (_mouseAnchor == null || layer == null || box == null) {
      return;
    }
    // Not the local position: the wheel can scroll the page during the drag.
    final int? index = glyphNearest(layer, _normalize(box.globalToLocal(details.globalPosition)));
    if (index == null) {
      return;
    }
    if (!_isMouseSelecting && index != _mouseAnchor) {
      _startMouseSelection();
    }
    if (_isMouseSelecting && widget.controller.selection?.page == widget.page) {
      widget.controller.extendSelection(index);
    }
  }

  void _onMouseDragEnd() {
    _mouseAnchor = null;
    _isMouseSelecting = false;
  }

  void _onHover(PointerHoverEvent event) {
    final MouseCursor cursor = _cursorAt(_normalize(event.localPosition));
    if (cursor != _cursor) {
      setState(() => _cursor = cursor);
    }
  }

  MouseCursor _cursorAt(Offset point) {
    final bool isClickable =
        _links.any((PdfLink link) => link.rect.contains(point)) ||
        widget.document
            .highlightsForPage(widget.page)
            .any((PdfHighlight highlight) => highlight.rects.any((Rect rect) => rect.contains(point)));
    if (isClickable) {
      return SystemMouseCursors.click;
    }
    return widget.enableTextSelection && _layer?.indexAt(point) != null ? SystemMouseCursors.text : MouseCursor.defer;
  }

  void _onHandleDragStart(bool isStartHandle) {
    final PdfSelection? selection = widget.controller.selection;
    if (selection == null || selection.page != widget.page) {
      return;
    }
    _dragFixed = isStartHandle ? selection.end : selection.start;
  }

  void _onHandleDragUpdate(DragUpdateDetails details) {
    final int? fixed = _dragFixed;
    final RenderBox? box = _pageKey.currentContext?.findRenderObject() as RenderBox?;
    if (fixed == null || box == null) {
      return;
    }
    final int? index = _layer?.indexAt(_normalize(box.globalToLocal(details.globalPosition)));
    if (index != null) {
      widget.controller.dragSelectionEdge(fixed, index);
    }
  }

  void _onHandleDragEnd() {
    _dragFixed = null;
  }

  Offset _normalize(Offset local) => Offset(local.dx / widget.size.width, local.dy / widget.size.height);

  Offset _scale(Offset normalized) => Offset(normalized.dx * widget.size.width, normalized.dy * widget.size.height);

  /// Boxes of the matches on this page, without the current one, and of the current one.
  (List<Rect> others, List<Rect> current) _searchRects() {
    final PdfTextLayer? layer = _layer;
    final List<PdfTextMatch> matches = widget.controller.searcher.matchesOnPage(widget.page);
    if (layer == null || matches.isEmpty) {
      return (const <Rect>[], const <Rect>[]);
    }
    if (!identical(matches, _matches)) {
      _matches = matches;
      _matchRects = <List<Rect>>[for (final PdfTextMatch match in matches) layer.rectsBetween(match.start, match.end)];
    }
    final PdfTextMatch? shown = widget.controller.searcher.currentMatch;
    final int current = shown == null || shown.page != widget.page ? -1 : matches.indexOf(shown);
    return (
      <Rect>[
        for (int i = 0; i < _matchRects.length; i++)
          if (i != current) ..._matchRects[i],
      ],
      current < 0 ? const <Rect>[] : _matchRects[current],
    );
  }

  Widget _handle({required Offset at, required bool isStartHandle}) {
    // The dot sits just below the text line, the hit area is larger than the dot.
    final Offset center = Offset(at.dx, at.dy + 6);
    return Positioned(
      left: center.dx - _handleSize / 2,
      top: center.dy - _handleSize / 2,
      width: _handleSize,
      height: _handleSize,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (DragStartDetails _) => _onHandleDragStart(isStartHandle),
          onPanUpdate: _onHandleDragUpdate,
          onPanEnd: (DragEndDetails _) => _onHandleDragEnd(),
          onPanCancel: _onHandleDragEnd,
          child: Center(
            child: Container(
              width: _handleDot,
              height: _handleDot,
              decoration: BoxDecoration(color: widget.selectionColor, shape: BoxShape.circle),
            ),
          ),
        ),
      ),
    );
  }

  bool get _usesDoubleTap => widget.enableTextSelection || widget.onDoubleTapZoom != null;

  Widget _content(Uint8List image) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapUp: _onTapUp,
    // Either callback makes a single tap wait for a second one, so both are left out when there is no use for it.
    onDoubleTapDown: _usesDoubleTap ? (TapDownDetails details) => _lastTap = details : null,
    onDoubleTap: _usesDoubleTap ? _onDoubleTap : null,
    child: _textSelection(
      ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[widget.controller, widget.controller.searcher, widget.document]),
        builder: (BuildContext context, Widget? child) {
          final PdfSelection? selection = widget.controller.selection;
          final PdfTextLayer? layer = _layer;
          final List<Rect> selected = selection != null && selection.page == widget.page && layer != null
              ? layer.rectsBetween(selection.start, selection.end)
              : const <Rect>[];
          final (List<Rect> matches, List<Rect> currentMatch) = _searchRects();
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              CustomPaint(
                foregroundPainter: PdfOverlayPainter(
                  highlights: widget.document.highlightsForPage(widget.page),
                  selection: selected,
                  selectionColor: widget.selectionColor,
                  matches: matches,
                  currentMatch: currentMatch,
                  matchColor: widget.searchColor,
                  currentMatchColor: widget.currentSearchColor,
                ),
                child: child,
              ),
              if (selected.isNotEmpty) ...<Widget>[
                _handle(at: _scale(selected.first.bottomLeft), isStartHandle: true),
                _handle(at: _scale(selected.last.bottomRight), isStartHandle: false),
              ],
            ],
          );
        },
        child: Image.memory(image, fit: BoxFit.fill, gaplessPlayback: true),
      ),
    ),
  );

  /// Long press for fingers and pens, dragging for a mouse. Scroll views ignore mouse drags, so the two do not compete.
  Widget _textSelection(Widget child) => MouseRegion(
    cursor: _cursor,
    onHover: _onHover,
    child: GestureDetector(
      supportedDevices: _longPressDevices,
      onLongPressStart: widget.enableTextSelection ? _onLongPressStart : null,
      onLongPressMoveUpdate: widget.enableTextSelection ? _onLongPressMoveUpdate : null,
      child: GestureDetector(
        supportedDevices: _mouse,
        // Selects from where the button went down, not from where the drag was recognized.
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: widget.enableTextSelection ? _onMouseDragStart : null,
        onPanUpdate: widget.enableTextSelection ? _onMouseDragUpdate : null,
        onPanEnd: widget.enableTextSelection ? (DragEndDetails _) => _onMouseDragEnd() : null,
        onPanCancel: widget.enableTextSelection ? _onMouseDragEnd : null,
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final Uint8List? image = _image;
    return SizedBox.fromSize(
      key: _pageKey,
      size: widget.size,
      child: image != null
          ? _content(image)
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: widget.onTap == null ? null : _onTapUp,
              child: _imageFailed
                  ? const Center(child: Icon(Icons.broken_image_outlined))
                  : const ColoredBox(
                      color: Colors.white,
                      child: Center(child: CircularProgressIndicator()),
                    ),
            ),
    );
  }
}
