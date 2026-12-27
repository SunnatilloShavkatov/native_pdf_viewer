<picture>
  <source media="(prefers-color-scheme: dark)" srcset="doc/logo/logo_dark.png">
  <img src="doc/logo/logo.png" alt="native_pdf_viewer logo" width="480">
</picture>

# native_pdf_viewer

A Flutter PDF viewer with native rendering, navigation, zoom, text search, text selection, copy, and highlights.

- **Android:** pages rendered with `PdfRenderer`, text extracted with PDFBox (`com.tom-roush:pdfbox-android`), bridged via JNI (`jni`).
- **iOS:** pages rendered and text extracted with PDFKit, bridged via FFI (`objective_c`).
- **Caching:** optional text layer and highlight persistence with `hive_ce`.

## Features

- Open PDFs from a file path, bytes, a Flutter asset, or a URL.
- Open password-protected PDFs.
- Scroll continuously or page by page, vertically or horizontally.
- Go to a page or bookmark, zoom from code, and drag the page indicator to move fast.
- Read like a book: two pages side by side in landscape, hidden margins, and light, sepia, night or black colors.
- Bookmark pages.
- Search the whole document, with match case and whole word options.
- Read the outline (table of contents) and follow links.
- Select text with a double tap or a long press, and copy it.
- Create highlights, select them, and delete them.
- Cache extracted text and highlights between app launches (optional).

## Requirements

| Platform | Minimum              |
|----------|----------------------|
| Flutter  | 3.47.0               |
| Dart     | 3.13.0               |
| Android  | API 24 (Android 7.0) |
| iOS      | 15.0                 |

## Installation

```bash
flutter pub add native_pdf_viewer
```

## Usage

### Show a PDF

```dart
import 'package:flutter/material.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key});

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  final PdfViewController _controller = PdfViewController();
  PdfDocument? _document;

  @override
  void initState() {
    super.initState();
    PdfDocument.openAsset('assets/sample.pdf').then((doc) {
      if (!mounted) return doc.dispose(); // the page was closed while the PDF was opening
      setState(() => _document = doc);
    });
  }

  @override
  void dispose() {
    _document?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final document = _document;
    if (document == null) return const Center(child: CircularProgressIndicator());
    return PdfView(document: document, controller: _controller);
  }
}
```

### Open a document

```dart
// From a file on disk
final doc = await PdfDocument.openFile('/path/to/file.pdf');

// From bytes already in memory
final doc = await PdfDocument.openBytes(bytes, cacheKey: 'invoice-42');

// From a bundled asset (declare it under `assets:` in your pubspec)
final doc = await PdfDocument.openAsset('assets/sample.pdf');

// Downloaded over HTTP(S)
final doc = await PdfDocument.openUrl(Uri.parse('https://example.com/a.pdf'));
```

Always call `document.dispose()` when you are done with it.

`openUrl` stops after `timeout` (30 seconds) or `maxBytes` (200 MB); both can be changed.

### Password-protected PDFs

Every `open` method takes a `password`. Without the right one it throws `PdfPasswordException`:

```dart
try {
  doc = await PdfDocument.openFile(path, password: password);
} on PdfPasswordException catch (e) {
  // Ask the user again. e.isWrongPassword is false when no password was given.
}
```

A document opened with a password is never written to the cache, so its text and highlights are not kept on disk.

### Navigate and zoom

Pages are zero-based. The controller works once a `PdfView` uses it (`controller.isAttached`).

```dart
controller.jumpToPage(4);
controller.jumpToPage(4, animate: true);
controller.nextPage(); // false on the last page
controller.previousPage();
controller.setZoom(2); // 1 fits the page to the view

controller.currentPage;
controller.currentPages; // both pages when two are side by side
controller.pageCount;
controller.zoom;
```

The controller notifies its listeners when these values change.

### Search

```dart
await controller.searcher.search('invoice', caseSensitive: false, wholeWord: false);
controller.searcher.next();
controller.searcher.previous();
controller.searcher.clear();
```

`searcher` is a `ChangeNotifier`: listen to it to show `currentIndex`, `matchCount` and `isSearching`. A search stops at 10,000 matches (`isTruncated`). The different apostrophes of Uzbek text (`o‘`, `o'`) match each other.

### Outline and links

```dart
final List<PdfOutlineItem> outline = await document.outline();
final PdfDestination? target = outline.first.destination;
if (target != null) controller.goTo(target);
```

Links inside the document are followed on tap. Web, mail and phone links are only reported, never opened:

```dart
PdfView(
  document: document,
  onLinkTap: (Uri uri) {
    // The address comes from the PDF: show it and ask before opening it, for example with url_launcher.
  },
)
```

Links with any other scheme, such as `javascript:` or `file:`, are ignored.

### Copy and highlight

```dart
final controller = PdfViewController();

// Pass the same controller to PdfView, then act on the selection:
final String? text = controller.selectedText;
await controller.copySelection();
final PdfHighlight? highlight = await controller.highlightSelection(color: 0xFFFFEB3B);
await controller.deleteActiveHighlight();
controller.clearSelection();
```

Highlights are stored on the `PdfDocument`. Read them with `document.highlights` or `document.highlightsForPage(page)`, add with `addHighlight`, and remove with `removeHighlight(id)`. The document notifies its listeners when they change.

### Read like a book

```dart
PdfView(
  document: document,
  controller: controller,
  layoutMode: PdfLayoutMode.spread, // two pages in landscape, one in portrait
  scrollDirection: Axis.horizontal,
  cropMargins: true,
  pageTheme: PdfPageTheme.sepia,
)
```

Bookmark pages on the document. It notifies its listeners when bookmarks change:

```dart
await document.toggleBookmark(controller.currentPage);
document.isBookmarked(4);
document.bookmarkedPages; // zero-based, in page order
```

### Persist text layers, highlights and bookmarks

```dart
final cache = await HivePdfCache.open(path: appDocsDir.path);
final doc = await PdfDocument.openUrl(url, cache: cache);
```

Without a cache argument the default `NoPdfCache` is used, so nothing is persisted.

To use your own storage, implement `PdfCache`:

```dart
abstract class PdfCache {
  Future<String?> readTextLayer(String documentKey, int page);
  Future<void> writeTextLayer(String documentKey, int page, String json);
  Future<List<PdfHighlight>> readHighlights(String documentKey);
  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights);
}
```

To keep bookmarks too, implement `PdfBookmarkCache`, which adds `readBookmarks` and `writeBookmarks`.

The cache key decides when cached data is reused:

- `openFile`: defaults to path + file size + modification time, so an edited file gets a fresh cache.
- `openBytes` / `openAsset` / `openUrl`: default to a content fingerprint, the asset name, or the URL. If the content behind a URL changes, pass a new `cacheKey` to avoid stale highlights.

### Widget options

`PdfView` accepts:

| Parameter            | Default         | Purpose                                                                                                             |
|----------------------|-----------------|---------------------------------------------------------------------------------------------------------------------|
| `document`           | required        | The open `PdfDocument`.                                                                                             |
| `controller`         | internal        | Pass your own to navigate, zoom, search, copy or highlight from outside.                                            |
| `layoutMode`         | `continuous`    | `PdfLayoutMode.continuous`, `single` for one page at a time, or `spread` for two pages side by side in a wide view. |
| `pageTheme`          | `light`         | `PdfPageTheme.light`, `sepia`, `night`, or `black` for OLED screens.                                                |
| `cropMargins`        | `false`         | Hides the empty margins, so the text is larger.                                                                     |
| `scrollDirection`    | `Axis.vertical` | Direction in which the pages follow each other.                                                                     |
| `initialPage`        | `0`             | Zero-based page shown first.                                                                                        |
| `initialZoom`        | `1`             | Zoom at the start.                                                                                                  |
| `maxZoom`            | `4`             | Largest zoom. The smallest is 1.                                                                                    |
| `doubleTapToZoom`    | `false`         | A double tap zooms instead of selecting a word.                                                                     |
| `showScrollHead`     | `true`          | Draggable page indicator while scrolling.                                                                           |
| `pageSpacing`        | `12`            | Gap between pages in continuous mode, in logical pixels.                                                            |
| `highlightColor`     | yellow          | Color used by the toolbar's highlight action.                                                                       |
| `selectionColor`     | blue            | Color of the selection overlay.                                                                                     |
| `searchColor`        | amber           | Color of the search matches.                                                                                        |
| `currentSearchColor` | deep orange     | Color of the match shown now.                                                                                       |
| `backgroundColor`    | light grey      | Background behind the pages.                                                                                        |
| `onPageChanged`      | none            | Called with the zero-based page.                                                                                    |
| `onZoomChanged`      | none            | Called with the zoom.                                                                                               |
| `onSelectionChanged` | none            | Called with the selected text, or null when it is cleared.                                                          |
| `onLinkTap`          | none            | Called with the address of a tapped web, mail or phone link.                                                        |

## Error handling

Failures are thrown as `PdfException`, for example when a URL download returns a non-200 status:

```dart
try {
  final doc = await PdfDocument.openUrl(uri);
} on PdfException catch (e) {
  debugPrint(e.message);
}
```

## Use with AI agents

The package ships an [agent skill](skills/native-pdf-viewer-usage/SKILL.md): rules, a complete page and common mistakes. In your app, install it for your coding agent (Claude Code, Cursor, Codex and others):

```bash
dart run skills@ get
```

The [Dart MCP server](https://docs.flutter.dev/ai/mcp-server) comes with the Dart SDK and lets the agent read this package's docs and source, analyze the code, and run the app. For Claude Code:

```bash
claude mcp add dart -- dart mcp-server
```

For Cursor (`.cursor/mcp.json`), Gemini CLI (`.gemini/settings.json`) and other clients that use the same format:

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

Then ask, for example: *"Add a PDF page with search using native_pdf_viewer."* Without the skill installed, point the agent to `package-root:native_pdf_viewer/skills/native-pdf-viewer-usage/SKILL.md`.

## Example

The `example/` app shows search, bookmarks, links, page modes, zoom, and a protected PDF:

```bash
cd example
flutter run
```

## Development

Native bindings are generated, not hand-written. Regenerate them only when the native API changes:

| Output                                                                                                                  | Source                                                               | Command                                                                                                              |
|-------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------|
| `lib/src/bindings/pdf_viewer_darwin.g.dart` and `ios/native_pdf_viewer/Sources/native_pdf_viewer_c/pdf_viewer_darwin.m` | `ios/native_pdf_viewer/Sources/native_pdf_viewer_c/pdf_viewer_api.h` | `dart run tool/ffigen.dart`                                                                                          |
| `lib/src/bindings/pdf_viewer_api.g.dart`                                                                                | Compiled Kotlin `PdfViewerApi`                                       | `cd example/android && ./gradlew :native_pdf_viewer:compileDebugKotlin && cd ../..` then `dart run tool/jnigen.dart` |

Run tests and analysis:

```bash
flutter test
dart analyze
```

Check the native side on a device or emulator:

```bash
cd example
flutter test integration_test/native_test.dart
```

See [CLAUDE.md](CLAUDE.md) / [AGENTS.md](AGENTS.md) for contributor and AI-agent guidelines.

## Known limitations

- Text selection depends on the PDF containing extractable text; scanned pages without an OCR layer have no selectable text.
- `PdfPageTheme.night` and `black` also invert the pictures on a page.
- Rendered pages are kept in a small in-memory LRU (12 pages per document).

## License

See [LICENSE](LICENSE).
