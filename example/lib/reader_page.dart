import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer_example/reader_bottom_bar.dart';
import 'package:native_pdf_viewer_example/reader_sheets.dart';
import 'package:native_pdf_viewer_example/reader_tap_zones.dart';
import 'package:native_pdf_viewer_example/reader_theme.dart';
import 'package:native_pdf_viewer_example/reading_store.dart';

/// Shows one book from the page where the user stopped. A tap in the middle of the page hides or shows the bars.
///
/// Owns [document] and disposes it.
class ReaderPage extends StatelessWidget {
  const new({super.key, required this.bookId, required this.title, required this.document, required this.store});

  final String bookId;
  final String title;
  final PdfDocument document;
  final ReadingStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (BuildContext context, Widget? child) => Theme(
      data: store.theme.themeData,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: store.theme.brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: _Reader(page: this, theme: store.theme, layout: store.layout, cropMargins: store.cropMargins),
      ),
    ),
  );
}

class _Reader extends StatefulWidget {
  const new({required this.page, required this.theme, required this.layout, required this.cropMargins});

  final ReaderPage page;
  final ReaderTheme theme;
  final PdfLayoutMode layout;
  final bool cropMargins;

  @override
  State<_Reader> createState() => _ReaderState();
}

class _ReaderState extends State<_Reader> {
  final PdfViewController _controller = PdfViewController();
  final TextEditingController _query = TextEditingController();
  List<Chapter> _chapters = const <Chapter>[];
  bool _barsVisible = true;
  bool _searching = false;

  /// True after a tap on a web link, which must not toggle the bars too. The next touch resets it.
  bool _linkTapped = false;

  PdfDocument get _document => widget.page.document;

  late final int _initialPage = widget.page.store.progressOf(widget.page.bookId)?.page ?? 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    unawaited(_loadChapters());
  }

  @override
  void dispose() {
    widget.page.store.flush();
    _document.dispose();
    _controller.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadChapters() async {
    try {
      final List<Chapter> chapters = Chapter.flatten(await _document.outline());
      if (mounted) {
        setState(() => _chapters = chapters);
      }
    } on Object catch (e) {
      // The book can be read without its contents.
      debugPrint('The table of contents cannot be read: $e');
    }
  }

  /// The selection toolbar appears where the bottom bar is.
  void _onControllerChanged() {
    if (_barsVisible && (_controller.selection != null || _controller.activeHighlightId != null)) {
      setState(() => _barsVisible = false);
    }
  }

  void _onPageChanged(int page) =>
      widget.page.store.saveProgress(widget.page.bookId, BookProgress(page: page, pageCount: _document.pageCount));

  void _onCenterTap() {
    if (!_linkTapped) {
      setState(() => _barsVisible = !_barsVisible);
    }
  }

  /// A link comes from the file, so show where it goes. A real app would open it after the user agrees.
  void _onLinkTap(Uri uri) {
    _linkTapped = true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Link: $uri')));
  }

  void _setSearching(bool searching) {
    setState(() => _searching = searching);
    if (!searching) {
      _query.clear();
      _controller.searcher.clear();
    }
  }

  Future<void> _showContents() async {
    final PdfDestination? destination = await ContentsSheet.show(
      context,
      chapters: _chapters,
      bookmarks: _document.bookmarkedPages,
      current: Chapter.at(_chapters, _controller.currentPage),
    );
    if (destination != null && mounted) {
      _controller.goTo(destination);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_searching,
    onPopInvokedWithResult: (bool didPop, Object? result) {
      if (!didPop) {
        _setSearching(false);
      }
    },
    child: Scaffold(
      // The page must not shrink when the keyboard opens for a search.
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _book(),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _SlidingBar(visible: _barsVisible, hiddenOffset: const Offset(0, -1), child: _topBar()),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _SlidingBar(
              visible: _barsVisible,
              hiddenOffset: const Offset(0, 1),
              child: ReaderBottomBar(controller: _controller, pageCount: _document.pageCount),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _book() => ColoredBox(
    color: widget.theme.margin,
    child: SafeArea(
      child: Listener(
        onPointerDown: (PointerDownEvent _) => _linkTapped = false,
        child: ReaderTapZones(
          controller: _controller,
          turnsPages: widget.layout != PdfLayoutMode.continuous,
          onCenterTap: _onCenterTap,
          child: PdfView(
            document: _document,
            controller: _controller,
            layoutMode: widget.layout,
            pageTheme: widget.theme.pageTheme,
            cropMargins: widget.cropMargins,
            scrollDirection: widget.layout == PdfLayoutMode.continuous ? Axis.vertical : Axis.horizontal,
            initialPage: _initialPage,
            doubleTapToZoom: true,
            onPageChanged: _onPageChanged,
            onLinkTap: _onLinkTap,
          ),
        ),
      ),
    ),
  );

  PreferredSizeWidget _topBar() => _searching
      ? AppBar(
          leading: IconButton(
            tooltip: 'Close search',
            icon: const Icon(Icons.close),
            onPressed: () => _setSearching(false),
          ),
          title: TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Search in the book', border: InputBorder.none),
            onSubmitted: (String query) => unawaited(_controller.searcher.search(query)),
          ),
          actions: <Widget>[_SearchControls(searcher: _controller.searcher)],
        )
      : AppBar(
          title: ListenableBuilder(listenable: _controller, builder: (BuildContext context, Widget? child) => _title()),
          actions: <Widget>[
            IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: () => _setSearching(true)),
            ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[_controller, _document]),
              builder: (BuildContext context, Widget? child) => _bookmarkButton(),
            ),
            ListenableBuilder(
              listenable: _document,
              builder: (BuildContext context, Widget? child) => IconButton(
                tooltip: 'Contents',
                icon: const Icon(Icons.toc),
                onPressed: _chapters.isEmpty && _document.bookmarkedPages.isEmpty ? null : _showContents,
              ),
            ),
            IconButton(
              tooltip: 'Display',
              icon: const Icon(Icons.text_format),
              onPressed: () => unawaited(DisplaySheet.show(context, widget.page.store)),
            ),
          ],
        );

  /// Stands for both pages when two are shown.
  Widget _bookmarkButton() {
    final List<int> bookmarked = _controller.currentPages.where(_document.isBookmarked).toList();
    return IconButton(
      tooltip: bookmarked.isEmpty ? 'Bookmark this page' : 'Remove bookmark',
      icon: Icon(bookmarked.isEmpty ? Icons.bookmark_border : Icons.bookmark),
      onPressed: () {
        for (final int page in bookmarked.isEmpty ? <int>[_controller.currentPage] : bookmarked) {
          unawaited(_document.toggleBookmark(page));
        }
      },
    );
  }

  Widget _title() {
    final Chapter? chapter = Chapter.at(_chapters, _controller.currentPage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(widget.page.title, overflow: TextOverflow.ellipsis),
        if (chapter != null)
          Text(chapter.title, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Slides [child] off the screen when it is not [visible].
class _SlidingBar extends StatelessWidget {
  const new({required this.visible, required this.hiddenOffset, required this.child});

  final bool visible;
  final Offset hiddenOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: !visible,
    child: ExcludeSemantics(
      excluding: !visible,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : hiddenOffset,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          child: child,
        ),
      ),
    ),
  );
}

/// Match counter with previous and next buttons.
class _SearchControls extends StatelessWidget {
  const new({required this.searcher});

  final PdfTextSearcher searcher;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: searcher,
    builder: (BuildContext context, Widget? child) => Row(
      children: <Widget>[
        if (searcher.query.isNotEmpty) Text('${searcher.currentIndex + 1} / ${searcher.matchCount}'),
        IconButton(
          tooltip: 'Previous match',
          icon: const Icon(Icons.keyboard_arrow_up),
          onPressed: searcher.matchCount == 0 ? null : searcher.previous,
        ),
        IconButton(
          tooltip: 'Next match',
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: searcher.matchCount == 0 ? null : searcher.next,
        ),
      ],
    ),
  );
}
