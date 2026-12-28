import 'dart:convert';

import 'package:hive_ce/hive.dart';
import 'package:native_pdf_viewer/src/cache/pdf_cache.dart';
import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';

/// [PdfCache] backed by hive_ce. Text layers, highlights and bookmarks are stored as JSON strings, so no
/// TypeAdapters or code generation are needed.
///
/// Open once at startup and pass it to `PdfDocument.openFile` / `openBytes`. `path` is a
/// writable directory for the cache files (e.g. the app documents directory):
/// ```dart
/// final cache = await HivePdfCache.open(path: appDocsDir.path);
/// ```
///
/// The data is not encrypted. Keep `PdfDocument.cacheKey` under 240 bytes in UTF-8, about 120 Cyrillic
/// letters: Hive cuts longer keys, so their data is lost, and a key cut inside a character can stop the cache from
/// opening.
class HivePdfCache implements PdfBookmarkCache {
  new _(this._textLayers, this._highlights, this._bookmarks);

  // Bump the suffix when the native glyph boxes change, so old layers are not reused.
  static const String _textLayerBox = 'pdf_viewer_text_layers_v2';
  static const String _highlightBox = 'pdf_viewer_highlights';
  static const String _bookmarkBox = 'pdf_viewer_bookmarks';

  static Future<HivePdfCache>? _opening;

  /// Initializes Hive at [path] and opens the boxes. Safe to call repeatedly; the boxes open once,
  /// so later calls return the first instance regardless of [path]. An app that uses hive_ce itself should pass its own
  /// Hive directory, because this sets the default one.
  static Future<HivePdfCache> open({required String path}) => _opening ??= _open(path).onError(_forgetFailedOpen);

  /// A failed open must not stay cached: the next call retries.
  static Future<HivePdfCache> _forgetFailedOpen(Object error, StackTrace stack) {
    _opening = null;
    return Future<HivePdfCache>.error(error, stack);
  }

  static Future<HivePdfCache> _open(String path) async {
    Hive.init(path);
    // Lazy boxes load only the keys, so a large cache does not block the UI isolate or stay in memory.
    final LazyBox<String> textLayers = await Hive.openLazyBox<String>(_textLayerBox);
    final LazyBox<String> highlights = await Hive.openLazyBox<String>(_highlightBox);
    final LazyBox<String> bookmarks = await Hive.openLazyBox<String>(_bookmarkBox);
    return HivePdfCache._(textLayers, highlights, bookmarks);
  }

  final LazyBox<String> _textLayers;
  final LazyBox<String> _highlights;
  final LazyBox<String> _bookmarks;

  /// Completes when every write so far is done. Never fails.
  Future<void> _writes = Future<void>.value();

  /// Runs [write] after the earlier ones. A lazy box knows a new value only once it is on disk, so without this a
  /// delete would miss a value that is still being written, and the value would come back.
  Future<void> _enqueue(Future<void> Function() write) {
    final Future<void> result = _writes.then((_) => write());
    _writes = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// Reads the value left by the writes made before this call.
  Future<String?> _readLatest(LazyBox<String> box, String key) async {
    await _writes;
    return box.get(key);
  }

  @override
  Future<String?> readTextLayer(String documentKey, int page) => _textLayers.get(_pageKey(documentKey, page));

  @override
  Future<void> writeTextLayer(String documentKey, int page, String json) =>
      _enqueue(() => _textLayers.put(_pageKey(documentKey, page), json));

  @override
  Future<List<PdfHighlight>> readHighlights(String documentKey) async {
    final String? raw = await _readLatest(_highlights, documentKey);
    if (raw == null) {
      return const <PdfHighlight>[];
    }
    final List<dynamic> items = jsonDecode(raw) as List<dynamic>;
    return <PdfHighlight>[
      for (final dynamic item in items) PdfHighlight.fromJson(Map<String, Object?>.from(item as Map<dynamic, dynamic>)),
    ];
  }

  @override
  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights) {
    if (highlights.isEmpty) {
      return _enqueue(() => _highlights.delete(documentKey));
    }
    // Encoded now: the caller may change the list before the write runs.
    final String json = jsonEncode(<Map<String, Object?>>[for (final h in highlights) h.toJson()]);
    return _enqueue(() => _highlights.put(documentKey, json));
  }

  @override
  Future<List<int>> readBookmarks(String documentKey) async {
    final String? raw = await _readLatest(_bookmarks, documentKey);
    return raw == null ? const <int>[] : (jsonDecode(raw) as List<dynamic>).cast<int>();
  }

  @override
  Future<void> writeBookmarks(String documentKey, List<int> pages) {
    if (pages.isEmpty) {
      return _enqueue(() => _bookmarks.delete(documentKey));
    }
    final String json = jsonEncode(pages);
    return _enqueue(() => _bookmarks.put(documentKey, json));
  }

  /// Removes all cached text layers, highlights and bookmarks. Dispose open documents first: an open one saves its
  /// highlights and bookmarks again on its next change.
  Future<void> clear() => _enqueue(() async {
    await _textLayers.clear();
    await _highlights.clear();
    await _bookmarks.clear();
  });

  static String _pageKey(String documentKey, int page) => '$documentKey#$page';
}
