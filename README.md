<picture>
  <source media="(prefers-color-scheme: dark)" srcset="doc/logo/logo_dark.png">
  <img src="doc/logo/logo.png" alt="native_pdf_viewer logo" width="480">
</picture>

# native_pdf_viewer

A Flutter PDF viewer for Android, iOS, macOS, Windows and Linux with native rendering: navigation, zoom, text search, text selection, highlights, bookmarks, links, table of contents, password-protected files, and book reading modes.

```dart
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

PdfLoader.url(Uri.parse('https://example.com/a.pdf')) // a widget: opens, shows and disposes the PDF
```

This README is written for coding agents as well as people: facts and rules first, then one sample per task. Exact signatures, defaults and errors of the whole public API are in [`references/api.md`](skills/native-pdf-viewer-usage/references/api.md). See [Use with AI agents](#use-with-ai-agents) for the skill and the MCP server.

## Facts

| Question       | Answer                                                                                                                                                     |
|----------------|------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Platforms      | Android API 24+, iOS 15.0+, macOS 12.0+, Windows and Linux (x64 and arm64, glibc). An app that imports the package does not compile for the web. |
| SDK            | Flutter 3.47.0+, Dart 3.13.0+                                                                                                                              |
| Import         | `package:native_pdf_viewer/native_pdf_viewer.dart` only. Never import `package:native_pdf_viewer/src/...`.                                                   |
| Engine         | Android: `PdfRenderer` for pages, PDFBox for text. iOS and macOS: PDFKit. Windows and Linux: PDFium.                                                                                              |
| Apple builds   | Swift Package Manager, which Flutter uses by default. No CocoaPods support.                                                                                  |
| Page numbers   | Zero-based everywhere. Show `page + 1` to the user.                                                                                                          |
| Zoom           | 1 to `maxZoom`. At 1 the page fits the view; in a vertical continuous list its width does.                                                                    |
| Saved data     | Nothing by default. Pass a `cache` to keep highlights and bookmarks.                                                                                         |
| PDF file       | Never changed. Highlights and bookmarks are kept beside it.                                                                                                  |
| Not supported  | Form filling, sticky notes, signatures, writing into the PDF, printing, OCR of scanned pages.                                                                |

## Install

```bash
flutter pub add native_pdf_viewer material_ui
```

- `openUrl` and `PdfLoader.url` on Android need this line in `android/app/src/main/AndroidManifest.xml`. The plugin does not add it:

  ```xml
  <uses-permission android:name="android.permission.INTERNET"/>
  ```

- `openUrl` and `PdfLoader.url` on macOS need this entry in both `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`, because Flutter apps run in the App Sandbox. Without it the download throws `PdfException`:

  ```xml
  <key>com.apple.security.network.client</key>
  <true/>
  ```

- `openFile` on macOS reads only files that the App Sandbox lets the app read: its own container, or a file the user picked together with the entitlement `com.apple.security.files.user-selected.read-only`.
- Windows and Linux: the first build downloads PDFium (about 4 MB) from the GitHub releases of `bblanchon/pdfium-binaries`, checks its SHA-256 and puts it into the app. For a build without internet access, unpack that archive and set the environment variable `FETCHCONTENT_SOURCE_DIR_PDFIUM` to its directory; its hash is then not checked. The version is in `cmake/pdfium.cmake`. Ship the license texts of that archive with your app.
- Windows and Linux: open documents from one isolate only, because PDFium is not thread safe. On Windows a file cannot be deleted while its document is open.
- Assets must be listed under `flutter: assets:` in `pubspec.yaml`.
- The package uses Material from `package:material_ui/material_ui.dart`, and so do the samples. In an app that still uses `package:flutter/material.dart` the viewer works, with two differences: always pass `errorBuilder` to `PdfLoader`, because its default error view needs the other `MaterialApp`, and the toolbars stay light in a dark app unless `PdfView` is wrapped in a [`Theme` of material_ui](skills/native-pdf-viewer-usage/SKILL.md#apps-that-use-packagefluttermaterialdart).

## Rules

1. Whoever opens a `PdfDocument` disposes it, exactly once. `PdfView` never does. `PdfLoader` disposes its own, so never dispose the document it gives you.
2. Open in `initState` or a state holder, never in `build`. If the widget is gone when the document arrives, dispose the document.
3. Create a `PdfViewController` once, use it for one visible `PdfView`, and dispose it. Do not dispose `controller.searcher`.
4. `jumpToPage`, `goTo`, `setZoom` and `searcher.search` throw `StateError` until a `PdfView` uses the controller (`controller.isAttached`). For the start use `initialPage` and `initialZoom`.
5. Give `PdfView` a bounded size, for example `Scaffold.body`, `Expanded` or `SizedBox`.
6. Catch `PdfPasswordException` before `PdfException`; it is a subclass.
7. A PDF is untrusted input. Show the address from `onLinkTap` and ask the user before opening it.
8. Never log passwords, `headers`, page text, or `PdfException.message`, which can contain a path or an address.

## Choose an entry point

| You need                                                       | Use                                                                 |
|----------------------------------------------------------------|---------------------------------------------------------------------|
| Only show a PDF                                                | [`PdfLoader`](#show-a-pdf)                                          |
| Navigate, zoom or search from your own buttons                 | `PdfLoader` with a `builder`, and a [`PdfViewController`](#navigate-and-zoom) |
| The document outside the widget, or in several widgets         | [`PdfDocument.open...`](#open-the-document-yourself) and `PdfView`  |
| Page images, text, outline or search without showing the PDF   | [`PdfDocument`](#use-a-document-without-a-view) alone               |
| Keep highlights and bookmarks between launches                 | [`HivePdfCache`](#keep-highlights-and-bookmarks)                    |

## Show a PDF

```dart
PdfLoader.url(Uri.parse('https://example.com/a.pdf'))
PdfLoader.file(path) // a file system path, not a file:// or content:// URI
PdfLoader.asset('assets/sample.pdf')
PdfLoader.bytes(bytes) // keep the same list between builds
```

Change what is shown with builders:

```dart
PdfLoader.url(
  url,
  builder: (context, document) => PdfView(document: document, controller: controller),
  loadingBuilder: (context) => const MyProgress(),
  errorBuilder: (context, error, retry) => MyError(onRetry: retry),
  onLoaded: (document) => debugPrint('${document.pageCount} pages'),
  onError: (error, stackTrace) => debugPrint('PDF did not open: ${error.runtimeType}'),
)
```

Another source, `password` or `cacheKey` opens the document again. Other changed parameters do not.

## Open the document yourself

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
        document.dispose(); // the page was closed while the PDF was opening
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

| Source        | Call                                                                               |
|---------------|------------------------------------------------------------------------------------|
| File path     | `PdfDocument.openFile(path)`                                                       |
| Bytes         | `PdfDocument.openBytes(bytes)`                                                     |
| Flutter asset | `PdfDocument.openAsset('assets/sample.pdf')`                                       |
| HTTP(S)       | `PdfDocument.openUrl(uri, headers: headers, timeout: timeout, maxBytes: maxBytes)` |

All four also take `password`, `cache` and `cacheKey`. `openUrl` stops when the server is silent for `timeout` (30 seconds) or the file is larger than `maxBytes` (200 MB).

## Open a password-protected PDF

```dart
try {
  document = await PdfDocument.openFile(path, password: password); // null for the first attempt, never ''
} on PdfPasswordException catch (e) {
  // Ask the user and open again. e.isWrongPassword is false when no password was given.
}
```

With `PdfLoader`, check for `PdfPasswordException` in `errorBuilder` and rebuild the loader with `password`. `retry` alone repeats the same attempt. `openUrl` downloads the file again for every attempt.

A document opened with a password never uses the cache.

## Navigate and zoom

```dart
controller.jumpToPage(4); // the fifth page; RangeError when there is none
controller.jumpToPage(4, animate: true);
controller.nextPage(); // false on the last page
controller.previousPage();
controller.setZoom(2);

ListenableBuilder(
  listenable: controller,
  builder: (context, child) => Text('${controller.currentPage + 1} / ${controller.pageCount}'),
)
```

`controller.currentPages` holds both pages when two are side by side.

## Search

```dart
await controller.searcher.search('invoice', caseSensitive: false, wholeWord: false);
controller.searcher.next(); // wraps around
controller.searcher.previous();
controller.searcher.clear();
```

`searcher` is a `ChangeNotifier` of its own: listen to it, not to the controller, to show `matchCount`, `currentIndex` (-1 when none) and `isSearching`. The label is `'${searcher.currentIndex + 1} / ${searcher.matchCount}'`. A search stops at 10,000 matches (`isTruncated`). The different apostrophes of Uzbek text (`o‘`, `o'`) match each other.

## Table of contents and links

```dart
final List<PdfOutlineItem> outline = await document.outline(); // empty when the PDF has none
final PdfDestination? target = outline.firstOrNull?.destination; // null for an item without a target in this PDF
if (target != null) controller.goTo(target);
```

Links inside the document are followed on tap. Web, mail and phone links are only reported:

```dart
PdfView(
  document: document,
  onLinkTap: (Uri uri) {
    // Show the address and ask before opening it, for example with url_launcher.
  },
)
```

Links with any other scheme, such as `javascript:` or `file:`, are ignored.

## Copy and highlight

The user selects with a long press, a double tap or a mouse drag, and the built-in toolbar copies and highlights. From code:

```dart
final String? text = controller.selectedText;
await controller.copySelection(); // false when nothing is selected
final PdfHighlight? highlight = await controller.highlightSelection(color: 0xFFFFEB3B);
await controller.deleteActiveHighlight(); // the one the user tapped

final List<PdfHighlight> all = document.highlights; // the document notifies its listeners about changes
await document.removeHighlight(all.first.id);
```

`highlightSelection` replaces highlights that overlap the new one. `enableTextSelection: false` turns selection off; this is not a protection of the content.

The toolbars are in English. Translate them with `labels`:

```dart
PdfView(
  document: document,
  labels: const PdfViewLabels(
    copy: 'Nusxalash',
    highlight: 'Belgilash',
    selectAll: 'Hammasini tanlash',
    clear: 'Tozalash',
    deleteHighlight: "Belgini o'chirish",
    close: 'Yopish',
  ),
)
```

## Mouse, trackpad and keyboard

Built in, without any option. A mouse also works on phones and tablets.

| Input                                   | Effect                                                                                       |
|-----------------------------------------|----------------------------------------------------------------------------------------------|
| Mouse drag                              | Selects text on one page. It does not scroll.                                                |
| Wheel, two fingers on a trackpad        | Scrolls.                                                                                     |
| Cmd or Ctrl + wheel, trackpad pinch     | Zooms around the pointer.                                                                    |
| Cmd + C, Cmd + A                        | Copies the selection; selects all text of the page.                                          |
| Cmd + `+`, Cmd + `-`, Cmd + 0           | Zooms by 1.25; back to 1.                                                                    |
| Page Up, Page Down                      | Scrolls 90% of the view, or turns the page in `single` and `spread`.                          |
| Arrows                                  | Scroll 50 logical pixels, or turn the page when there is nothing to scroll in that direction. |
| Escape                                  | Clears the selection. Without one the key is left to the app.                                |

Shortcuts use Cmd on macOS and iOS, and Ctrl elsewhere. They need the keyboard focus: `PdfView` takes it on a mouse click, and on desktop also when it appears and nothing else has it. Wrap it in `ExcludeFocus` to turn the shortcuts off.

## React to taps

```dart
PdfView(
  document: document,
  onTap: (details) {
    // Not called for a link, a highlight, or a tap that clears a selection.
    // details.page is null beside the pages; details.pagePosition is 0..1 on the page.
    setState(() => _showBars = !_showBars);
  },
)
```

## Read like a book

```dart
PdfView(
  document: document,
  controller: controller,
  layoutMode: PdfLayoutMode.spread,
  scrollDirection: Axis.horizontal,
  cropMargins: true, // hides the empty margins, so the text is larger
  pageTheme: PdfPageTheme.sepia,
  initialPage: lastPage, // the app saves it from onPageChanged
  onPageChanged: savePage,
)
```

| `layoutMode` | What the reader sees                                                                    | Good for                        |
|--------------|-----------------------------------------------------------------------------------------|---------------------------------|
| `continuous` | All pages in one scrolling list.                                                        | Documents, articles             |
| `single`     | One page at a time, turned with a swipe.                                                | Books on a phone                |
| `spread`     | Two pages when the view is wider than tall, otherwise one. The first page stands alone. | Books on a tablet, or landscape |

| `pageTheme` | Look                                                    |
|-------------|---------------------------------------------------------|
| `light`     | The colors of the document.                             |
| `sepia`     | Warm paper.                                             |
| `night`     | Light text on dark grey paper. Inverts pictures too.    |
| `black`     | Light text on black paper, for OLED screens. Inverts pictures too. |

Use `pageTheme` for a night mode, not a `ColorFiltered` around the view. It does not change the app bar; the viewer's toolbars follow the `Theme` of `package:material_ui`.

Bookmarks of the reader, not to be confused with `document.outline()`:

```dart
await document.toggleBookmark(controller.currentPage);
final bool marked = controller.currentPages.any(document.isBookmarked); // two pages in a spread
final List<int> pages = document.bookmarkedPages;
```

A complete page with bookmarks, contents and night mode: [`references/book-reader.md`](skills/native-pdf-viewer-usage/references/book-reader.md). A full reader app: [`example/lib/`](example/lib/).

## Use a document without a view

```dart
final PdfTextLayer layer = await document.textLayer(page);
final String text = layer.isEmpty ? '' : layer.textBetween(0, layer.chars.length - 1); // empty for a scanned page

final Uint8List image = await document.renderPage(page, width: 300); // physical pixels
final List<PdfTextMatch> matches = await document.searchPage(page, 'invoice');
```

## Keep highlights and bookmarks

```dart
final HivePdfCache cache = await HivePdfCache.open(path: directory.path); // private directory, for example from path_provider
final PdfDocument document = await PdfDocument.openUrl(uri, cache: cache, cacheKey: 'contract-42-v3');
```

- The cache also keeps extracted text. It does not keep the last page, the PDF file, or page images.
- The data is not encrypted. Do not pass a cache for confidential documents.
- The default `cacheKey` is the path, size and time of a file, a fingerprint of bytes, `asset:` with the asset name, or the full URL. Pass your own when the content behind an asset name or a URL changes, and always for a signed URL.
- `cacheKey` can have any length: `HivePdfCache` stores a key too long for Hive (over 255 bytes in UTF-8) as its SHA-256 hash.
- On logout, remove the views, dispose the open documents, and then call `cache.clear()`.
- `HivePdfCache.open` calls `Hive.init(path)`. If the app uses `hive_ce` itself, pass the same directory.
- For your own storage implement `PdfCache`, or `PdfBookmarkCache` to keep bookmarks too. See [`references/api.md`](skills/native-pdf-viewer-usage/references/api.md#cache).

## PdfView options

| Parameter             | Default         | Purpose                                                                                                             |
|-----------------------|-----------------|---------------------------------------------------------------------------------------------------------------------|
| `document`            | required        | The open `PdfDocument`.                                                                                             |
| `controller`          | internal        | Pass your own to navigate, zoom, search, copy or highlight from outside.                                            |
| `layoutMode`          | `continuous`    | `PdfLayoutMode.continuous`, `single` for one page at a time, or `spread` for two pages side by side in a wide view. |
| `pageTheme`           | `light`         | `PdfPageTheme.light`, `sepia`, `night`, or `black` for OLED screens.                                                |
| `cropMargins`         | `false`         | Hides the empty margins, so the text is larger.                                                                     |
| `scrollDirection`     | `Axis.vertical` | Direction in which the pages follow each other.                                                                     |
| `initialPage`         | `0`             | Zero-based page shown first.                                                                                        |
| `initialZoom`         | `1`             | Zoom at the start.                                                                                                  |
| `maxZoom`             | `4`             | Largest zoom. The smallest is 1.                                                                                    |
| `doubleTapToZoom`     | `false`         | A double tap zooms instead of selecting a word.                                                                     |
| `enableTextSelection` | `true`          | Lets the user select, copy and highlight text.                                                                      |
| `showScrollHead`      | `true`          | Draggable page indicator while scrolling.                                                                           |
| `pageSpacing`         | `12`            | Gap between pages in continuous mode, in logical pixels.                                                            |
| `highlightColor`      | yellow          | Color used by the toolbar's highlight action.                                                                       |
| `selectionColor`      | blue            | Color of the selection overlay.                                                                                     |
| `searchColor`         | amber           | Color of the search matches.                                                                                        |
| `currentSearchColor`  | deep orange     | Color of the match shown now.                                                                                       |
| `backgroundColor`     | light grey      | Background behind the pages.                                                                                        |
| `labels`              | English         | Texts of the toolbars.                                                                                              |
| `onPageChanged`       | none            | Called with the zero-based page. Not called for `initialPage`.                                                      |
| `onZoomChanged`       | none            | Called with the zoom, many times during a pinch.                                                                    |
| `onSelectionChanged`  | none            | Called with the selected text, or null when it is cleared.                                                          |
| `onLinkTap`           | none            | Called with the address of a tapped web, mail or phone link.                                                        |
| `onTap`               | none            | Called with the page and position of a tap that had no other effect.                                                |

## Errors

| Thrown                 | When                                                                                          | What to do                                    |
|------------------------|-----------------------------------------------------------------------------------------------|-----------------------------------------------|
| `PdfPasswordException` | A password is missing (`isWrongPassword` is false) or wrong (true).                           | Ask the user, open again with `password`.     |
| `PdfException`         | The PDF cannot be opened, downloaded, rendered or read.                                       | Show your own text and offer to try again.    |
| `FlutterError`         | `openAsset` with an asset that is not declared.                                               | Fix `pubspec.yaml`.                           |
| `UnsupportedError`     | A document is opened in `flutter test`. `openUrl` downloads first, so in a test it throws `PdfException`. | In tests replace the widget that shows the PDF. |
| `StateError`           | The document is disposed, or the controller has no `PdfView`.                                 | Fix the order of the calls.                   |
| `RangeError`           | A page that does not exist in `jumpToPage`, `goTo` or `toggleBookmark`.                       | Check `pageCount`; pages are zero-based.      |

Failures inside an open `PdfView` are reported to `FlutterError.reportError` and not thrown.

## Coming from syncfusion_flutter_pdfviewer

**Pages are zero-based here** and one-based there: `jumpToPage(5)` shows the sixth page.

| Syncfusion                                     | Here                                       |
|------------------------------------------------|--------------------------------------------|
| `SfPdfViewer.network` / `asset` / `file`       | `PdfLoader.url` / `asset` / `file`         |
| `SfPdfViewer.memory`                           | `PdfLoader.bytes`                          |
| `PdfViewerController`                          | `PdfViewController`                        |
| `pageNumber`, `initialPageNumber`              | `currentPage`, `initialPage`               |
| `zoomLevel`                                    | `zoom`, `setZoom`                          |
| `searchText`, `nextInstance`                   | `searcher.search`, `searcher.next`         |
| `pageLayoutMode`                               | `layoutMode`                               |
| `enableDoubleTapZooming`, on by default        | `doubleTapToZoom`, off by default          |
| `onDocumentLoaded`, `onDocumentLoadFailed`     | `PdfLoader.onLoaded`, `PdfLoader.onError`  |
| `onTap`                                        | `onTap`                                    |
| Form fields, sticky notes, saving into the PDF | Not supported                              |

## Use with AI agents

The package ships an [agent skill](skills/native-pdf-viewer-usage/SKILL.md) with rules, a complete page, common mistakes and the API reference. Install it in your app for Claude Code, Cursor, Codex and others:

```bash
dart run skills@ get --package native_pdf_viewer --all
```

With `--package` and `--all` it does not ask which skills to install, so an agent can run it. Add `--agent claude` (or `cursor`, `codex`, `copilot`) when the project has no folder of that agent yet.

The [Dart MCP server](https://docs.flutter.dev/ai/mcp-server) comes with the Dart SDK. Its `read_package_uris` tool reads the docs of the version the app uses:

| URI                                                                                     | Contents                                             |
|-----------------------------------------------------------------------------------------|------------------------------------------------------|
| `package-root:native_pdf_viewer/skills/native-pdf-viewer-usage/SKILL.md`                | Rules, samples and mistakes to avoid. Read it first. |
| `package-root:native_pdf_viewer/skills/native-pdf-viewer-usage/references/api.md`       | Every public signature, default and error.           |
| `package-root:native_pdf_viewer/skills/native-pdf-viewer-usage/references/book-reader.md` | A complete book reader page.                       |
| `package-root:native_pdf_viewer/CHANGELOG.md`                                           | Changes between versions.                            |
| `package-root:native_pdf_viewer/example/lib/reader_page.dart`                           | The reader of the example app.                       |

Add the server to Claude Code:

```bash
claude mcp add dart -- dart mcp-server
```

Or to Cursor (`.cursor/mcp.json`), Gemini CLI (`.gemini/settings.json`) and other clients that use the same format:

```json
{
  "mcpServers": {
    "dart": {
      "command": "dart",
      "args": ["mcp-server"]
    }
  }
}
```

## Contributing

The example app, the tests and the binding generators are in the [repository](https://github.com/SunnatilloShavkatov/native_pdf_viewer), not all of them in the published package. Start with [AGENTS.md](https://github.com/SunnatilloShavkatov/native_pdf_viewer/blob/main/AGENTS.md).

## License

See [LICENSE](LICENSE).
