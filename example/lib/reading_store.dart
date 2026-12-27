import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer_example/reader_theme.dart';

/// How far a book was read. [page] is zero-based.
@immutable
class BookProgress {
  const new({required this.page, required this.pageCount});

  final int page;
  final int pageCount;

  /// Share of the book that was read, 0..1.
  double get fraction => pageCount <= 0 ? 0 : ((page + 1) / pageCount).clamp(0, 1);
}

/// Remembers the last page of every book and the display settings in a small JSON file.
class ReadingStore extends ChangeNotifier {
  new(this._file);

  /// Reads [file]. A missing or damaged file gives an empty store: the reader must open anyway.
  factory load(File file) {
    final ReadingStore store = ReadingStore(file);
    try {
      if (file.existsSync()) {
        store._read(jsonDecode(file.readAsStringSync()));
      }
    } on FormatException catch (e) {
      debugPrint('Reading progress is damaged: ${e.message}');
    } on FileSystemException catch (e) {
      debugPrint('Reading progress cannot be read: ${e.message}');
    }
    return store;
  }

  /// Fast page turning writes once, after it stops.
  static const Duration _saveDelay = Duration(milliseconds: 500);

  final File _file;
  final Map<String, BookProgress> _books = <String, BookProgress>{};
  ReaderTheme _theme = ReaderTheme.light;
  PdfLayoutMode _layout = PdfLayoutMode.spread;
  bool _cropMargins = false;
  Timer? _saveTimer;
  bool _isDirty = false;

  ReaderTheme get theme => _theme;

  set theme(ReaderTheme value) {
    if (value != _theme) {
      _theme = value;
      _changed();
    }
  }

  PdfLayoutMode get layout => _layout;

  set layout(PdfLayoutMode value) {
    if (value != _layout) {
      _layout = value;
      _changed();
    }
  }

  /// Hides the margins of the pages, so the text is larger.
  bool get cropMargins => _cropMargins;

  set cropMargins(bool value) {
    if (value != _cropMargins) {
      _cropMargins = value;
      _changed();
    }
  }

  /// Null when the book was never read.
  BookProgress? progressOf(String bookId) => _books[bookId];

  void saveProgress(String bookId, BookProgress progress) {
    _books[bookId] = progress;
    _changed();
  }

  void _changed() {
    _isDirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, flush);
    notifyListeners();
  }

  /// Writes unsaved changes now.
  void flush() {
    _saveTimer?.cancel();
    if (!_isDirty) {
      return;
    }
    _isDirty = false;
    try {
      // A rename is atomic, so a crash never leaves half a file.
      File('${_file.path}.tmp')
        ..writeAsStringSync(jsonEncode(_toJson()), flush: true)
        ..renameSync(_file.path);
    } on FileSystemException catch (e) {
      debugPrint('Reading progress cannot be saved: ${e.message}');
    }
  }

  Map<String, Object?> _toJson() => <String, Object?>{
    'theme': _theme.name,
    'layout': _layout.name,
    'cropMargins': _cropMargins,
    'books': <String, Object?>{
      for (final MapEntry<String, BookProgress> book in _books.entries)
        book.key: <String, Object?>{'page': book.value.page, 'pageCount': book.value.pageCount},
    },
  };

  /// Takes what is valid and ignores the rest.
  void _read(Object? json) {
    if (json is! Map<String, Object?>) {
      return;
    }
    _theme = ReaderTheme.values.asNameMap()[json['theme']] ?? _theme;
    // The reader offers only a book and a scroll.
    _layout = json['layout'] == PdfLayoutMode.continuous.name ? PdfLayoutMode.continuous : _layout;
    _cropMargins = json['cropMargins'] == true;
    final Object? books = json['books'];
    if (books is! Map<String, Object?>) {
      return;
    }
    for (final MapEntry<String, Object?> book in books.entries) {
      if (book.value case {'page': final int page, 'pageCount': final int pageCount} when page >= 0) {
        _books[book.key] = BookProgress(page: page, pageCount: pageCount);
      }
    }
  }

  @override
  void dispose() {
    flush();
    super.dispose();
  }
}
