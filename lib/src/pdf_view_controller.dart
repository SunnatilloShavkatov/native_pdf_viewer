import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_destination.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_match.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_searcher.dart';
import 'package:native_pdf_viewer/src/text/pdf_text_layer.dart';
import 'package:native_pdf_viewer/src/util/report_error.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_viewport.dart';

/// A text selection on one page. [anchor] is the fixed end, [focus] follows the finger.
@immutable
class PdfSelection {
  /// Creates a selection between two glyphs of [page].
  const new({required this.page, required this.anchor, required this.focus});

  /// Zero-based page.
  final int page;

  /// Index of the glyph where the selection began, in `PdfTextLayer.chars`.
  final int anchor;

  /// Index of the glyph at the end that moves. Can be before [anchor].
  final int focus;

  /// Index of the first selected glyph.
  int get start => anchor < focus ? anchor : focus;

  /// Index of the last selected glyph, inclusive.
  int get end => anchor < focus ? focus : anchor;
}

/// Controls a `PdfView`: page navigation, zoom, text search, and the current selection.
///
/// The selection (or the tapped highlight) turns into copied text, saved highlights, or deletions. It stays on one
/// page: starting one on another page replaces the old one. Pages are zero-based.
///
/// ```dart
/// final PdfViewController controller = PdfViewController();
/// // Once PdfView(document: document, controller: controller) is shown:
/// controller.jumpToPage(4); // the fifth page
/// controller.setZoom(2);
/// await controller.searcher.search('invoice');
/// ```
///
/// Whoever creates a controller disposes it.
class PdfViewController extends ChangeNotifier {
  PdfDocument? _document;
  PdfSelection? _selection;
  PdfTextLayer? _layer;
  String? _activeHighlightId;
  PdfViewport? _viewport;
  int _currentPage = 0;
  List<int> _currentPages = const <int>[0];
  double _zoom = 1;
  bool _disposed = false;

  /// Text search in the attached document. Has its own listeners. The controller disposes it.
  late final PdfTextSearcher searcher = PdfTextSearcher(
    document: () => _document,
    startPage: () => _currentPage,
    onShow: (PdfTextMatch match) => unawaited(_showMatch(match)),
  );

  /// True while a `PdfView` uses this controller. When false, [jumpToPage], [goTo] and [setZoom] throw [StateError],
  /// and [nextPage] and [previousPage] return false. Listeners are not notified when a view goes away.
  bool get isAttached => _viewport != null;

  /// Pages of the document shown last, or 0 before the first `PdfView`.
  int get pageCount => _document?.pageCount ?? 0;

  /// The zero-based page the user looks at: the first of the most visible ones, or the one that was asked for. With two
  /// pages side by side the left one, or the page that was asked for, and at the end of the document the last one.
  int get currentPage => _currentPage;

  /// The [currentPage], together with the page beside it when two pages are shown.
  List<int> get currentPages => _currentPages;

  /// Current zoom. At 1 the page fits the view; in a vertical continuous list its width does.
  double get zoom => _zoom;

  /// Shows the zero-based [page]. Throws [RangeError] when the document has no such page and [StateError] when not
  /// [isAttached]. For the page shown first use `PdfView.initialPage`.
  void jumpToPage(int page, {bool animate = false}) => goTo(PdfDestination(page: page), animate: animate);

  /// Shows the target of an outline item or an internal link. Throws [RangeError] when the document has no such page
  /// and [StateError] when not [isAttached].
  void goTo(PdfDestination destination, {bool animate = false}) {
    final PdfViewport viewport = _requireViewport();
    RangeError.checkValueInInterval(destination.page, 0, pageCount - 1, 'page');
    viewport.reveal(destination.page, y: destination.top, animate: animate);
  }

  /// Shows the next page, or the next two when they are side by side. Returns false at the end and when
  /// not [isAttached]. Animated by default, unlike [jumpToPage].
  bool nextPage({bool animate = true}) => _step(1, animate);

  /// Shows the previous page, or the previous two when they are side by side. Returns false at the
  /// start and when not [isAttached].
  bool previousPage({bool animate = true}) => _step(-1, animate);

  bool _step(int delta, bool animate) => _viewport?.turn(delta, animate: animate) ?? false;

  /// Zooms around the middle of the view. Clamped to 1..`PdfView.maxZoom`. Throws [StateError] when not [isAttached].
  void setZoom(double zoom) => _requireViewport().zoomTo(zoom);

  PdfViewport _requireViewport() => _viewport ?? (throw StateError('The controller is not attached to a PdfView.'));

  Future<void> _showMatch(PdfTextMatch match) async {
    final PdfDocument? document = _document;
    if (document == null) {
      return;
    }
    try {
      final PdfTextLayer layer = await document.textLayer(match.page);
      final List<Rect> rects = layer.rectsBetween(match.start, match.end);
      if (rects.isNotEmpty && searcher.currentMatch == match) {
        final Offset center = rects.first.center;
        _viewport?.reveal(match.page, x: center.dx, y: center.dy, alignment: 0.5);
      }
    } on Object catch (error, stack) {
      if (identical(document, _document) && !_disposed) {
        reportPdfError(error, stack, 'while showing a search match on page ${match.page}');
      }
    }
  }

  /// Called by `PdfView` when it starts using this controller.
  @internal
  void attachViewport(PdfViewport viewport, {required int page, required double zoom}) {
    _viewport = viewport;
    _currentPage = page;
    _currentPages = List<int>.unmodifiable(viewport.pagesWith(page));
    _zoom = zoom;
  }

  /// Called by `PdfView` when it stops using this controller. Ignored when another view has taken over.
  @internal
  void detachViewport(PdfViewport viewport) {
    if (identical(_viewport, viewport)) {
      _viewport = null;
    }
  }

  /// Called by `PdfView` after the user or this controller moved the view.
  @internal
  void reportView({required int page, required double zoom}) {
    final List<int> pages = _viewport?.pagesWith(page) ?? <int>[page];
    if (page != _currentPage || zoom != _zoom || !listEquals(pages, _currentPages)) {
      _currentPage = page;
      _currentPages = List<int>.unmodifiable(pages);
      _zoom = zoom;
      notifyListeners();
    }
  }

  /// The selected text range, or null. See [selectedText] for its text.
  PdfSelection? get selection => _selection;

  /// Id of the saved highlight the user tapped, or null.
  String? get activeHighlightId => _activeHighlightId;

  /// Text of the current selection, or null when nothing is selected.
  String? get selectedText {
    final PdfSelection? s = _selection;
    final PdfTextLayer? layer = _layer;
    if (s == null || layer == null) {
      return null;
    }
    final String text = layer.textBetween(s.start, s.end);
    return text.isEmpty ? null : text;
  }

  /// Attaches to a document. Called by `PdfView`; a controller can be reused across documents.
  void attach(PdfDocument document) {
    if (identical(_document, document)) {
      return;
    }
    _document = document;
    _selection = null;
    _layer = null;
    _activeHighlightId = null;
    searcher.detach();
    // Runs while the view builds, when listeners must not rebuild yet.
    scheduleMicrotask(() {
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  /// Starts a selection at glyph [index] of [page]. [layer] must be the page's text layer.
  void startSelection(int page, PdfTextLayer layer, int index) {
    _layer = layer;
    _activeHighlightId = null;
    _selection = PdfSelection(page: page, anchor: index, focus: index);
    notifyListeners();
  }

  /// Selects the whole word at glyph [index] of [page], like a double tap or long press in a SelectableText.
  /// [layer] must be the page's text layer.
  void selectWord(int page, PdfTextLayer layer, int index) {
    final (int start, int end) = layer.wordBounds(index);
    _layer = layer;
    _activeHighlightId = null;
    _selection = PdfSelection(page: page, anchor: start, focus: end);
    notifyListeners();
  }

  /// Moves the selection's focus to glyph [index]. Ignored when nothing is selected.
  void extendSelection(int index) {
    final PdfSelection? s = _selection;
    if (s == null || s.focus == index) {
      return;
    }
    _selection = PdfSelection(page: s.page, anchor: s.anchor, focus: index);
    notifyListeners();
  }

  /// Moves one edge while a selection handle is dragged: [fixed] stays, [moving] follows the finger.
  void dragSelectionEdge(int fixed, int moving) {
    final PdfSelection? s = _selection;
    if (s == null || (s.anchor == fixed && s.focus == moving)) {
      return;
    }
    _selection = PdfSelection(page: s.page, anchor: fixed, focus: moving);
    notifyListeners();
  }

  /// Selects all text of [page]. [layer] must be the page's text layer. Used by `PdfView` when nothing is selected yet.
  @internal
  void selectPage(int page, PdfTextLayer layer) {
    if (layer.isEmpty) {
      return;
    }
    _layer = layer;
    _activeHighlightId = null;
    _selection = PdfSelection(page: page, anchor: 0, focus: layer.chars.length - 1);
    notifyListeners();
  }

  /// Selects all text of the selected page. Ignored when nothing is selected.
  void selectAll() {
    final PdfSelection? s = _selection;
    final PdfTextLayer? layer = _layer;
    if (s == null || layer == null || layer.isEmpty) {
      return;
    }
    _selection = PdfSelection(page: s.page, anchor: 0, focus: layer.chars.length - 1);
    notifyListeners();
  }

  /// Picks a saved highlight so it can be deleted. Clears any text selection.
  void selectHighlight(String id) {
    _selection = null;
    _layer = null;
    _activeHighlightId = id;
    notifyListeners();
  }

  /// Clears the text selection and the picked highlight.
  void clearSelection() {
    if (_selection == null && _activeHighlightId == null) {
      return;
    }
    _selection = null;
    _layer = null;
    _activeHighlightId = null;
    notifyListeners();
  }

  /// Copies the selected text to the system clipboard. Returns false when nothing is selected.
  Future<bool> copySelection() async {
    final String? text = selectedText;
    if (text == null) {
      return false;
    }
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }

  /// Saves the selection as a highlight and clears the selection. Returns null when nothing is selected.
  ///
  /// Removes the highlights it overlaps. [color] is ARGB, for example `myColor.toARGB32()`; `PdfView.highlightColor` is
  /// only for the built-in toolbar.
  Future<PdfHighlight?> highlightSelection({int color = 0xFFFFEB3B}) async {
    final PdfSelection? s = _selection;
    final PdfTextLayer? layer = _layer;
    final PdfDocument? document = _document;
    if (s == null || layer == null || document == null) {
      return null;
    }
    final List<Rect> rects = layer.rectsBetween(s.start, s.end);
    final PdfHighlight highlight = PdfHighlight(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      page: s.page,
      rects: rects,
      text: layer.textBetween(s.start, s.end),
      color: color,
    );
    clearSelection();
    // Highlighting over text that is already highlighted replaces the old highlight instead of stacking a copy.
    for (final PdfHighlight existing in document.highlightsForPage(s.page)) {
      if (existing.rects.any((Rect r) => rects.any(r.overlaps))) {
        await document.removeHighlight(existing.id);
      }
    }
    await document.addHighlight(highlight);
    return highlight;
  }

  /// Deletes the highlight in [activeHighlightId], picked by a tap or with [selectHighlight]. Returns false when none
  /// is picked. To delete one by its id use `PdfDocument.removeHighlight`.
  Future<bool> deleteActiveHighlight() async {
    final String? id = _activeHighlightId;
    final PdfDocument? document = _document;
    if (id == null || document == null) {
      return false;
    }
    clearSelection();
    await document.removeHighlight(id);
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    searcher.dispose();
    super.dispose();
  }
}
