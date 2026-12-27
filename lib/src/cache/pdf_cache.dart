import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';

/// Persistent cache for text layers and highlights, keyed by a document key.
/// Rendered page images are never stored here; they are cheap to render and large to keep.
abstract interface class PdfCache {
  Future<String?> readTextLayer(String documentKey, int page);

  Future<void> writeTextLayer(String documentKey, int page, String json);

  Future<List<PdfHighlight>> readHighlights(String documentKey);

  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights);
}

/// A [PdfCache] that also keeps bookmarked pages. Separate, so that a cache written before bookmarks existed still
/// works; with such a cache bookmarks last until the document is closed.
abstract interface class PdfBookmarkCache implements PdfCache {
  /// Zero-based pages.
  Future<List<int>> readBookmarks(String documentKey);

  Future<void> writeBookmarks(String documentKey, List<int> pages);
}

/// Cache that stores nothing. The default when the app does not configure one.
class NoPdfCache implements PdfCache {
  const new();

  @override
  Future<String?> readTextLayer(String documentKey, int page) async => null;

  @override
  Future<void> writeTextLayer(String documentKey, int page, String json) async {}

  @override
  Future<List<PdfHighlight>> readHighlights(String documentKey) async => const <PdfHighlight>[];

  @override
  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights) async {}
}
