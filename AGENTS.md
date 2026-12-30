# AGENTS.md

Guidance for AI coding agents working in this repository. `CLAUDE.md` imports this file.

## Project

`native_pdf_viewer` is a Flutter **plugin** (v0.7.0) that renders PDFs natively and adds text selection, copy, highlights, and optional caching.

- Android: `PdfRenderer` for pages, PDFBox (`com.tom-roush:pdfbox-android`) for text, bridged with **JNI** (`package:jni`). Package `uz.plugin.native_pdf_viewer`, minSdk 24.
- iOS and macOS: PDFKit, bridged with **FFI** (`package:objective_c`). One shared source in `darwin/` (`sharedDarwinSource`); only imports and JPEG encoding differ. Min iOS 15.0, macOS 12.0.
- Windows and Linux: PDFium over **FFI**, all in Dart: `lib/src/native/pdfium_worker.dart` runs in one isolate, because PDFium is not thread safe. `cmake/pdfium.cmake` downloads a fixed release and checks its SHA-256. There is no C++ code. Pages are PNG, because PDFium has no JPEG encoder.
- Cache: `hive_ce` via `HivePdfCache`; `NoPdfCache` is the default.

Public API is exported from `lib/native_pdf_viewer.dart`. Everything under `lib/src/` is internal.

## Layout

| Path                                                   | Contents                                                                                  |
|--------------------------------------------------------|-------------------------------------------------------------------------------------------|
| `lib/native_pdf_viewer.dart`                           | Public exports only. Add new public types here.                                           |
| `lib/src/pdf_document.dart`                            | `PdfDocument`: open (file/bytes/asset/URL), render, text layers, highlights.              |
| `lib/src/pdf_view_controller.dart`                     | `PdfViewController` and `PdfSelection`: selection, copy, highlight.                       |
| `lib/src/widgets/`                                     | `PdfView` (toolbar, selection), `PdfLoader` (opens and disposes), `PdfPageView`, painter. |
| `lib/src/native/`                                      | `PdfNative` interface and `AndroidPdfNative` / `DarwinPdfNative` / `PdfiumPdfNative` implementations.         |
| `lib/src/bindings/`                                    | **Generated** JNI and FFI bindings. Do not hand-edit.                                     |
| `lib/src/cache/`                                       | `PdfCache` interface, `NoPdfCache`, `HivePdfCache`.                                       |
| `lib/src/text/`, `lib/src/highlight/`, `lib/src/util/` | Text layer model, highlight model, LRU cache.                                             |
| `android/src/main/kotlin/uz/plugin/native_pdf_viewer/` | Kotlin side: `PdfViewerApi` facade, plugin, document host, text extractor, callbacks.     |
| `darwin/native_pdf_viewer/Sources/`                    | Swift plugin and API; `native_pdf_viewer_c/` holds the C header and Objective-C wrapper.  |
| `cmake/`, `windows/`, `linux/`                         | CMake that bundles PDFium. Update the version and all hashes together.                    |
| `tool/`                                                | Binding generators: `ffigen.dart` (iOS and macOS), `jnigen.dart` (Android).               |
| `example/`                                             | Demo app; `example/assets/sample.pdf`.                                                    |
| `skills/`                                              | Agent skill and API reference shipped with the package. See [Docs](#docs).                |
| `test/`                                                | Unit tests for the text layer and selection controller.                                   |

## Commands

```bash
flutter pub get
flutter test
dart analyze
dart format --line-length 120 lib test   # analysis_options sets page_width 120
cd example && flutter run                # manual check on a device, simulator or Mac
cd example && flutter test integration_test/native_test.dart -d macos   # native side without a device; one file per run, with the window in front
```

Binding regeneration (only when the native API changes):

```bash
dart run tool/ffigen.dart                # iOS and macOS: from pdf_viewer_api.h
cd example/android && ./gradlew :native_pdf_viewer:compileDebugKotlin && cd ../..
dart run tool/jnigen.dart                # Android: from compiled Kotlin
```

PDFium code on any desktop, without Windows or Linux (skipped when the variable is not set):

```bash
PDFIUM_LIBRARY=/absolute/path/libpdfium.dylib flutter test test/pdf_native_pdfium_test.dart
```

`lib/src/native/pdfium_bindings.dart` is hand-written. A signature must match the PDFium headers, or it crashes.

Android release check (R8 removes classes that only Dart uses, and debug tests do not show it). The results are in logcat:

```bash
cd example && flutter build apk --release -t integration_test/native_test.dart
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -n uz.plugin.pdf_viewer_example/.MainActivity && adb logcat -s flutter
```

A new class in `tool/jnigen.dart` also needs a rule in `android/consumer-rules.pro`.

## Rules for changes

1. **Native API first.** If a feature needs new native behavior, change the Kotlin and Swift/ObjC sources and the PDFium worker, regenerate bindings, then update `PdfNative` and all three implementations together. Never let the implementations drift apart in behavior.
2. **Generated files.** Never edit `*.g.dart` or the generated `pdf_viewer_darwin.m`. Change the source header or the generator and regenerate.
3. **Keep the public surface small.** Anything not exported from `lib/native_pdf_viewer.dart` is private. Do not export `src/` internals without a reason.
4. **Keep the cache contract.** `PdfCache` implementations must work with `NoPdfCache` semantics: a cache miss returns `null` or an empty list, and a write never throws into the viewer. Cache keys must change when the document content changes.
5. **Dispose resources.** `PdfDocument` must be disposed by its owner; the native document is closed in `dispose()`. Do not add paths that leak native handles.
6. **Errors.** Throw `PdfException` for user-facing failures. Do not swallow native errors silently.
7. **Dart style.** Null safety, explicit types on public APIs, `final` by default, and the lints from `analysis_lints`. Follow the existing style: primary-constructor-like declarations are used in several files; match the file you are editing.
8. **Tests.** Add or update tests in `test/` for any change to selection, text layers, highlights, input, or the cache. Pure Dart logic should be testable without a device.
9. **Don't bump versions or the changelog** unless the task is a release. `CHANGELOG.md` currently has a placeholder entry; if you add a real entry, keep it short.
10. **Do not publish `CLAUDE.md`/`AGENTS.md`.** They are listed in `.pubignore`; keep it that way.

## Desktop input

- Touch behavior stays as it is. Mouse-only recognizers use `supportedDevices`; a trackpad arrives as `PointerPanZoom` events.
- Keys are mapped in `lib/src/widgets/pdf_shortcuts.dart`. A key without an effect returns `KeyEventResult.ignored`.
- `PdfView` takes the focus on a mouse click and never on a touch, which would close the keyboard of the app.

## Docs

The readers of the docs are coding agents in apps that use the package. They read them from the published package, through the Dart MCP server (`read_package_uris`, `lsp` hover) or as an installed skill.

| File                                                        | Holds                                                             |
|-------------------------------------------------------------|-------------------------------------------------------------------|
| `README.md`                                                 | Facts, rules, one sample per task, `PdfView` options, errors.      |
| `skills/native-pdf-viewer-usage/SKILL.md`                   | Rules, a complete page, recipes, mistakes to avoid.                |
| `skills/native-pdf-viewer-usage/references/api.md`          | Every public signature, default, precondition and thrown error.    |
| `skills/native-pdf-viewer-usage/references/book-reader.md`  | A complete book reader page.                                       |
| Dartdoc in `lib/`                                           | The same facts per member: what it throws, when it returns null.   |

- A change of the public API or its behavior changes all of these in the same commit.
- State facts, not benefits: units, ranges, defaults, ownership, thrown types, what is not supported.
- Samples must compile. Use `package:material_ui/material_ui.dart`, and never show `src/` imports.
- Do not refer to files that `.pubignore` leaves out; link to the repository instead.
- Keep `README.md` under 30 KB and `SKILL.md` under 500 lines, so that a tool returns them whole.

## Before you finish

- `flutter test` and `dart analyze` pass.
- Changes touching native code: state which platform you could **not** build or run (for example, iOS on a Linux host), so the user can verify it.
- If bindings were regenerated, say so and list the files changed.
