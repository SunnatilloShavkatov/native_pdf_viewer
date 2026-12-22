import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

/// Counts every call, to check that a protected document leaves nothing on disk.
class _CountingCache implements PdfCache {
  int calls = 0;

  @override
  Future<String?> readTextLayer(String documentKey, int page) async {
    calls++;
    return null;
  }

  @override
  Future<void> writeTextLayer(String documentKey, int page, String json) async => calls++;

  @override
  Future<List<PdfHighlight>> readHighlights(String documentKey) async {
    calls++;
    return const <PdfHighlight>[];
  }

  @override
  Future<void> writeHighlights(String documentKey, List<PdfHighlight> highlights) async => calls++;
}

/// Fails the first outline and link reads.
class _FlakyNative extends FakePdfNative {
  new()
    : super(outlineJson: '[{"title":"A","page":1,"y":0.5,"children":[{"title":"B","page":-1,"y":0,"children":[]}]}]');

  int outlineCalls = 0;
  int linkCalls = 0;

  @override
  Future<String> outline(int docId) async => ++outlineCalls == 1 ? throw const PdfException('no') : outlineJson;

  @override
  Future<String> links(int docId, int page) async => ++linkCalls == 1 ? throw const PdfException('no') : linksJson;
}

void main() {
  final Uint8List bytes = Uint8List(4);

  group('password', () {
    setUp(() => PdfNative.instance = const FakePdfNative(password: 'test-pass'));

    test('a missing and a wrong password are told apart', () async {
      await expectLater(
        PdfDocument.openBytes(bytes),
        throwsA(isA<PdfPasswordException>().having((PdfPasswordException e) => e.isWrongPassword, 'wrong', isFalse)),
      );
      await expectLater(
        PdfDocument.openBytes(bytes, password: 'other'),
        throwsA(
          isA<PdfPasswordException>()
              .having((PdfPasswordException e) => e.isWrongPassword, 'wrong', isTrue)
              .having((PdfPasswordException e) => '$e', 'message', isNot(contains('other'))),
        ),
      );
    });

    test('text and highlights of a protected document never reach the cache', () async {
      final _CountingCache cache = _CountingCache();
      final PdfDocument document = await PdfDocument.openBytes(bytes, password: 'test-pass', cache: cache);

      await document.textLayer(0);
      await document.addHighlight(
        const PdfHighlight(id: 'a', page: 0, rects: <Rect>[Rect.fromLTRB(0, 0, 1, 1)], text: 'x'),
      );

      expect(document.highlights, hasLength(1));
      expect(cache.calls, 0);
    });
  });

  test('outline is parsed, kept, and read again after a failure', () async {
    final _FlakyNative native = _FlakyNative();
    PdfNative.instance = native;
    final PdfDocument document = await PdfDocument.openBytes(bytes);

    await expectLater(document.outline(), throwsA(isA<PdfException>()));
    final List<PdfOutlineItem> outline = await document.outline();
    await document.outline();

    expect(native.outlineCalls, 2);
    expect(outline.single.title, 'A');
    expect(outline.single.destination?.page, 1);
    expect(outline.single.destination?.top, 0.5);
    expect(outline.single.children.single.destination, isNull);
  });

  test('links are kept per page and read again after a failure', () async {
    final _FlakyNative native = _FlakyNative();
    PdfNative.instance = native;
    final PdfDocument document = await PdfDocument.openBytes(bytes);

    await expectLater(document.links(0), throwsA(isA<PdfException>()));
    await document.links(0);
    await document.links(0);
    expect(native.linkCalls, 2);
  });

  test('a closed document refuses new work', () async {
    PdfNative.instance = const FakePdfNative();
    final PdfDocument document = await PdfDocument.openBytes(bytes)
      ..dispose();
    expect(document.outline, throwsStateError);
    expect(() => document.links(0), throwsStateError);
  });

  group('openUrl', () {
    late HttpServer server;

    setUp(() async {
      PdfNative.instance = const FakePdfNative();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((HttpRequest request) async {
          final HttpResponse response = request.response;
          if (request.uri.path == '/missing') {
            response.statusCode = HttpStatus.notFound;
          } else if (request.uri.path == '/slow') {
            return;
          } else {
            response.add(Uint8List(100));
          }
          await response.close();
        });
    });

    tearDown(() => server.close(force: true));

    Uri url(String path) => Uri.parse('http://${server.address.host}:${server.port}$path?token=hidden');

    Matcher failsWith(String text) => throwsA(
      isA<PdfException>()
          .having((PdfException e) => e.message, 'message', contains(text))
          .having((PdfException e) => e.message, 'message', isNot(contains('hidden'))),
    );

    test('downloads the file', () async {
      final PdfDocument document = await PdfDocument.openUrl(url('/a.pdf'));
      expect(document.pageCount, 2);
    });

    test(
      'errors name the address without its query',
      () => expectLater(PdfDocument.openUrl(url('/missing')), failsWith('HTTP 404')),
    );

    test(
      'a file over the limit is refused',
      () => expectLater(PdfDocument.openUrl(url('/a.pdf'), maxBytes: 99), failsWith('larger')),
    );

    test(
      'a silent server times out',
      () => expectLater(
        PdfDocument.openUrl(url('/slow'), timeout: const Duration(milliseconds: 100)),
        failsWith('timed out'),
      ),
    );
  });
}
