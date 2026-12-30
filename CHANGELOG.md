## 0.8.0

* **Breaking, Android:** PDFBox is no longer bundled, which makes an app about 1.6 MB or more smaller. On Android
  `textLayer`, `outline` and `links` now return an empty list, so there is no text search, text selection, new
  highlights, PDF links or table of contents. Rendering, zoom, bookmarks and the other platforms are unchanged.

## 0.7.0

* **Breaking:** password-protected files are no longer supported; opening one throws `PdfException`. `PdfPasswordException` and the `password` parameter of the open methods and of `PdfLoader` are removed.
* Android: BouncyCastle is no longer bundled, which makes an app about 4 MB smaller.

## 0.6.0

* Windows and Linux are supported on x64 and arm64, with PDFium. The first build downloads PDFium from GitHub and checks its SHA-256; the README tells how to build without internet access.
* `PdfDocument.renderPage` returns PNG on Windows and Linux, and JPEG on the other platforms as before.
* Open documents from one isolate only on Windows and Linux, because PDFium is not thread safe.
* The public API does not change.

## 0.5.0

* macOS 12 or later is supported, with the same PDFKit code as iOS. An app that uses `openUrl` in the App Sandbox needs the entitlement `com.apple.security.network.client`.
* `PdfView` selects text with a mouse drag, zooms with a trackpad pinch and cmd/ctrl + wheel, and handles the keys for copy, select all, zoom, pages, arrows and Escape. The cursor changes over text and links.
* Android: PDFs open in release builds. R8 removed the classes that Dart calls through JNI, because the package had no keep rules.
* iOS: a rendered page is exactly as wide as asked. Before, it could be one pixel narrower.
* README and agent skill are rewritten for AI coding agents: facts, units, defaults, ownership and thrown errors. The skill has new references: `api.md` with the whole public API, and `book-reader.md` with a complete reader page.
* Install the skill with `dart run skills@ get --package native_pdf_viewer --all`.
* Dartdoc says what each member throws and when it returns null.
* `HivePdfCache` keeps the data of a `cacheKey` of any length. Before, highlights, bookmarks and text under a key over 255 bytes in UTF-8, for example a long URL or a Cyrillic path, were lost when the document was opened again.
* `HivePdfCache.open` opens a cache again that such a key made unreadable. Only the entries with a broken key are removed.
* A document that is disposed while it reads a page no longer writes the text of the page to the cache.
* The Dart and native API do not change. New dependency: `crypto`.

## 0.4.0

* `PdfView.onTap` reports taps on and beside the pages with `PdfTapDetails`, for example to show or hide the bars of a reader.
* `PdfView.enableTextSelection: false` turns off text selection. `PdfView.labels` translates the tooltips of the toolbars with `PdfViewLabels`.
* `PdfLoader.onLoaded` and `onError` report how opening a document ended.
* A page that cannot be rendered is reported to `FlutterError`. When only a sharper image fails, the page keeps the one it has.
* Zooming no longer jumps when a third finger replaces one of a pinch.
* A download header that is not valid throws a `PdfException` that does not contain its value.
* Android: a Flutter engine that ends no longer closes the documents of another one, running out of memory while opening a document is reported instead of ending the app, and temporary copies left by a killed app are deleted at the next start.
* iOS: page sizes are read once when a document opens, and a closed document is released off the main thread.
* iOS: the package is built with Swift Package Manager only, and the podspec is removed. Flutter uses Swift Package Manager by default; an app that turned it off has to turn it on again.
* All public members are documented. README: a guide for apps that use `syncfusion_flutter_pdfviewer`.

## 0.3.0

* `PdfLoader` shows a PDF with one widget: `PdfLoader.url`, `file`, `asset` or `bytes`. It opens the document, shows progress or an error with a retry button, and disposes the document. `builder`, `loadingBuilder` and `errorBuilder` change what is shown.

## 0.2.1

* `HivePdfCache` opens faster and uses less memory: it loads a text layer, highlight or bookmark only when it is needed. Existing caches keep working.
* Update `hive_ce` to 2.27.0.
* README: a full guide to reading like a book, with a complete book page.
* README and agent skill: the samples use `package:material_ui` instead of `package:flutter/material.dart`.

## 0.2.0

* Read like a book: `PdfLayoutMode.spread` shows two pages side by side in a wide view and one in a tall view.
* `cropMargins` hides the empty margins of the pages, so the text is larger.
* `pageTheme` recolors the pages: `PdfPageTheme.sepia`, `night`, or `black` for OLED screens.
* Bookmark pages with `PdfDocument.toggleBookmark`, `isBookmarked` and `bookmarkedPages`. `HivePdfCache` keeps them between launches; other caches can implement `PdfBookmarkCache`.
* `PdfViewController.currentPages` lists both pages of a spread.
* Fast calls of `nextPage` and `previousPage` all count, also while a page turn is running.
* A new layout mode or a turned device keeps the place on the page, not only the page.
* The image of a page is loaded before its text and links.
* `PdfLayoutMode` has a new value, so a `switch` over it without a default case needs one more branch.

## 0.1.1

* Add an agent skill (`skills/`) so AI coding agents use the package correctly; install it with `dart run skills@ get`.
* README: how to use the package with AI agents and the Dart MCP server.
* README: the sample page disposes a document that finishes opening after the page is closed.

## 0.1.0

* Initial release.
* Native PDF rendering on Android (`PdfRenderer`) and iOS (PDFKit).
* Open documents from a file, bytes, an asset, or a URL.
* Open password-protected documents.
* Continuous or single-page layout, page navigation, and zoom.
* Text search, outline (table of contents), and links.
* Page text selection, copy, and highlights.
* Optional text layer and highlight cache with `HivePdfCache`.
