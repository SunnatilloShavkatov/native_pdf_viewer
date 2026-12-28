import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer_example/password_dialog.dart';
import 'package:native_pdf_viewer_example/reader_page.dart';
import 'package:native_pdf_viewer_example/reading_store.dart';
import 'package:path_provider/path_provider.dart';

/// The bundled books.
enum Book {
  guide('assets/guide.pdf', 'Guide', 'Contents, links and different page sizes'),
  sample('assets/sample.pdf', 'Sample', 'A short document'),

  /// The password of this demo file is `demo`.
  protected('assets/protected.pdf', 'Protected guide', 'The password is "demo"');

  new(this.asset, this.title, this.description);

  final String asset;
  final String title;
  final String description;
}

/// All books with the reading progress. A tap continues from the last page.
class LibraryPage extends StatefulWidget {
  const new({super.key, required this.store});

  final ReadingStore store;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  Book? _opening;

  Future<void> _open(Book book) async {
    setState(() => _opening = book);
    try {
      final Directory dir = await getApplicationDocumentsDirectory();
      final PdfDocument? document = await _openDocument(book, await HivePdfCache.open(path: dir.path));
      if (document == null) {
        return;
      }
      if (!mounted) {
        document.dispose();
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              ReaderPage(bookId: book.asset, title: book.title, document: document, store: widget.store),
        ),
      );
    } on PdfException {
      // The message is for developers and can contain a path, so it is not shown.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the book.')));
      }
    } finally {
      if (mounted) {
        setState(() => _opening = null);
      }
    }
  }

  /// Asks for a password until the file opens. Returns null when the user gives up.
  Future<PdfDocument?> _openDocument(Book book, PdfCache cache) async {
    String? password;
    while (true) {
      try {
        return await PdfDocument.openAsset(book.asset, password: password, cache: cache);
      } on PdfPasswordException catch (e) {
        if (!mounted) {
          return null;
        }
        password = await showDialog<String>(
          context: context,
          builder: (BuildContext context) => PasswordDialog(isWrong: e.isWrongPassword),
        );
        if (password == null) {
          return null;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Library')),
    body: ListenableBuilder(
      listenable: widget.store,
      builder: (BuildContext context, Widget? child) => ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          for (final Book book in Book.values)
            _BookCard(
              book: book,
              progress: widget.store.progressOf(book.asset),
              isOpening: _opening == book,
              onTap: _opening == null ? () => unawaited(_open(book)) : null,
            ),
        ],
      ),
    ),
  );
}

class _BookCard extends StatelessWidget {
  const new({required this.book, required this.progress, required this.isOpening, required this.onTap});

  final Book book;
  final BookProgress? progress;
  final bool isOpening;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final BookProgress? progress = this.progress;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: const Icon(Icons.menu_book_outlined, size: 40),
        title: Text(book.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(book.description),
            if (progress != null) ...<Widget>[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress.fraction),
              const SizedBox(height: 4),
              Text('Page ${progress.page + 1} of ${progress.pageCount}'),
            ],
          ],
        ),
        trailing: isOpening
            ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
