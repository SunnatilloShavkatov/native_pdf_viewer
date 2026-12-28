---
name: native-pdf-viewer-usage
description: Use when adding or changing a PDF viewer in a Flutter app with the native_pdf_viewer package. Covers opening PDFs (file, bytes, asset, URL, password), PdfView, page navigation, zoom, text search, outline, links, selection, highlights, caching and disposal.
metadata:
  install-from: package
---

# native_pdf_viewer

Renders PDFs natively on Android and iOS. Everything public comes from one import:

```dart
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
```

Never import `package:native_pdf_viewer/src/...`.

## Before you start

- Platforms: Android (minSdk 24) and iOS (15.0) only. There is no web, macOS, Windows or Linux support.
- Needs Flutter 3.47.0 and Dart 3.13.0 or newer. Install with
  `flutter pub add native_pdf_viewer material_ui`.
- Import Material from `package:material_ui/material_ui.dart`, not from `package:flutter/material.dart`.
- `openUrl` on Android needs `<uses-permission android:name="android.permission.INTERNET"/>` in the app's
  `android/app/src/main/AndroidManifest.xml`. The plugin does not add it.
- Assets must be listed under `flutter: assets:` in the app's `pubspec.yaml`.

## Rules

1. Whoever opens a `PdfDocument` disposes it, exactly once. `PdfView` never disposes it.
2. Opening is asynchronous. If the widget is gone when the document arrives, dispose the document.
3. Open in `initState` or in a state holder, never in `build`.
4. Dispose a `PdfViewController` you created. Do not dispose `controller.searcher`; the controller does that.
5. Pages are zero-based everywhere: `initialPage`, `jumpToPage`, `onPageChanged`, `PdfHighlight.page`. Show `page + 1`.
6. `jumpToPage`, `goTo`, `setZoom` and `searcher.search` throw `StateError` until a `PdfView` uses the controller.
   Check `controller.isAttached`, or use `initialPage` and `initialZoom` for the starting position.
7. Catch `PdfPasswordException` before `PdfException`; it is a subclass.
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

For a password prompt, catch `PdfPasswordException`, ask the user, and call the same method again with `password:`.
`isWrongPassword` is false when no password was given and true when the given one is wrong.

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
controller.searcher.previous();
controller.searcher.clear();

// Table of contents. destination is null for items that only group their children.
final List<PdfOutlineItem> outline = await document.outline();
final PdfDestination? target = outline.firstOrNull?.destination;
if (target != null) controller.goTo(target);

// Selection and highlights. The built-in toolbar already offers copy and highlight.
await controller.copySelection(); // false when nothing is selected
final PdfHighlight? highlight = await controller.highlightSelection(color: 0xFFFFEB3B);
if (highlight != null) await document.removeHighlight(highlight.id);
final List<PdfHighlight> saved = document.highlights;
```

```dart
PdfView(
  document: document,
  onTap: (details) => toggleBars(), // not for links, highlights, or a tap that clears the selection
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

- `openUrl` uses the URL as the cache key and `openAsset` the asset name. Pass a new `cacheKey` when the content changes.
- For a signed URL, always pass a stable `cacheKey`; the default would store the URL with its signature on disk.
- An own cache class implements `PdfCache`, or `PdfBookmarkCache` to keep bookmarks as well.
- The cache is not encrypted. Do not pass one for confidential documents. Documents opened with a password never use it.
- Call `cache.clear()` on logout if the documents belong to a user.

## Mistakes to avoid

- Expecting search or selection on scanned pages. Without a text layer in the PDF there is no text; there is no OCR.
- Opening a document in `flutter test`. The native side exists only on Android and iOS; use an integration test on a
  device, or keep the open call behind your own interface and fake it.
- Creating a new `PdfViewController` in `build`, or sharing one between two visible `PdfView` widgets.

## Look up more

With the Dart MCP server, `read_package_uris` reads these without leaving the project:

- `package-root:native_pdf_viewer/README.md`: every `PdfView` option and default.
- `package:native_pdf_viewer/native_pdf_viewer.dart`: list of public types.
- `package-root:native_pdf_viewer/example/lib/library_page.dart` and `reader_page.dart` next to it: a full reader app.

After a change, run `dart analyze` and check the page on an Android and an iOS device or simulator.
