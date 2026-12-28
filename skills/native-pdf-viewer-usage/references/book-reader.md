# A complete book reader page

It continues on the last page and has bookmarks, contents and a night mode. Whoever opened the document disposes it, so this
page only disposes its controller. Read [SKILL.md](../SKILL.md) first.

```dart
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

class BookPage extends StatefulWidget {
  const BookPage({super.key, required this.document, required this.lastPage, required this.onPageChanged});

  final PdfDocument document;
  final int lastPage; // the page you saved, or 0
  final ValueChanged<int> onPageChanged; // save the page here

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  final PdfViewController _controller = PdfViewController();
  bool _night = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleBookmark() async {
    final List<int> marked = _controller.currentPages.where(widget.document.isBookmarked).toList();
    for (final int page in marked.isEmpty ? <int>[_controller.currentPage] : marked) {
      await widget.document.toggleBookmark(page);
    }
  }

  /// Every chapter with its depth, so a nested one can be reached too.
  Iterable<(int, PdfOutlineItem)> _flatten(List<PdfOutlineItem> items, int depth) sync* {
    for (final PdfOutlineItem item in items) {
      yield (depth, item);
      yield* _flatten(item.children, depth + 1);
    }
  }

  Future<void> _showContents() async {
    List<(int, PdfOutlineItem)> chapters;
    try {
      chapters = _flatten(await widget.document.outline(), 0).toList();
    } on PdfException {
      chapters = <(int, PdfOutlineItem)>[]; // damaged contents: the bookmarks can still be shown
    }
    if (!mounted) return;
    final PdfDestination? target = await showModalBottomSheet<PdfDestination>(
      context: context,
      builder: (BuildContext context) => ListView(
        children: <Widget>[
          for (final int page in widget.document.bookmarkedPages)
            ListTile(
              leading: const Icon(Icons.bookmark),
              title: Text('Page ${page + 1}'),
              onTap: () => Navigator.pop(context, PdfDestination(page: page)),
            ),
          for (final (int depth, PdfOutlineItem item) in chapters)
            ListTile(
              contentPadding: EdgeInsetsDirectional.only(start: 16 + 16.0 * depth, end: 16),
              title: Text(item.title),
              enabled: item.destination != null,
              onTap: () => Navigator.pop(context, item.destination),
            ),
        ],
      ),
    );
    if (target != null && mounted) _controller.goTo(target);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: _night ? ThemeData.dark() : ThemeData.light(), // the bars around the page
    child: Scaffold(
      appBar: AppBar(
        title: ListenableBuilder(
          listenable: _controller,
          builder: (BuildContext context, Widget? child) =>
              Text('${_controller.currentPage + 1} / ${widget.document.pageCount}'),
        ),
        actions: <Widget>[
          ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[_controller, widget.document]),
            builder: (BuildContext context, Widget? child) => IconButton(
              tooltip: 'Bookmark',
              icon: Icon(
                _controller.currentPages.any(widget.document.isBookmarked) ? Icons.bookmark : Icons.bookmark_border,
              ),
              onPressed: _toggleBookmark,
            ),
          ),
          IconButton(tooltip: 'Contents', icon: const Icon(Icons.toc), onPressed: _showContents),
          IconButton(
            tooltip: 'Night mode',
            icon: const Icon(Icons.dark_mode),
            onPressed: () => setState(() => _night = !_night),
          ),
        ],
      ),
      body: PdfView(
        document: widget.document,
        controller: _controller,
        layoutMode: PdfLayoutMode.spread,
        scrollDirection: Axis.horizontal,
        cropMargins: true,
        pageTheme: _night ? PdfPageTheme.night : PdfPageTheme.light,
        initialPage: widget.lastPage,
        onPageChanged: widget.onPageChanged,
      ),
    ),
  );
}
```

What keeps the reader's place:

| What                     | Who keeps it                                                                    |
|--------------------------|---------------------------------------------------------------------------------|
| Bookmarks and highlights | The package, when the document is opened with a `cache` and without a password. |
| Last page                | The app: save the page from `onPageChanged` and pass it back as `initialPage`.  |
| Layout, colors, margins  | The app, with its other settings.                                               |

- `night` and `black` invert pictures too. For books with many pictures offer `sepia`.
- Do not wrap `PdfView` in a `ColorFiltered`: it would recolor the toolbars. Use `pageTheme`.
- To hide the bars on a tap, use `PdfView.onTap`.

A larger reader, with a library, search, a page slider and page turning at the edges, is in the example app of the package:
`package-root:native_pdf_viewer/example/lib/reader_page.dart`.
