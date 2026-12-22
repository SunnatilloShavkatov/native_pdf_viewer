# Book Reader

A small book reader that shows what `native_pdf_viewer` can do.

- **Library:** every book shows how far it was read and opens on the last page.
- **Pages:** swipe, or tap near the left or right edge. A tap in the middle hides or shows the bars, a double tap zooms.
- **Navigation:** a slider, "go to page", the table of contents, and search.
- **Display:** light, sepia and night colors; pages or continuous scrolling.
- **Text:** a long press selects text to copy or highlight. Highlights stay between launches, except in protected files.

The password of the protected book is `demo`.

```bash
flutter run
flutter test                    # widget tests, no device needed
flutter test integration_test   # native side, on a device or emulator
```

| File                                     | Contents                                              |
|------------------------------------------|-------------------------------------------------------|
| `lib/library_page.dart`                  | The books; opens a document and asks for a password.  |
| `lib/reader_page.dart`                   | The reader: `PdfView` with its bars.                  |
| `lib/reader_tap_zones.dart`              | Page turning with a tap at the edge.                  |
| `lib/reader_bottom_bar.dart`             | Slider, page buttons, "go to page".                   |
| `lib/reader_sheets.dart`                 | Table of contents and display settings.               |
| `lib/reader_theme.dart`                  | Color filters for sepia and night.                    |
| `lib/reading_store.dart`                 | Last pages and settings, saved as JSON.               |
