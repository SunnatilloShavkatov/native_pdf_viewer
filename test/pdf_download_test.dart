import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

Matcher _failsWith(String text) => throwsA(
  isA<PdfException>()
      .having((PdfException e) => e.message, 'message', contains(text))
      .having((PdfException e) => e.message, 'message', isNot(contains('secret'))),
);

void main() {
  late HttpServer server;
  late Uri url;

  setUp(() async {
    PdfNative.instance = const FakePdfNative(pages: 3);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/a.pdf?token=secret');
  });
  tearDown(() => server.close(force: true));

  void answer(FutureOr<void> Function(HttpRequest request) handler) => server.listen(handler);

  test('opens a downloaded file and sends the headers', () async {
    String? header;
    answer((HttpRequest request) async {
      header = request.headers.value('x-test');
      request.response.add(<int>[1, 2, 3]);
      await request.response.close();
    });
    final PdfDocument document = await PdfDocument.openUrl(url, headers: <String, String>{'x-test': 'yes'});
    expect(document.pageCount, 3);
    expect(header, 'yes');
  });

  test('an HTTP error, a large file and a slow server fail without the query', () async {
    answer((HttpRequest request) async {
      switch (request.uri.path) {
        case '/missing.pdf':
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        case '/large.pdf':
          request.response.add(List<int>.filled(100, 1));
          await request.response.close();
      }
    });
    await expectLater(PdfDocument.openUrl(url.replace(path: '/missing.pdf')), _failsWith('HTTP 404'));
    await expectLater(PdfDocument.openUrl(url.replace(path: '/large.pdf'), maxBytes: 99), _failsWith('larger than 99'));
    await expectLater(
      PdfDocument.openUrl(url.replace(path: '/slow.pdf'), timeout: const Duration(milliseconds: 200)),
      _failsWith('timed out'),
    );
  });

  test('a failed connection and a broken answer become PdfException without the query', () async {
    answer((HttpRequest request) async {
      final Socket socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    await expectLater(PdfDocument.openUrl(url), _failsWith('connection failed'));
    await server.close(force: true);
    await expectLater(PdfDocument.openUrl(url), _failsWith('connection failed'));
  });

  test('a header that is not valid fails without its value', () async {
    await expectLater(
      PdfDocument.openUrl(url, headers: <String, String>{'authorization': 'Bearer secret\n'}),
      _failsWith('a header is not valid'),
    );
  });

  test('only http and https addresses are downloaded', () async {
    for (final String address in <String>['file:///etc/hosts?secret', 'ftp://example.com/a.pdf?secret', 'a.pdf']) {
      await expectLater(PdfDocument.openUrl(Uri.parse(address)), _failsWith('http or https'));
    }
  });
}
