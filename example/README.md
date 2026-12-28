# Book Reader

A small book reader that shows what `native_pdf_viewer` can do.

- **Library:** every book shows how far it was read and opens on the last page.
- **Pages:** swipe, or tap near the left or right edge. A tap in the middle hides or shows the bars, a double tap zooms.
- **Navigation:** a slider, "go to page", bookmarks, the table of contents, and search.
- **Display:** light, sepia, night and black colors; pages (two side by side in landscape) or continuous scrolling;
  hidden margins for larger text.
- **Text:** a long press or a mouse drag selects text to copy or highlight. Highlights stay between launches, except in protected files.

The password of the protected book is `demo`.

The commands need a clone of the repository; the published package contains only `lib/`, `assets/` and `pubspec.yaml`:

```bash
flutter run
flutter test                    # widget tests, no device needed
flutter test integration_test   # native side, on a device, emulator or desktop
```

| File                                     | Contents                                              |
|------------------------------------------|-------------------------------------------------------|
| `lib/main.dart`                          | Starts the app.                                       |
| `lib/library_page.dart`                  | The books; opens a document and asks for a password.  |
| `lib/password_dialog.dart`               | Asks for a password, also after a wrong one.          |
| `lib/reader_page.dart`                   | The reader: `PdfView` with its bars.                  |
| `lib/reader_tap_zones.dart`              | Page turning with a tap at the edge.                  |
| `lib/reader_bottom_bar.dart`             | Slider, page buttons, "go to page".                   |
| `lib/reader_sheets.dart`                 | Bookmarks, table of contents and display settings.    |
| `lib/reader_theme.dart`                  | Page theme with matching colors for the bars.         |
| `lib/reading_store.dart`                 | Last pages and settings, saved as JSON.               |
