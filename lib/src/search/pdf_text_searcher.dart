import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_match.dart';

/// Searches the document shown by a `PdfView` and keeps the matches. Get it from `PdfViewController.searcher`.
///
/// ```dart
/// await controller.searcher.search('invoice');
/// controller.searcher.next();
/// ```
class PdfTextSearcher extends ChangeNotifier {
  /// Created by `PdfViewController`.
  @internal
  new({required this._document, required this._startPage, required this._onShow});

  /// A search stops here: a one-letter query in a long document would otherwise collect matches without a limit.
  static const int maxMatches = 10000;

  final PdfDocument? Function() _document;
  final int Function() _startPage;
  final void Function(PdfTextMatch match) _onShow;

  final List<PdfTextMatch> _matches = <PdfTextMatch>[];
  final Map<int, List<PdfTextMatch>> _byPage = <int, List<PdfTextMatch>>{};
  String _query = '';
  int _currentIndex = -1;
  bool _isSearching = false;
  bool _disposed = false;

  /// Grows with every new search, so a search that is still running knows it was replaced.
  int _run = 0;

  /// Text of the last search, or an empty string.
  String get query => _query;

  /// Matches found so far, in document order.
  List<PdfTextMatch> get matches => List<PdfTextMatch>.unmodifiable(_matches);

  /// Number of [matches] found so far.
  int get matchCount => _matches.length;

  /// True when the search stopped at [maxMatches] and the document may hold more.
  bool get isTruncated => _matches.length >= maxMatches;

  /// Index of the match shown now, or -1.
  int get currentIndex => _currentIndex;

  /// The match shown now, or null.
  PdfTextMatch? get currentMatch => _currentIndex < 0 ? null : _matches[_currentIndex];

  /// True while pages are still being searched. [matches] grows meanwhile.
  bool get isSearching => _isSearching;

  /// Matches found so far on the zero-based [page].
  List<PdfTextMatch> matchesOnPage(int page) => _byPage[page] ?? const <PdfTextMatch>[];

  /// Finds [query] in the whole document, page by page, and shows the first match from the current page on.
  /// Replaces the previous search. Completes when the last page is searched or another search takes over.
  /// A blank [query] only removes the matches.
  ///
  /// Throws [StateError] before a `PdfView` uses the controller, and `PdfException` when the text of a page cannot be
  /// read.
  Future<void> search(String query, {bool caseSensitive = false, bool wholeWord = false}) async {
    final PdfDocument? document = _document();
    if (document == null) {
      throw StateError('The controller is not attached to a PdfView.');
    }
    final int run = _reset();
    final int startPage = _startPage();
    _query = query;
    _isSearching = query.trim().isNotEmpty;
    notifyListeners();
    try {
      for (int page = 0; _isSearching && page < document.pageCount && !isTruncated; page++) {
        final List<PdfTextMatch> found = await document.searchPage(
          page,
          query,
          caseSensitive: caseSensitive,
          wholeWord: wholeWord,
        );
        if (run != _run) {
          return;
        }
        if (found.isNotEmpty) {
          _add(page, found.take(maxMatches - _matches.length).toList(), startPage);
        }
      }
      if (_currentIndex < 0 && _matches.isNotEmpty) {
        _show(0);
      }
    } on Object {
      // A replaced search has no one left to tell, for example when its document was closed.
      if (run == _run) {
        rethrow;
      }
    } finally {
      if (run == _run) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  void _add(int page, List<PdfTextMatch> found, int startPage) {
    final int first = _matches.length;
    _matches.addAll(found);
    _byPage[page] = List<PdfTextMatch>.unmodifiable(found);
    if (_currentIndex < 0 && page >= startPage) {
      _show(first);
    } else {
      notifyListeners();
    }
  }

  /// Shows the next match, and the first one after the last. Does nothing without matches.
  void next() => _step(1);

  /// Shows the previous match, and the last one before the first. Does nothing without matches.
  void previous() => _step(-1);

  void _step(int delta) {
    if (_matches.isNotEmpty) {
      _show((_currentIndex + delta) % _matches.length);
    }
  }

  void _show(int index) {
    _currentIndex = index;
    notifyListeners();
    _onShow(_matches[index]);
  }

  /// Stops the search and removes the matches.
  void clear() {
    if (_query.isEmpty && !_isSearching) {
      return;
    }
    _reset();
    notifyListeners();
  }

  /// Forgets the search when the controller gets another document. Runs while the view builds, so listeners hear
  /// about it after the build.
  @internal
  void detach() {
    _reset();
    scheduleMicrotask(notifyListeners);
  }

  int _reset() {
    _matches.clear();
    _byPage.clear();
    _query = '';
    _currentIndex = -1;
    _isSearching = false;
    return ++_run;
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _reset();
    _disposed = true;
    super.dispose();
  }
}
