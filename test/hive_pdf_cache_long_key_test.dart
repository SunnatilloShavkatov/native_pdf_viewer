import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

const List<String> _boxes = <String>['pdf_viewer_text_layers_v2', 'pdf_viewer_highlights', 'pdf_viewer_bookmarks'];

PdfHighlight _highlight(String id) =>
    PdfHighlight(id: id, page: 0, rects: const <Rect>[Rect.fromLTRB(0.1, 0.1, 0.2, 0.2)], text: 'текст');

/// Runs [body] like one launch of the app: HivePdfCache opens once per isolate, and every launch reads from disk.
Future<T> _launch<T>(String path, Future<T> Function(HivePdfCache cache) body) => Isolate.run(() async {
  final HivePdfCache cache = await HivePdfCache.open(path: path);
  final T result = await body(cache);
  await Hive.close();
  return result;
});

Future<void> _save(String path, List<String> keys) => _launch(path, (HivePdfCache cache) async {
  for (final (int i, String key) in keys.indexed) {
    await cache.writeTextLayer(key, 0, '["$i"]');
    await cache.writeTextLayer(key, 1234, '["$i, page 1234"]');
    await cache.writeHighlights(key, <PdfHighlight>[_highlight('$i')]);
    await cache.writeBookmarks(key, <int>[i]);
  }
});

Future<List<String>> _load(String path, List<String> keys) => _launch(
  path,
  (HivePdfCache cache) async => <String>[
    for (final String key in keys)
      <Object?>[
        await cache.readTextLayer(key, 0),
        await cache.readTextLayer(key, 1234),
        (await cache.readHighlights(key)).map((PdfHighlight h) => h.id).join(','),
        await cache.readBookmarks(key),
      ].join(' '),
  ],
);

String _saved(int i) => '["$i"] ["$i, page 1234"] $i [$i]';

/// Writes [entries] straight to the box, the way versions up to 0.4.0 did.
Future<void> _writeOldBox(String path, String name, Map<String, String> entries) async {
  final LazyBox<String> box = await Hive.openLazyBox<String>(name, path: path);
  for (final MapEntry<String, String>(:String key, :String value) in entries.entries) {
    await box.put(key, value);
  }
  await box.close();
}

void main() {
  late String path;

  setUp(() async {
    final Directory dir = await Directory.systemTemp.createTemp('hive_pdf_cache_long_key_test');
    path = dir.path;
    addTearDown(() => dir.delete(recursive: true));
  });

  test('keys of any length keep their own data after a restart', () async {
    final String url = 'https://example.com/book.pdf?signature=${'a' * 400}';
    final List<String> keys = <String>[
      'short',
      // Around the limit of 255 bytes, where only the page number makes the key too long.
      for (int length = 248; length <= 258; length++) 'k' * length,
      '${url}1',
      '${url}2',
      '/книги/${'ж' * 124}.pdf',
      '/книги/${'ж' * 200}.pdf',
      '${'📕' * 100}.pdf',
      // A title cut inside an emoji, and one that starts with a byte order mark.
      'title 📕'.substring(0, 7),
      '\uFEFFtitle',
    ];

    await _save(path, keys);

    expect(await _load(path, keys), <String>[for (int i = 0; i < keys.length; i++) _saved(i)]);
  });

  test('a long key can be deleted', () async {
    final String key = 'ж' * 300;
    await _save(path, <String>[key]);

    await _launch(path, (HivePdfCache cache) async {
      await cache.writeHighlights(key, const <PdfHighlight>[]);
      await cache.writeBookmarks(key, const <int>[]);
    });

    expect(await _load(path, <String>[key]), <String>['["0"] ["0, page 1234"]  []']);
  });

  test('a key of 255 bytes is stored as it is, so data of earlier versions is found', () async {
    final String key = 'ж' * 127 + 'k';
    expect(utf8.encode(key), hasLength(255));
    await _writeOldBox(path, 'pdf_viewer_bookmarks', <String, String>{key: '[7]'});

    expect(await _launch(path, (HivePdfCache cache) => cache.readBookmarks(key)), <int>[7]);
  });

  test('a cache that a cut key made unreadable opens again with the data of the other documents', () async {
    // 401 bytes, or 403 with the page. Hive keeps the lowest byte of the length, 145 or 147, which is inside a letter.
    final String cut = '${'ж' * 200}k';
    final String highlights = jsonEncode(<Object?>[_highlight('kept').toJson()]);
    for (final String name in _boxes) {
      final String value = name == 'pdf_viewer_highlights' ? highlights : '[7]';
      final String suffix = name == 'pdf_viewer_text_layers_v2' ? '#0' : '';
      await _writeOldBox(path, name, <String, String>{
        'before$suffix': value,
        '$cut$suffix': value,
        'книга$suffix': value,
      });
      // A crash can leave zeros at the end of the file.
      await File('$path/$name.hive').writeAsBytes(List<int>.filled(64, 0), mode: FileMode.append);
    }
    await expectLater(
      Hive.openLazyBox<String>('pdf_viewer_highlights', path: path),
      throwsFormatException,
      reason: 'the test has to start from a box that Hive cannot open',
    );

    final List<Object?> read = await _launch(
      path,
      (HivePdfCache cache) async => <Object?>[
        for (final String key in <String>['before', 'книга']) ...<Object?>[
          await cache.readTextLayer(key, 0),
          (await cache.readHighlights(key)).single.id,
          await cache.readBookmarks(key),
        ],
        await cache.readBookmarks(cut),
      ],
    );

    expect(read, <Object?>[
      '[7]', 'kept', <int>[7], //
      '[7]', 'kept', <int>[7],
      <int>[],
    ]);
    expect(Directory(path).listSync().where((FileSystemEntity f) => f.path.endsWith('.repair')), isEmpty);

    // The repaired cache works like a new one, also for the long key.
    await _save(path, <String>[cut]);
    expect(await _load(path, <String>[cut]), <String>[_saved(0)]);
  });

  test('a damaged entry after a cut key does not stop the cache from opening', () async {
    await _writeOldBox(path, 'pdf_viewer_bookmarks', <String, String>{'${'ж' * 200}k': '[7]', 'damaged': '[8]'});
    final File file = File('$path/pdf_viewer_bookmarks.hive');
    final List<int> bytes = await file.readAsBytes();
    bytes[bytes.length - 1] ^= 0xFF;
    await file.writeAsBytes(bytes);

    await _save(path, <String>['new']);

    expect(await _load(path, <String>['new']), <String>[_saved(0)]);
  });
}
