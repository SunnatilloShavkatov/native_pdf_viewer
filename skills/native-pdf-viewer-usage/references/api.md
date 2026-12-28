# native_pdf_viewer API reference

Every public type, with exact signatures, defaults and behavior. All of it comes from
`package:native_pdf_viewer/native_pdf_viewer.dart`. A name that is not here is not public.

Conventions: pages are zero-based. Positions and boxes on a page are normalized 0..1 with a top-left origin.

- [PdfLoader](#pdfloader), [PdfView](#pdfview), [PdfViewController](#pdfviewcontroller), [PdfTextSearcher](#pdftextsearcher)
- [PdfDocument](#pdfdocument), [PdfTextLayer](#pdftextlayer), [Models](#models)
- [Cache](#cache), [Exceptions](#exceptions)

## PdfLoader

A widget that opens a PDF, shows progress or an error, and disposes the document.

```text
const PdfLoader.url(Uri url, {Map<String, String> headers = const {}, Duration timeout = const Duration(seconds: 30),
    int maxBytes = 200 * 1024 * 1024, ...common})
const PdfLoader.file(String path, {...common})
const PdfLoader.asset(String assetName, {AssetBundle? bundle, ...common})
const PdfLoader.bytes(Uint8List bytes, {...common})

common:
  Key? key
  String? password
  PdfCache cache = const NoPdfCache()
  String? cacheKey
  Widget Function(BuildContext context, PdfDocument document)? builder                    // default: PdfView(document: document)
  WidgetBuilder? loadingBuilder                                                          // default: progress indicator
  Widget Function(BuildContext context, Object error, VoidCallback retry)? errorBuilder  // default: icon and retry button
  ValueChanged<PdfDocument>? onLoaded
  void Function(Object error, StackTrace stackTrace)? onError

typedef PdfDocumentWidgetBuilder = Widget Function(BuildContext context, PdfDocument document)
typedef PdfErrorWidgetBuilder = Widget Function(BuildContext context, Object error, VoidCallback retry)
```

- Opens again only when the source, `password` or `cacheKey` changes. Changed `headers`, `timeout`, `maxBytes`, `cache` or
  `bundle` have no effect until then. An equal `Uri` is the same source; another `Uint8List` with equal bytes is not.
- `retry` repeats the opening with the current parameters. For a password, rebuild the loader with `password` instead.
- The document is disposed with the loader, or when another source is opened.
- `error` is any `Object`, usually a `PdfException`. See [Exceptions](#exceptions).
- `onLoaded` runs after the frame that builds the view, so a controller used in `builder` is attached.
- The default error view needs a `MaterialApp` of `package:material_ui`. In an app that uses
  `package:flutter/material.dart`, pass `errorBuilder`.

## PdfView

Shows an open document. Fills its parent, so it needs a bounded size.

```text
const PdfView({
  Key? key,
  required PdfDocument document,
  PdfViewController? controller,
  PdfLayoutMode layoutMode = PdfLayoutMode.continuous,   // continuous, single, spread
  PdfPageTheme pageTheme = PdfPageTheme.light,           // light, sepia, night, black
  bool cropMargins = false,
  Axis scrollDirection = Axis.vertical,
  int initialPage = 0,
  double initialZoom = 1,
  double maxZoom = 4,
  bool doubleTapToZoom = false,
  bool enableTextSelection = true,
  bool showScrollHead = true,
  double pageSpacing = 12,
  Color highlightColor = const Color(0xFFFFEB3B),
  Color selectionColor = const Color(0xFF2196F3),
  Color searchColor = const Color(0xFFFFC107),
  Color currentSearchColor = const Color(0xFFFF5722),
  Color backgroundColor = const Color(0xFFE0E0E0),
  PdfViewLabels labels = const PdfViewLabels(),
  ValueChanged<int>? onPageChanged,
  ValueChanged<double>? onZoomChanged,
  ValueChanged<String?>? onSelectionChanged,
  ValueChanged<Uri>? onLinkTap,
  ValueChanged<PdfTapDetails>? onTap,
})
```

| Parameter             | Behavior                                                                                                                                         |
|-----------------------|--------------------------------------------------------------------------------------------------------------------------------------------------|
| `layoutMode`          | `continuous`: one scrolling list. `single`: one page, turned with a swipe. `spread`: two pages when the view is wider than tall, otherwise one; the first page stands alone. |
| `scrollDirection`     | Direction in which the pages follow each other, in every layout mode.                                                                              |
| `pageTheme`           | Recolors pages, highlights and `backgroundColor`, which `black` ignores; switching is instant. `night` and `black` invert pictures too. Toolbars follow the `Theme` of `package:material_ui`. |
| `cropMargins`         | Hides the margins the pages share. Pages may grow a moment after opening.                                                                           |
| `initialPage`         | Asserted to be at least 0, clamped to the last page. Used when the view is created or gets another `document`. `onPageChanged` is not called for it. |
| `initialZoom`         | Clamped to 1..`maxZoom`. Zoom 1 fits the whole page, but in a vertical `continuous` list only its width.                                             |
| `maxZoom`             | Asserted to be at least 1.                                                                                                                         |
| `doubleTapToZoom`     | A double tap zooms instead of selecting a word. A long press still selects.                                                                          |
| `enableTextSelection` | `false` turns selection by the user off. Saved highlights stay visible and can be tapped. Not a protection of the content.                            |
| `showScrollHead`      | Draggable page indicator while scrolling.                                                                                                          |
| `pageSpacing`         | Gap in `continuous` mode, in logical pixels.                                                                                                        |
| `highlightColor`      | Used by the built-in toolbar only, not by `PdfViewController.highlightSelection`.                                                                    |
| `onPageChanged`       | Gets the zero-based page. An animated jump can report the pages it passes.                                                                           |
| `onZoomChanged`       | Called many times during a pinch.                                                                                                                  |
| `onSelectionChanged`  | Gets the selected text, or null when the selection is cleared.                                                                                       |
| `onLinkTap`           | Gets an `http`, `https`, `mailto` or `tel` address. The viewer never opens one; without this callback the tap does nothing.                           |
| `onTap`               | Not called for a link, a highlight, or a tap that clears a selection.                                                                                |

### Input

Built-in gestures: pinch to zoom, long press or double tap to select a word, tap a highlight to get a toolbar with a delete
button, tap an internal link to follow it.

| Mouse, trackpad, keyboard               | Effect                                                                                       |
|-----------------------------------------|----------------------------------------------------------------------------------------------|
| Mouse drag                              | Selects text on one page, unless `enableTextSelection` is false. It does not scroll.         |
| Cmd or Ctrl + wheel, trackpad pinch     | Zooms around the pointer, from 1 to `maxZoom`.                                               |
| Cmd + C                                 | `copySelection`. Left to the app when nothing is selected.                                   |
| Cmd + A                                 | Selects all text of the page with the selection, or of the current page.                     |
| Cmd + `+`, Cmd + `-`, Cmd + 0           | Zooms by 1.25; back to 1.                                                                    |
| Page Up, Page Down                      | Scrolls 90% of the view, or turns the page in `single` and `spread`.                          |
| Arrows                                  | Scroll 50 logical pixels, or turn the page when there is nothing to scroll in that direction. |
| Escape                                  | `clearSelection`. Left to the app when nothing is selected.                                  |

Shortcuts use Cmd on macOS and iOS, and Ctrl elsewhere. They need the keyboard focus: the view takes it on a mouse click, and
on macOS also when it appears and nothing else has it. `ExcludeFocus` around the view turns them off.

## PdfViewController

A `ChangeNotifier` that moves a `PdfView` and holds its selection. Dispose the ones you create.

```text
PdfViewController()

bool get isAttached                 // true while a PdfView uses it
int get pageCount                   // 0 before the first PdfView; keeps its value after the view is gone
int get currentPage                 // 0 before the first PdfView, then its initialPage
List<int> get currentPages          // two pages in an open spread
double get zoom
void jumpToPage(int page, {bool animate = false})
void goTo(PdfDestination destination, {bool animate = false})
bool nextPage({bool animate = true})
bool previousPage({bool animate = true})
void setZoom(double zoom)
PdfTextSearcher get searcher        // disposed by the controller

PdfSelection? get selection
String? get selectedText
String? get activeHighlightId       // the highlight the user tapped
void selectAll()
void clearSelection()
void selectHighlight(String id)
Future<bool> copySelection()
Future<PdfHighlight?> highlightSelection({int color = 0xFFFFEB3B})
Future<bool> deleteActiveHighlight()
void dispose()
```

- `jumpToPage`, `goTo` and `setZoom` throw `StateError` when `isAttached` is false. `jumpToPage` and `goTo` throw
  `RangeError` for a page that does not exist. `setZoom` clamps to 1..`maxZoom`.
- `nextPage` and `previousPage` return false at the end or start, and when not attached. In an open spread they
  move to the next or previous spread. `currentPage` is its left page, and on the last spread the last page.
- Listeners hear about page, zoom, selection and a new document. They are not told when a view is removed or shows the same
  document again, so do not build UI from `isAttached` alone.
- A `PdfView` that is removed and shown again starts at its `initialPage`.
- `selectAll` selects the text of the page that already has a selection. Without a selection it does nothing.
- `highlightSelection` returns null without a selection. It removes highlights on that page that overlap the new one.
  `color` is ARGB: pass `myColor.toARGB32()`.
- `copySelection` and `deleteActiveHighlight` return false when nothing is selected.
- Public too, but called by `PdfView`; apps do not need them: `void attach(PdfDocument document)`,
  `void startSelection(int page, PdfTextLayer layer, int index)`, `void selectWord(int page, PdfTextLayer layer, int index)`,
  `void extendSelection(int index)`, `void dragSelectionEdge(int fixed, int moving)`.

## PdfTextSearcher

A `ChangeNotifier` of its own. Get it from `controller.searcher`; never create or dispose one.

```text
Future<void> search(String query, {bool caseSensitive = false, bool wholeWord = false})
void next()                         // wraps around; nothing without matches
void previous()
void clear()
String get query
List<PdfTextMatch> get matches      // grows while isSearching
List<PdfTextMatch> matchesOnPage(int page)
int get matchCount
int get currentIndex                // -1 when none
PdfTextMatch? get currentMatch
bool get isSearching
bool get isTruncated                // stopped at PdfTextSearcher.maxMatches, 10000
```

- `search` shows the first match from the current page on, as soon as it is found. A new search or `clear`
  replaces the running one, whose future then completes without an error.
- A blank query only removes the matches.
- The future of `search` fails with `StateError` before a `PdfView` uses the controller, and with `PdfException` when a page
  cannot be read. Await it or handle the error.
- A match does not continue on the next page.

## PdfDocument

An open PDF and a `ChangeNotifier` that announces changed highlights and bookmarks. There is no public constructor.

```text
static Future<PdfDocument> openFile(String path, {String? password, PdfCache cache = const NoPdfCache(), String? cacheKey})
static Future<PdfDocument> openBytes(Uint8List bytes, {String? password, PdfCache cache = const NoPdfCache(), String? cacheKey})
static Future<PdfDocument> openAsset(String assetName, {AssetBundle? bundle, String? password,
    PdfCache cache = const NoPdfCache(), String? cacheKey})
static Future<PdfDocument> openUrl(Uri url, {Map<String, String> headers = const {}, String? password,
    Duration timeout = const Duration(seconds: 30), int maxBytes = 200 * 1024 * 1024,
    PdfCache cache = const NoPdfCache(), String? cacheKey})

int get pageCount
String get cacheKey
Size pageSize(int page)                                   // PDF points; Size.zero for a page that does not exist
Future<Uint8List> renderPage(int page, {required int width})   // JPEG, width in physical pixels
Future<PdfTextLayer> textLayer(int page)
Future<List<PdfOutlineItem>> outline()                    // table of contents; empty when there is none
Future<List<PdfLink>> links(int page)
Future<List<PdfTextMatch>> searchPage(int page, String query, {bool caseSensitive = false, bool wholeWord = false})

List<PdfHighlight> get highlights
List<PdfHighlight> highlightsForPage(int page)
Future<void> addHighlight(PdfHighlight highlight)
Future<void> removeHighlight(String id)
List<int> get bookmarkedPages                             // the reader's own bookmarks
bool isBookmarked(int page)
Future<void> toggleBookmark(int page)                     // RangeError for a page that does not exist
void dispose()
```

- `openFile` takes a file system path, not a `file://` or `content://` URI. Keep the file until `dispose`.
- `openUrl` takes `http` and `https`, needs status 200, and loads the whole file into memory. It has no progress and no
  cancel. `timeout` limits each wait for the server, not the whole download. A `PdfException` does not tell the HTTP status.
  Every call downloads again.
- `openUrl` follows redirects as `dart:io` does, also to another host or to `http`. `Authorization` and `Cookie` are then sent
  only to the same origin, but other headers, such as an API key, go to the new host.
- A `password` that is not null switches the cache off, also when the PDF needs none. Do not pass an empty string.
- Everything except `pageSize`, `pageCount` and the highlight and bookmark getters is asynchronous and runs in the background,
  one job at a time. Many calls in parallel are not faster.
- `renderPage`, `textLayer`, `outline`, `links` and `searchPage` work without a `PdfView`, for example for thumbnails or text
  export. The highlight and bookmark methods do too.
- `renderPage` keeps the last 12 images in memory. Thumbnails wait in the same queue as the visible pages, so request only
  the ones on screen, for example in a `ListView.builder`, and keep each `Future` in your state.
- `renderPage`, `textLayer`, `outline`, `links` and `searchPage` throw `PdfException` when the PDF cannot be read there.
- `addHighlight` checks neither the id, the page nor an overlap. The PDF file itself never changes.
- Call `dispose` once, when no `PdfView` shows the document anymore. Then the methods that render, read, search or change
  highlights and bookmarks throw `StateError`; `textLayer`, `outline` and `links` already at the call, not in the future. The
  getters keep their last values. Work that was waiting ends with `PdfException`.
- Android: `openBytes`, `openAsset` and `openUrl` keep a temporary copy of a PDF without a password in the app's cache
  directory until `dispose`, also without a cache. For a PDF with a password every method writes a decrypted copy there while
  it opens and deletes it before the open completes.

## PdfTextLayer

```text
PdfTextLayer(List<PdfChar> chars)
factory PdfTextLayer.fromJson(String json)
static final PdfTextLayer empty
const PdfChar(String char, Rect box)

List<PdfChar> get chars
bool get isEmpty                    // true for a scanned page; there is no OCR
String textBetween(int start, int end)      // both inclusive
List<Rect> rectsBetween(int start, int end) // one box per line
(int, int) wordBounds(int index)
int? indexAt(Offset point, {double tolerance = 0.012})
```

Plain text of a page:

```dart
final PdfTextLayer layer = await document.textLayer(page);
final String text = layer.isEmpty ? '' : layer.textBetween(0, layer.chars.length - 1);
```

- Check `isEmpty` first: `textBetween` and `rectsBetween` throw `ArgumentError` on an empty layer.
- Do not join `chars` yourself. Android leaves out line breaks, and spaces that are only a gap in the PDF. `textBetween` puts
  them back.
- Indexes into `chars` differ between Android and iOS, so do not store or share them. Store `PdfHighlight`s.

## Models

```text
const PdfHighlight({required String id, required int page, required List<Rect> rects, required String text,
    int color = 0xFFFFEB3B})
factory PdfHighlight.fromJson(Map<String, Object?> json)   // throws when the data is damaged
Map<String, Object?> toJson()

const PdfDestination({required int page, double top = 0})
const PdfOutlineItem({required String title, PdfDestination? destination, List<PdfOutlineItem> children = const []})
const PdfLink({required Rect rect, Uri? uri, PdfDestination? destination})     // either uri or destination
static const Set<String> PdfLink.safeSchemes            // https, http, mailto, tel
static List<PdfLink> PdfLink.listFromJson(String json)
static List<PdfOutlineItem> PdfOutlineItem.listFromJson(String json)
const PdfTextMatch({required int page, required int start, required int end})  // end is inclusive
const PdfSelection({required int page, required int anchor, required int focus})  // int get start, int get end
const PdfTapDetails({required Offset localPosition, int? page, Offset? pagePosition})  // page is null beside the pages
const PdfViewLabels({String copy = 'Copy', String highlight = 'Highlight', String selectAll = 'Select all',
    String clear = 'Clear', String deleteHighlight = 'Delete highlight', String close = 'Close'})

enum PdfLayoutMode { continuous, single, spread }
enum PdfPageTheme { light, sepia, night, black }
```

- `PdfOutlineItem.destination` is null for an item that only groups its children or has no target in this PDF. A destination
  from `outline` or `links` always names an existing page.
- Only `PdfDestination` and `PdfTextMatch` compare by value.

## Cache

```text
abstract interface class PdfCache {
  Future<String?> readTextLayer(String documentKey, int page);
  Future<void> writeTextLayer(String documentKey, int page, String json);
  Future<List<PdfHighlight>> readHighlights(String documentKey);
  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights);
}

abstract interface class PdfBookmarkCache implements PdfCache {
  Future<List<int>> readBookmarks(String documentKey);
  Future<void> writeBookmarks(String documentKey, List<int> pages);
}

const NoPdfCache()                                          // the default, stores nothing

class HivePdfCache implements PdfBookmarkCache
  static Future<HivePdfCache> open({required String path})  // path of a private, writable directory
  Future<void> clear()                                      // removes the data of all documents
```

Default `cacheKey`:

| Opened with | Default key                                              | Pass your own when                                                   |
|-------------|----------------------------------------------------------|----------------------------------------------------------------------|
| `openFile`  | path, size and modification time                         | the path changes between launches, or is longer than 240 bytes       |
| `openBytes` | length and a fingerprint of the first and last 64 KB     | you have a stable id                                                 |
| `openAsset` | `asset:` and the asset name                              | an app update changes the asset                                      |
| `openUrl`   | the full URL with its query                              | the URL is signed, is longer than 240 bytes, or its content changes |

- Write `implements PdfCache`, not `extends`. A miss returns null or an empty list. An error thrown by a cache is reported to
  `FlutterError.reportError` and does not reach the app.
- `HivePdfCache` keeps keys of at most 255 bytes in UTF-8, and the page number is added to yours. Data under a longer key
  cannot be read back, and a key that is cut inside a non-ASCII character can stop the whole cache from opening again. Keep
  `cacheKey` under 240 bytes; for a long path or URL pass a short ASCII key.
- `HivePdfCache.open` calls `Hive.init(path)`. If the app uses `hive_ce` itself, pass the same directory. Later calls return the
  first instance and ignore `path`.
- The data is not encrypted: it holds the text of the pages.
- Dispose open documents before `clear()`. An open one writes its highlights and bookmarks back on its next change,
  and a text extraction that is still running can write its page after `clear()`.

## Exceptions

```text
const PdfException(String message)                                                     // implements Exception
const PdfPasswordException(String message, {required bool isWrongPassword})            // extends PdfException
bool get isWrongPassword                                                               // false when no password was given
```

| Thrown                 | When                                                                                               |
|------------------------|----------------------------------------------------------------------------------------------------|
| `PdfPasswordException` | The PDF needs a password, or the given one is wrong. Catch it before `PdfException`.                  |
| `PdfException`         | The PDF cannot be opened, downloaded, rendered or read. `message` can contain a path or an address. |
| `FlutterError`         | `openAsset` with an asset that is not in `pubspec.yaml`.                                              |
| `UnsupportedError`     | A document is opened on Windows, Linux or in `flutter test`. `openUrl` downloads first, so in a test it throws `PdfException`. |
| `StateError`           | The document is disposed, or the controller has no `PdfView`.                                        |
| `RangeError`           | A page that does not exist in `jumpToPage`, `goTo` or `toggleBookmark`.                              |

Failures inside an open `PdfView`, such as a page that cannot be rendered, are reported to `FlutterError.reportError` and not
thrown.
