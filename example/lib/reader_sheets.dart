import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer_example/reader_theme.dart';
import 'package:native_pdf_viewer_example/reading_store.dart';

/// One line of the table of contents.
@immutable
class Chapter {
  const new({required this.title, required this.depth, required this.destination});

  final String title;
  final int depth;

  /// Null for a heading that only groups the chapters below it.
  final PdfDestination? destination;

  /// Puts the outline tree into one list, in reading order.
  static List<Chapter> flatten(List<PdfOutlineItem> items, {int depth = 0}) => <Chapter>[
    for (final PdfOutlineItem item in items) ...<Chapter>[
      Chapter(title: item.title, depth: depth, destination: item.destination),
      ...flatten(item.children, depth: depth + 1),
    ],
  ];

  /// The chapter that [page] belongs to: the last one that starts on it or before it.
  static Chapter? at(List<Chapter> chapters, int page) {
    Chapter? found;
    for (final Chapter chapter in chapters) {
      final int? start = chapter.destination?.page;
      if (start != null && start <= page && start >= (found?.destination?.page ?? 0)) {
        found = chapter;
      }
    }
    return found;
  }
}

/// Bookmarked pages and the table of contents. Pops with the place to go to.
class ContentsSheet extends StatelessWidget {
  const new({super.key, required this.chapters, required this.bookmarks, required this.current});

  final List<Chapter> chapters;

  /// Zero-based pages.
  final List<int> bookmarks;
  final Chapter? current;

  static Future<PdfDestination?> show(
    BuildContext context, {
    required List<Chapter> chapters,
    required List<int> bookmarks,
    Chapter? current,
  }) => showModalBottomSheet<PdfDestination>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext context) => ContentsSheet(chapters: chapters, bookmarks: bookmarks, current: current),
  );

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.6,
    builder: (BuildContext context, ScrollController scroll) => ListView.builder(
      controller: scroll,
      itemCount: bookmarks.length + chapters.length,
      itemBuilder: (BuildContext context, int index) {
        if (index < bookmarks.length) {
          return _bookmark(context, bookmarks[index]);
        }
        final Chapter chapter = chapters[index - bookmarks.length];
        final PdfDestination? destination = chapter.destination;
        return ListTile(
          contentPadding: EdgeInsets.only(left: 24 + chapter.depth * 16, right: 24),
          title: Text(chapter.title),
          trailing: destination == null ? null : Text('${destination.page + 1}'),
          selected: identical(chapter, current),
          enabled: destination != null,
          onTap: () => Navigator.pop(context, destination),
        );
      },
    ),
  );

  Widget _bookmark(BuildContext context, int page) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    leading: const Icon(Icons.bookmark),
    title: Text('Page ${page + 1}'),
    onTap: () => Navigator.pop(context, PdfDestination(page: page)),
  );
}

/// Colors and page arrangement. Changes apply at once.
class DisplaySheet extends StatelessWidget {
  const new({super.key, required this.store});

  final ReadingStore store;

  static Future<void> show(BuildContext context, ReadingStore store) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // The sheet paints itself: a new theme must recolor it while it is open.
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => DisplaySheet(store: store),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (BuildContext context, Widget? child) => Theme(
      data: store.theme.themeData,
      child: Material(
        color: store.theme.themeData.colorScheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SegmentedButton<ReaderTheme>(
                  showSelectedIcon: false,
                  segments: <ButtonSegment<ReaderTheme>>[
                    for (final ReaderTheme theme in ReaderTheme.values)
                      ButtonSegment<ReaderTheme>(value: theme, label: Text(theme.label)),
                  ],
                  selected: <ReaderTheme>{store.theme},
                  onSelectionChanged: (Set<ReaderTheme> selected) => store.theme = selected.single,
                ),
                const SizedBox(height: 16),
                SegmentedButton<PdfLayoutMode>(
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<PdfLayoutMode>>[
                    ButtonSegment<PdfLayoutMode>(
                      value: PdfLayoutMode.spread,
                      icon: Icon(Icons.auto_stories_outlined),
                      label: Text('Pages'),
                    ),
                    ButtonSegment<PdfLayoutMode>(
                      value: PdfLayoutMode.continuous,
                      icon: Icon(Icons.swap_vert),
                      label: Text('Scroll'),
                    ),
                  ],
                  selected: <PdfLayoutMode>{store.layout},
                  onSelectionChanged: (Set<PdfLayoutMode> selected) => store.layout = selected.single,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hide margins'),
                  subtitle: const Text('Larger text'),
                  value: store.cropMargins,
                  onChanged: (bool value) => store.cropMargins = value,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
