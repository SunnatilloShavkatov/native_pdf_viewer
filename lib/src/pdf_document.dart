import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:native_pdf_viewer/src/cache/pdf_cache.dart';
import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_link.dart';
import 'package:native_pdf_viewer/src/navigation/pdf_outline_item.dart';
import 'package:native_pdf_viewer/src/pdf_exception.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_index.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_match.dart';
import 'package:native_pdf_viewer/src/text/pdf_text_layer.dart';
import 'package:native_pdf_viewer/src/util/lru_cache.dart';
import 'package:native_pdf_viewer/src/util/pdf_crop.dart';
import 'package:native_pdf_viewer/src/util/report_error.dart';

/// An open PDF, made by [openFile], [openBytes], [openAsset] or [openUrl]. Whoever opened it calls [dispose], once.
///
/// Notifies listeners when highlights or bookmarks change. Rendered pages are kept in a small in-memory LRU; text
/// layers, highlights and bookmarks go through [PdfCache]. Native work runs in the background, one job at a time. After
/// [dispose] rendering, reading and changing throw [StateError]; the getters keep their last values.
///
/// ```dart
/// final PdfDocument document = await PdfDocument.openFile(path);
/// // Show it with PdfView(document: document), then:
/// document.dispose();
/// ```
class PdfDocument extends ChangeNotifier {
  new _(this._native, this._id, this.cacheKey, this._cache, this._highlights, this._bookmarks);

  /// Opens the file at [path], a file system path and not a `file:` or `content:` URI. Keep the file until [dispose].
  /// [cacheKey] defaults to path, size and modification time, so a changed file gets a fresh cache.
  ///
  /// Throws [PdfPasswordException] when the file needs a [password] or the given one is wrong, [PdfException] when it
  /// cannot be read, and [UnsupportedError] in `flutter test`.
  ///
  /// A document opened with a password never touches [cache]: its text and highlights would end up on disk without
  /// protection. That is so for every [password] that is not null, also when the file needs none.
  static Future<PdfDocument> openFile(
    String path, {
    String? password,
    PdfCache cache = const NoPdfCache(),
    String? cacheKey,
  }) async {
    final PdfNative native = PdfNative.instance;
    final int id = await native.openFile(path, password: password);
    // statSync does not throw when the file has gone meanwhile, so the native document cannot leak here.
    final FileStat stat = File(path).statSync();
    final String key = cacheKey ?? '$path:${stat.size}:${stat.modified.millisecondsSinceEpoch}';
    return _create(native, id, key, cache, password);
  }

  /// Opens PDF [bytes]. [cacheKey] defaults to a fingerprint of their length and both ends. See [openFile] for
  /// [password] and what is thrown.
  ///
  /// Android keeps a temporary copy of a PDF without a password in the cache directory of the app until [dispose], also
  /// without a [cache].
  static Future<PdfDocument> openBytes(
    Uint8List bytes, {
    String? password,
    PdfCache cache = const NoPdfCache(),
    String? cacheKey,
  }) async {
    final PdfNative native = PdfNative.instance;
    final int id = await native.openBytes(bytes, password: password);
    return _create(native, id, cacheKey ?? _fingerprint(bytes), cache, password);
  }

  /// Opens a PDF bundled as a Flutter asset, for example `assets/sample.pdf`. [cacheKey] defaults to `asset:` and the
  /// name: pass another one when an app update changes the asset. See [openFile] for [password].
  ///
  /// Throws a [FlutterError] when the asset is not declared in the pubspec, otherwise like [openBytes].
  static Future<PdfDocument> openAsset(
    String assetName, {
    AssetBundle? bundle,
    String? password,
    PdfCache cache = const NoPdfCache(),
    String? cacheKey,
  }) async {
    final ByteData data = await (bundle ?? rootBundle).load(assetName);
    final Uint8List bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return openBytes(bytes, password: password, cache: cache, cacheKey: cacheKey ?? 'asset:$assetName');
  }

  /// Downloads a PDF over HTTP(S) into memory and opens it. See [openFile] for [password].
  ///
  /// [cacheKey] defaults to the full URL, so a URL whose content changes keeps its old cached text and highlights until
  /// [cacheKey] is changed. Always pass one for a signed URL, or its signature is stored in [cache].
  ///
  /// Throws [PdfException] when [url] is not HTTP(S), the status is not 200, the connection fails, the server is silent
  /// for [timeout] (not a limit for the whole download), or the file is larger than [maxBytes]. Otherwise like
  /// [openBytes].
  static Future<PdfDocument> openUrl(
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    String? password,
    Duration timeout = const Duration(seconds: 30),
    int maxBytes = 200 * 1024 * 1024,
    PdfCache cache = const NoPdfCache(),
    String? cacheKey,
  }) async {
    final Uint8List bytes = await _download(url, headers, timeout, maxBytes);
    return openBytes(bytes, password: password, cache: cache, cacheKey: cacheKey ?? url.toString());
  }

  static Future<Uint8List> _download(Uri url, Map<String, String> headers, Duration timeout, int maxBytes) async {
    if (!(url.isScheme('https') || url.isScheme('http')) || url.host.isEmpty) {
      throw const PdfException('Cannot download PDF: the address must be an http or https URL');
    }
    // The query often carries a signature or token, so errors name the address without it.
    final String source = '${url.origin}${url.path}';
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    try {
      final HttpClientRequest request = await client.getUrl(url).timeout(timeout);
      try {
        headers.forEach(request.headers.set);
      } on FormatException {
        // Its message holds the value, which can be an access token.
        throw PdfException('Cannot download PDF from $source: a header is not valid');
      }
      final HttpClientResponse response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw PdfException('Cannot download PDF from $source (HTTP ${response.statusCode})');
      }
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.timeout(timeout)) {
        if (builder.length + chunk.length > maxBytes) {
          throw PdfException('PDF from $source is larger than $maxBytes bytes');
        }
        builder.add(chunk);
      }
      return builder.takeBytes();
    } on TimeoutException {
      throw PdfException('Downloading PDF from $source timed out');
    } on IOException {
      // The original error may print the full address with its query, so it is not passed on.
      throw PdfException('Cannot download PDF from $source: the connection failed');
    } finally {
      client.close(force: true);
    }
  }

  static Future<PdfDocument> _create(PdfNative native, int id, String key, PdfCache cache, String? password) async {
    final PdfCache allowed = password == null ? cache : const NoPdfCache();
    final List<PdfHighlight> highlights = await _readHighlights(allowed, key);
    final Set<int> bookmarks = await _readBookmarks(allowed, key);
    final PdfDocument document = PdfDocument._(native, id, key, allowed, highlights, bookmarks);
    // The cache may come from another version of the file.
    document._bookmarks.removeWhere((int page) => page < 0 || page >= document.pageCount);
    return document;
  }

  /// A failing read starts the document with no saved bookmarks instead of failing to open.
  static Future<Set<int>> _readBookmarks(PdfCache cache, String key) async {
    try {
      // Copied here, because a list with damaged data may fail only when it is read.
      return cache is PdfBookmarkCache ? <int>{...await cache.readBookmarks(key)} : <int>{};
    } on Object catch (error, stack) {
      reportPdfError(error, stack, 'while reading saved bookmarks');
      return <int>{};
    }
  }

  /// A failing read starts the document with no saved highlights instead of failing to open.
  static Future<List<PdfHighlight>> _readHighlights(PdfCache cache, String key) async {
    try {
      return await cache.readHighlights(key);
    } on Object catch (error, stack) {
      reportPdfError(error, stack, 'while reading saved highlights');
      return const <PdfHighlight>[];
    }
  }

  final PdfNative _native;
  final int _id;
  final PdfCache _cache;

  /// Key under which text layers, highlights and bookmarks are cached. By default it is made from the path, size
  /// and modification time of a file, from the length and the first and last 64 KB of bytes, or it is `asset:` and the
  /// asset name, or the URL. Pass your own key when the content can change without changing these.
  final String cacheKey;

  final LruCache<String, Uint8List> _pages = LruCache<String, Uint8List>(12);
  // A layer holds an object per glyph, so only the pages around the visible one stay in memory.
  final LruCache<int, PdfTextLayer> _layers = LruCache<int, PdfTextLayer>(24);
  final Map<int, Future<PdfTextLayer>> _pendingLayers = <int, Future<PdfTextLayer>>{};
  final Map<int, PdfTextIndex> _searchIndexes = <int, PdfTextIndex>{};
  final Map<int, Size> _sizes = <int, Size>{};
  final Map<int, Future<List<PdfLink>>> _links = <int, Future<List<PdfLink>>>{};
  Future<List<PdfOutlineItem>>? _outline;
  List<PdfHighlight> _highlights;
  final Set<int> _bookmarks;

  /// Where the content of a page is, or null for an empty page. Holds the pages measured so far.
  final Map<int, Rect?> _inks = <int, Rect?>{};
  Future<Rect>? _marginCrop;
  bool _closed = false;

  /// Number of pages.
  late final int pageCount = _native.pageCount(_id);

  /// Size of the zero-based [page] in PDF points (1/72 inch), as displayed: turned and cropped like the PDF says.
  /// [Size.zero] for a damaged page or one that does not exist.
  Size pageSize(int page) => _sizes[page] ??= Size(_native.pageWidth(_id, page), _native.pageHeight(_id, page));

  /// True when [renderPage] answers from memory.
  @internal
  bool isPageRendered(int page, {required int width}) => _pages[_pageKey(page, width)] != null;

  static String _pageKey(int page, int width) => '$page@$width';

  /// The zero-based [page] as an encoded image, [width] physical pixels wide: PNG on Windows and Linux, JPEG elsewhere.
  /// Show it with `Image.memory`.
  ///
  /// The last 12 images stay in memory, one per page and width. Throws [PdfException] when the page does not exist or
  /// cannot be rendered.
  Future<Uint8List> renderPage(int page, {required int width}) async {
    _ensureOpen();
    final String key = _pageKey(page, width);
    final Uint8List? cached = _pages[key];
    if (cached != null) {
      return cached;
    }
    final Uint8List bytes = await _native.renderPage(_id, page, width);
    if (!_closed) {
      _pages[key] = bytes;
    }
    return bytes;
  }

  /// The part of a page without the margins, common to most pages. Looks at a few pages in low resolution, once.
  @internal
  Future<Rect> marginCrop() => _marginCrop ??= _findMarginCrop();

  Future<Rect> _findMarginCrop() async {
    for (final int page in cropSamplePages(pageCount)) {
      if (_closed) {
        return pdfFullPage;
      }
      try {
        await measureInk(page, await _native.renderPage(_id, page, inkImageWidth));
      } on Object catch (error, stack) {
        // One damaged page must not switch cropping off.
        if (!_closed) {
          reportPdfError(error, stack, 'while measuring the margins of page $page');
        }
      }
    }
    return commonCrop(_inks.values.nonNulls.toList());
  }

  /// Finds the content of [page] on its rendered [image]. Does nothing when it is known.
  @internal
  Future<void> measureInk(int page, Uint8List image) async {
    if (_inks.containsKey(page)) {
      return;
    }
    try {
      _inks[page] = await findInk(image);
    } on Object catch (error, stack) {
      _inks[page] = null;
      reportPdfError(error, stack, 'while measuring the margins of page $page');
    }
  }

  /// The part of [page] to show for a document cropped to [crop]: more when the page has content outside of it.
  @internal
  Rect shownPartOf(int page, Rect crop) => crop == pdfFullPage ? crop : shownPart(crop, _inks[page]);

  /// Text of the zero-based [page] with a box for every glyph. Empty for a scanned page: there is no OCR.
  ///
  /// ```dart
  /// final PdfTextLayer layer = await document.textLayer(page);
  /// final String text = layer.isEmpty ? '' : layer.textBetween(0, layer.chars.length - 1);
  /// ```
  ///
  /// Reads memory, then the cache, then native; concurrent callers share one extraction. Throws [PdfException] when the
  /// page cannot be read.
  Future<PdfTextLayer> textLayer(int page) {
    _ensureOpen();
    final PdfTextLayer? loaded = _layers[page];
    if (loaded != null) {
      return SynchronousFuture<PdfTextLayer>(loaded);
    }
    return _pendingLayers[page] ??= _loadLayer(page);
  }

  Future<PdfTextLayer> _loadLayer(int page) async {
    try {
      final String? cached = await _readCachedLayer(page);
      final String json = cached ?? await _native.textLayer(_id, page);
      final PdfTextLayer layer = PdfTextLayer.fromJson(json);
      if (!_closed) {
        _layers[page] = layer;
      }
      // After dispose the app may have cleared the cache, for example on logout.
      if (cached == null && !_closed) {
        unawaited(_writeCachedLayer(page, json));
      }
      return layer;
    } finally {
      _pendingLayers.removeWhere((int key, Future<PdfTextLayer> _) => key == page);
    }
  }

  /// The table of contents written in the PDF. Empty when it has none. The reader's own bookmarks are
  /// [bookmarkedPages].
  ///
  /// Throws [PdfException] when it cannot be read.
  Future<List<PdfOutlineItem>> outline() {
    _ensureOpen();
    return _outline ??= _native.outline(_id).then(PdfOutlineItem.listFromJson).onError((
      Object error,
      StackTrace stack,
    ) {
      // A failure must not stay cached: the next call reads again.
      _outline = null;
      return Future<List<PdfOutlineItem>>.error(error, stack);
    });
  }

  /// Links on the zero-based [page]: web, mail and phone addresses, and jumps inside the document. Links with other
  /// schemes are left out. Throws [PdfException] when the page cannot be read.
  Future<List<PdfLink>> links(int page) {
    _ensureOpen();
    return _links[page] ??= _native.links(_id, page).then(PdfLink.listFromJson).onError((
      Object error,
      StackTrace stack,
    ) {
      _links.removeWhere((int key, Future<List<PdfLink>> _) => key == page);
      return Future<List<PdfLink>>.error(error, stack);
    });
  }

  /// Matches of [query] on one zero-based [page], in reading order. Line breaks count as spaces. Empty for a blank
  /// [query].
  ///
  /// Needs no `PdfView`. To search the whole document that is shown, use `PdfViewController.searcher`. Throws
  /// [PdfException] when the page cannot be read.
  Future<List<PdfTextMatch>> searchPage(
    int page,
    String query, {
    bool caseSensitive = false,
    bool wholeWord = false,
  }) async {
    final PdfTextIndex index = _searchIndexes[page] ?? PdfTextIndex.of(await textLayer(page));
    if (!_closed) {
      _searchIndexes[page] = index;
    }
    return <PdfTextMatch>[
      for (final (int start, int end) in index.find(query, caseSensitive: caseSensitive, wholeWord: wholeWord))
        PdfTextMatch(page: page, start: start, end: end),
    ];
  }

  /// A failing cache read is a miss: the layer is extracted again and the viewer keeps working.
  Future<String?> _readCachedLayer(int page) async {
    try {
      return await _cache.readTextLayer(cacheKey, page);
    } on Object catch (error, stack) {
      reportPdfError(error, stack, 'while reading the cached text layer of page $page');
      return null;
    }
  }

  Future<void> _writeCachedLayer(int page, String json) async {
    try {
      await _cache.writeTextLayer(cacheKey, page, json);
    } on Object catch (error, stack) {
      reportPdfError(error, stack, 'while caching the text layer of page $page');
    }
  }

  /// Highlights stay usable in memory when the cache write fails; the failure is reported, not thrown.
  Future<void> _persistHighlights() async {
    try {
      await _cache.writeHighlights(cacheKey, _highlights);
    } on Object catch (error, stack) {
      reportPdfError(error, stack, 'while saving highlights');
    }
  }

  /// All highlights of this document, in the order they were added.
  List<PdfHighlight> get highlights => List<PdfHighlight>.unmodifiable(_highlights);

  /// The [highlights] on the zero-based [page].
  List<PdfHighlight> highlightsForPage(int page) => <PdfHighlight>[
    for (final PdfHighlight h in _highlights)
      if (h.page == page) h,
  ];

  /// Adds a highlight and saves it in the cache. The PDF file itself never changes.
  ///
  /// The id, the page and an overlap with other highlights are not checked. A failed save is reported, not thrown.
  /// To highlight what the user selected, call `PdfViewController.highlightSelection` instead.
  Future<void> addHighlight(PdfHighlight highlight) async {
    _ensureOpen();
    _highlights = <PdfHighlight>[..._highlights, highlight];
    notifyListeners();
    await _persistHighlights();
  }

  /// Removes the highlight with this [id], also from the cache. An unknown [id] is not an error.
  Future<void> removeHighlight(String id) async {
    _ensureOpen();
    _highlights = <PdfHighlight>[
      for (final PdfHighlight h in _highlights)
        if (h.id != id) h,
    ];
    notifyListeners();
    await _persistHighlights();
  }

  /// Zero-based pages the reader bookmarked, in page order. For the table of contents see [outline].
  List<int> get bookmarkedPages => _bookmarks.toList()..sort();

  /// True when the reader bookmarked the zero-based [page].
  bool isBookmarked(int page) => _bookmarks.contains(page);

  /// Adds a bookmark to [page], or removes it. Throws [RangeError] when the document has no such page.
  ///
  /// Kept between launches when the cache is a [PdfBookmarkCache], like `HivePdfCache`. Without one, and in a document
  /// opened with a password, bookmarks last until the document is closed.
  Future<void> toggleBookmark(int page) async {
    _ensureOpen();
    RangeError.checkValueInInterval(page, 0, pageCount - 1, 'page');
    if (!_bookmarks.remove(page)) {
      _bookmarks.add(page);
    }
    notifyListeners();
    await _persistBookmarks();
  }

  /// Bookmarks stay usable in memory when the cache write fails; the failure is reported, not thrown.
  Future<void> _persistBookmarks() async {
    final PdfCache cache = _cache;
    if (cache is! PdfBookmarkCache) {
      return;
    }
    try {
      await cache.writeBookmarks(cacheKey, bookmarkedPages);
    } on Object catch (error, stack) {
      reportPdfError(error, stack, 'while saving bookmarks');
    }
  }

  void _ensureOpen() {
    if (_closed) {
      throw StateError('PdfDocument is closed.');
    }
  }

  /// Closes the native document. Call it once, when no `PdfView` shows the document anymore. A `PdfLoader` calls it for
  /// its own document.
  @override
  void dispose() {
    if (!_closed) {
      _closed = true;
      _pages.clear();
      _layers.clear();
      _searchIndexes.clear();
      _links.clear();
      _native.close(_id);
    }
    super.dispose();
  }

  /// FNV-1a (32-bit) over up to 128 KB sampled from both ends: enough to tell documents apart
  /// without hashing a whole file on the UI isolate.
  static String _fingerprint(Uint8List bytes) {
    const int window = 64 * 1024;
    int hash = 0x811c9dc5;
    void mix(int byte) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }

    for (int i = 0; i < bytes.length && i < window; i++) {
      mix(bytes[i]);
    }
    for (int i = bytes.length > window ? bytes.length - window : window; i < bytes.length; i++) {
      mix(bytes[i]);
    }
    return 'bytes-${bytes.length}-${hash.toRadixString(16)}';
  }
}
