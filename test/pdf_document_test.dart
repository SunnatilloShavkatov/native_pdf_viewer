import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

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
