import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer_example/library_page.dart';
import 'package:native_pdf_viewer_example/reading_store.dart';
import 'package:path_provider/path_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final Directory dir = await getApplicationDocumentsDirectory();
  runApp(BookReaderApp(store: ReadingStore.load(File('${dir.path}/reading.json'))));
}

/// A small book reader built on `native_pdf_viewer`.
class BookReaderApp extends StatefulWidget {
  const new({super.key, required this.store});

  final ReadingStore store;

  @override
  State<BookReaderApp> createState() => _BookReaderAppState();
}

class _BookReaderAppState extends State<BookReaderApp> {
  /// The system may end the app in the background without a warning, so progress is saved when it goes there.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: widget.store.flush);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Book Reader',
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    darkTheme: ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark),
    home: LibraryPage(store: widget.store),
  );
}
