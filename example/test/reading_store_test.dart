import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer_example/reader_theme.dart';
import 'package:native_pdf_viewer_example/reading_store.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('reading_store');
    file = File('${dir.path}/reading.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('keeps the progress and settings between launches', () {
    ReadingStore.load(file)
      ..saveProgress('a', const BookProgress(page: 4, pageCount: 10))
      ..theme = ReaderTheme.night
      ..layout = PdfLayoutMode.continuous
      ..cropMargins = true
      ..flush();

    final ReadingStore store = ReadingStore.load(file);
    expect(store.progressOf('a')?.page, 4);
    expect(store.progressOf('a')?.fraction, 0.5);
    expect(store.progressOf('b'), isNull);
    expect(store.theme, ReaderTheme.night);
    expect(store.layout, PdfLayoutMode.continuous);
    expect(store.cropMargins, isTrue);
  });

  test('a new reader, and one who read single pages, gets a book', () {
    expect(ReadingStore.load(file).layout, PdfLayoutMode.spread);
    file.writeAsStringSync('{"layout":"single"}');
    expect(ReadingStore.load(file).layout, PdfLayoutMode.spread);
  });

  test('writes nothing without changes', () {
    ReadingStore.load(file).flush();
    expect(file.existsSync(), isFalse);
  });

  for (final String damaged in <String>[
    '',
    '{"books":',
    '[]',
    '{"theme":5,"books":[1]}',
    '{"books":{"a":{"page":-1}}}',
  ]) {
    test('opens empty from a damaged file: $damaged', () {
      file.writeAsStringSync(damaged);
      final ReadingStore store = ReadingStore.load(file);
      expect(store.progressOf('a'), isNull);
      expect(store.theme, ReaderTheme.light);
    });
  }
}
