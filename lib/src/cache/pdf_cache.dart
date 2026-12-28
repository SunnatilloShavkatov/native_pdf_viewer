import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';

/// Persistent cache for text layers and highlights, keyed by a document key.
/// Rendered page images are never stored here; they are cheap to render and large to keep.
///
/// A read that finds nothing returns null or an empty list. A read or write that throws does not stop the viewer: it is
/// reported with `FlutterError.reportError`, and the viewer goes on as if the cache were empty. See `PdfDocument.cacheKey`
/// for the document key; an implementation does not need to check that an entry still matches the file.
///
/// The text of the document is stored as it is. Keep it in the private storage of the app.
abstract interface class PdfCache {
  /// The JSON stored by [writeTextLayer] for the zero-based [page], or null.
  Future<String?> readTextLayer(String documentKey, int page);

  /// Stores the text layer of the zero-based [page]. Treat [json] as opaque.
  Future<void> writeTextLayer(String documentKey, int page, String json);

  /// The highlights stored by [writeHighlights], or an empty list.
  Future<List<PdfHighlight>> readHighlights(String documentKey);

  /// Replaces all stored highlights of the document. See [PdfHighlight.toJson].
  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights);
}

/// A [PdfCache] that also keeps bookmarked pages. Separate, so that a cache written before bookmarks existed still
/// works; with such a cache bookmarks last until the document is closed.
abstract interface class PdfBookmarkCache implements PdfCache {
  /// The zero-based pages stored by [writeBookmarks], or an empty list.
  Future<List<int>> readBookmarks(String documentKey);

  /// Replaces all stored bookmarks of the document.
  Future<void> writeBookmarks(String documentKey, List<int> pages);
}

/// Cache that stores nothing. The default when the app does not configure one.
class NoPdfCache implements PdfCache {
  /// Creates a cache that stores nothing.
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
