---
name: native-pdf-viewer-usage
description: Use when adding or changing a PDF viewer in a Flutter app with the native_pdf_viewer package. Covers opening PDFs (file, bytes, asset, URL, password), PdfLoader, PdfView, page navigation, zoom, text search, text extraction, outline, links, selection, highlights, bookmarks, caching, errors and disposal.
metadata:
  install-from: package
---

# native_pdf_viewer

Renders PDFs natively on Android, iOS, macOS, Windows and Linux. Everything public comes from one import:

```dart
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
```

Never import `package:native_pdf_viewer/src/...`.

Exact signatures, defaults and thrown errors of every public type: [references/api.md](references/api.md). Check a name there
before you use it. A complete book reader page: [references/book-reader.md](references/book-reader.md).

## Before you start

- Platforms: Android (minSdk 24), iOS (15.0), macOS (12.0), Windows and Linux (x64 and arm64, glibc). An app that imports
  the package does not compile for the web.
- Needs Flutter 3.47.0 and Dart 3.13.0 or newer. Install with
  `flutter pub add native_pdf_viewer material_ui`.
- The package uses Material from `package:material_ui/material_ui.dart`. In new code import that, not
  `package:flutter/material.dart`. For an app that still uses the latter see
  [below](#apps-that-use-packagefluttermaterialdart).
- iOS and macOS need Swift Package Manager, which Flutter uses by default. There is no CocoaPods support.
- Windows and Linux: the first build downloads PDFium from GitHub and checks its SHA-256. Without internet access set the
  environment variable `FETCHCONTENT_SOURCE_DIR_PDFIUM` to an unpacked archive; see `cmake/pdfium.cmake` in the package.
  Open documents from one isolate only.
- `openUrl` on Android needs `<uses-permission android:name="android.permission.INTERNET"/>` in the app's
  `android/app/src/main/AndroidManifest.xml`. The plugin does not add it.
- `openUrl` on macOS needs `<key>com.apple.security.network.client</key><true/>` in both
  `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements` (App Sandbox). Without it the download
  throws `PdfException`. `openFile` reads only files the sandbox lets the app read.
- Mouse, trackpad and keyboard work without an option: [input](references/api.md#input).
- Assets must be listed under `flutter: assets:` in the app's `pubspec.yaml`.

## Rules

1. Whoever opens a `PdfDocument` disposes it, exactly once. `PdfView` never disposes it.
2. Opening is asynchronous. If the widget is gone when the document arrives, dispose the document.
3. Open in `initState` or in a state holder, never in `build`.
4. Dispose a `PdfViewController` you created. Do not dispose `controller.searcher`; the controller does that.
5. Pages are zero-based everywhere: `initialPage`, `jumpToPage`, `onPageChanged`, `PdfHighlight.page`. Show `page + 1`.
6. `jumpToPage`, `goTo`, `setZoom` and `searcher.search` throw `StateError` until a `PdfView` uses the controller.
   Check `controller.isAttached`, or use `initialPage` and `initialZoom` for the starting position.
7. Catch `PdfPasswordException` before `PdfException`; it is a subclass. A missing asset throws `FlutterError` instead.
   Do not show or log `PdfException.message`: it can contain a path or an address.
8. A PDF is untrusted input. Show the address from `onLinkTap` and ask the user before opening it.
9. Never log or hardcode PDF passwords, `openUrl` headers, or the text of private documents. Use `https` URLs.

## One widget

To only show a PDF, use `PdfLoader`. It handles loading, errors with retry, early exit and disposal:

```dart
PdfLoader.url(uri, errorBuilder: (context, error, retry) => MyError(onRetry: retry))
```

Also `PdfLoader.file(path)`, `PdfLoader.asset(name)` and `PdfLoader.bytes(bytes)`. Pass `builder` to configure the
`PdfView`, `onLoaded` to react once to an open document, and `onError` to report a failure. Never dispose the document it
gives you.

For a password, keep it in your state and rebuild the loader with it. `retry` alone repeats the same attempt:

```dart
PdfLoader.file(
  path,
  password: _password, // String? in your State; null at first, never ''
  errorBuilder: (context, error, retry) => switch (error) {
    PdfPasswordException(:final bool isWrongPassword) => MyPasswordForm(
      isWrong: isWrongPassword,
      // The same password again does not open the document again, so call retry for it.
      onSubmit: (String value) => value == _password ? retry() : setState(() => _password = value),
    ),
    _ => MyError(onRetry: retry),
  },
)
```

## Complete page

Use this when the page needs the document itself. It handles loading, errors, early exit and disposal.

```dart
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

class PdfPage extends StatefulWidget {
  const PdfPage({super.key, required this.path});

  final String path;

  @override
  State<PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<PdfPage> {
  final PdfViewController _controller = PdfViewController();
  PdfDocument? _document;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final PdfDocument document = await PdfDocument.openFile(widget.path);
      if (!mounted) {
        document.dispose();
        return;
      }
      setState(() => _document = document);
    } on PdfPasswordException {
      _fail('This PDF needs a password.');
    } on PdfException {
      _fail('Could not open the PDF.');
    } on Object {
      _fail('Could not open the PDF.'); // for example an asset that is not declared, or another platform
      rethrow;
    }
  }

  void _fail(String message) {
    if (mounted) {
      setState(() => _error = message);
    }
  }

  @override
  void dispose() {
    _document?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PdfDocument? document = _document;
    final String? error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('PDF')),
      body: error != null
          ? Center(child: Text(error))
          : document == null
          ? const Center(child: CircularProgressIndicator())
          : PdfView(document: document, controller: _controller),
    );
  }
}
```

`PdfView` fills its parent, so give it a bounded size (`Scaffold.body`, `Expanded`, `SizedBox`).

## Open a document

| Source         | Call                                                                              |
|----------------|-----------------------------------------------------------------------------------|
| File path      | `PdfDocument.openFile(path)`                                                      |
| Bytes          | `PdfDocument.openBytes(bytes)`                                                    |
| Flutter asset  | `PdfDocument.openAsset('assets/sample.pdf')`                                      |
| HTTP(S)        | `PdfDocument.openUrl(uri, headers: headers, timeout: timeout, maxBytes: maxBytes)` |

All four also take `password`, `cache` and `cacheKey`. `openUrl` stops after 30 seconds of silence or 200 MB by default.
`openFile` takes a file system path, not a `file://` or `content://` URI.

For a password prompt, catch `PdfPasswordException`, ask the user, and call the same method again with `password:`.
`isWrongPassword` is false when no password was given and true when the given one is wrong. `openUrl` downloads again for
every attempt: for a signed URL that can be used once, download the file in the app and use `openBytes`.

A `PdfException` does not tell the HTTP status. An app that must react to 401 or 403 downloads the file itself, too.

## Common tasks

```dart
// Navigate and zoom. The controller is a ChangeNotifier: wrap UI that shows these values in a ListenableBuilder.
controller.jumpToPage(4, animate: true);
controller.nextPage(); // returns false on the last page
controller.setZoom(2); // 1 fits the page
final String label = '${controller.currentPage + 1} / ${controller.pageCount}';

// Search. The searcher is its own ChangeNotifier: matchCount, currentIndex (-1 when none), isSearching, isTruncated.
await controller.searcher.search('invoice', caseSensitive: false, wholeWord: false);
controller.searcher.next();
final PdfTextSearcher searcher = controller.searcher;
final String found = '${searcher.currentIndex + 1} / ${searcher.matchCount}'; // 0 / 0 without matches
controller.searcher.previous();
controller.searcher.clear();

// Table of contents. destination is null for an item without a target in this PDF; its children can have one.
final List<PdfOutlineItem> outline = await document.outline();
final PdfDestination? target = outline.firstOrNull?.destination;
if (target != null) controller.goTo(target);

// Selection and highlights. The built-in toolbar already offers copy and highlight.
await controller.copySelection(); // false when nothing is selected
final PdfHighlight? highlight = await controller.highlightSelection(color: 0xFFFFEB3B);
if (highlight != null) await document.removeHighlight(highlight.id);
final List<PdfHighlight> saved = document.highlights;

// Plain text of a page, also without a PdfView. A scanned page is empty, and textBetween would throw.
final PdfTextLayer layer = await document.textLayer(page);
final String text = layer.isEmpty ? '' : layer.textBetween(0, layer.chars.length - 1);

// A page as an image, for example a thumbnail. JPEG, or PNG on Windows and Linux; width in physical pixels.
final Uint8List image = await document.renderPage(page, width: 300);
```

```dart
PdfView(
  document: document,
  onTap: (details) => toggleBars(), // not for links, highlights, or a tap that clears the selection
  onLinkTap: (uri) => askAndOpen(uri), // web, mail and phone links; without it a tap on one does nothing
  labels: const PdfViewLabels(copy: 'Nusxalash'), // toolbar texts; English by default
  enableTextSelection: false, // for a view without selection; not a protection of the content
)
```

## Read like a book

```dart
PdfView(
  document: document,
  controller: controller,
  layoutMode: PdfLayoutMode.spread, // two pages in a wide view, one in a tall view
  scrollDirection: Axis.horizontal,
  cropMargins: true, // hides empty margins, so the text is larger
  pageTheme: PdfPageTheme.night, // light, sepia, night, or black for OLED screens
)

// Bookmarked pages. The document is a ChangeNotifier and announces changes.
await document.toggleBookmark(controller.currentPage);
final bool marked = controller.currentPages.any(document.isBookmarked); // two pages in a spread
final List<int> bookmarks = document.bookmarkedPages;
```

- Do not wrap `PdfView` in a `ColorFiltered` for a night mode: it would recolor the toolbars too. Use `pageTheme`.
- `document.outline()` is the table of contents of the file; `bookmarkedPages` are the reader's own.
- The viewer does not save the last page. Save the page from `onPageChanged` and pass it back as `initialPage`.

## Keep highlights and bookmarks between launches

The default `NoPdfCache` stores nothing. For persistence pass a cache to every `open` call:

```dart
final HivePdfCache cache = await HivePdfCache.open(path: directory.path); // for example from path_provider
final PdfDocument document = await PdfDocument.openUrl(uri, cache: cache, cacheKey: 'contract-42-v3');
```

- `openUrl` uses the URL as the cache key and `openAsset` `asset:` with the asset name. Pass a new `cacheKey` when the content changes.
- For a signed URL, always pass a stable `cacheKey`; the default would store the URL with its signature on disk.
- `cacheKey` can have any length: `HivePdfCache` stores a key too long for Hive as its SHA-256 hash.
- An own cache class implements `PdfCache`, or `PdfBookmarkCache` to keep bookmarks as well.
- The cache is not encrypted. Do not pass one for confidential documents. Documents opened with a password never use it.
- On logout, remove the views, wait for `WidgetsBinding.instance.endOfFrame`, dispose the open documents, and then call
  `cache.clear()`. An open document would write its highlights back.
- `HivePdfCache.open` calls `Hive.init(path)`. If the app uses `hive_ce` itself, pass the same directory.

To keep highlights of a confidential or password-protected document, store them yourself, encrypted:

```dart
for (final PdfHighlight highlight in await loadHighlights()) {
  await document.addHighlight(highlight); // works before a PdfView is shown
}
document.addListener(() => saveHighlights(document.highlights)); // PdfHighlight has toJson and fromJson
```

## Apps that use package:flutter/material.dart

`PdfView` and `PdfLoader` work there. Always pass `errorBuilder` to `PdfLoader`: the default one needs the `MaterialApp` of
`package:material_ui`. The toolbars do not see the app's theme and stay light; in a dark app wrap the view:

```dart
import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart' as material_ui;

material_ui.Theme(
  data: material_ui.ThemeData(brightness: Theme.of(context).brightness),
  child: PdfView(document: document),
)
```

## Mistakes to avoid

- Expecting search or selection on scanned pages. Without a text layer in the PDF there is no text; there is no OCR.
- Opening a document in `flutter test`: it throws `UnsupportedError`, and `openUrl` a `PdfException`. Put the calls your page
  needs behind your own interface and fake that. `PdfOutlineItem`, `PdfDestination` and `PdfHighlight` have public
  constructors for it. Test the viewer itself with an integration test on a device.
- Leaving a failed open without a handler, for example `openUrl(uri).then(...)`: the page would show progress forever.
- Creating a new `PdfViewController` in `build`, or sharing one between two visible `PdfView` widgets.

- Passing `password: ''`: any password that is not null switches the cache off.
- Expecting `highlightSelection` to use `PdfView.highlightColor`. Pass `color: myColor.toARGB32()`.

## Look up more

With the Dart MCP server, `read_package_uris` reads the version the app uses, without leaving the project:

- `package-root:native_pdf_viewer/skills/native-pdf-viewer-usage/references/api.md`: the whole public API.
- `package-root:native_pdf_viewer/CHANGELOG.md`: what changed between versions.
- `package-root:native_pdf_viewer/example/lib/reader_page.dart` and `library_page.dart` next to it: a full reader app.

When you search the source, look for `const new url(`, not `PdfLoader.url(`: constructors are declared with `new`. Calls are
written as usual.

After a change, run `dart analyze` and check the page on an Android and an iOS device or simulator, and on every
desktop platform the app supports.
