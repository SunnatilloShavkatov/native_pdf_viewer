import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

const String _textLayerBox = 'pdf_viewer_text_layers_v2';
const String _highlightBox = 'pdf_viewer_highlights';
const String _bookmarkBox = 'pdf_viewer_bookmarks';

const PdfHighlight _highlight = PdfHighlight(
  id: 'a',
  page: 0,
  rects: <Rect>[Rect.fromLTRB(0.1, 0.1, 0.2, 0.2)],
  text: 'text',
);

// HivePdfCache opens once per isolate, so everything about one opened cache is in a single test.
void main() {
  test('boxes are lazy, read an older cache and never return outdated data', () async {
    final Directory dir = await Directory.systemTemp.createTemp('hive_pdf_cache_lazy_test');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    // Earlier versions used regular boxes.
    final Box<String> old = await Hive.openBox<String>(_textLayerBox, path: dir.path);
    await old.put('doc#0', '["old"]');
    await old.close();
    final Box<String> oldBookmarks = await Hive.openBox<String>(_bookmarkBox, path: dir.path);
    await oldBookmarks.put('old', '[7]');
    await oldBookmarks.close();

    final HivePdfCache cache = await HivePdfCache.open(path: dir.path);
    for (final String name in <String>[_textLayerBox, _highlightBox, _bookmarkBox]) {
      expect(Hive.lazyBox<String>(name).isOpen, isTrue);
    }
    expect(await cache.readBookmarks('old'), <int>[7]);
    expect(await cache.readTextLayer('doc', 0), '["old"]');
    expect(await cache.readTextLayer('doc', 1), isNull);

    await cache.writeTextLayer('doc', 0, '["new"]');
    expect(await cache.readTextLayer('doc', 0), '["new"]');

    // Closing and opening a document again does not wait for the last write.
    final Future<void> write = cache.writeBookmarks('doc', <int>[3]);
    expect(await cache.readBookmarks('doc'), <int>[3]);
    await write;

    // A delete right after a write wins, for bookmarks and for highlights.
    final List<PdfHighlight> highlights = <PdfHighlight>[_highlight];
    final List<Future<void>> writes = <Future<void>>[
      cache.writeBookmarks('quick', <int>[1]),
      cache.writeBookmarks('quick', <int>[]),
      cache.writeHighlights('quick', highlights),
      cache.writeHighlights('quick', <PdfHighlight>[]),
      cache.writeHighlights('kept', highlights),
    ];
    highlights.clear();
    expect(await cache.readBookmarks('quick'), isEmpty);
    expect(await cache.readHighlights('quick'), isEmpty);
    expect(await cache.readHighlights('kept'), hasLength(1));
    await Future.wait(writes);

    // Nothing written before a clear survives it.
    final Future<void> last = cache.writeTextLayer('doc', 0, '["late"]');
    await cache.clear();
    await last;
    expect(await cache.readTextLayer('doc', 0), isNull);
    expect(await cache.readBookmarks('doc'), isEmpty);
  });
}
