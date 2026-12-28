import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/native/pdf_native_pdfium.dart';

/// Runs the Windows and Linux implementation against a real PDFium, on any desktop:
/// `PDFIUM_LIBRARY=/absolute/path/libpdfium.dylib flutter test test/pdf_native_pdfium_test.dart`.
void main() {
  final String? library = Platform.environment['PDFIUM_LIBRARY'];

  group('PDFium', skip: library == null ? 'PDFIUM_LIBRARY is not set' : null, () {
    late PdfNative native;

    setUpAll(() => PdfNative.instance = native = PdfiumPdfNative(library!));

    Future<PdfDocument> open(String name, {String? password}) async {
      final PdfDocument document = await PdfDocument.openFile('example/assets/$name', password: password);
      addTearDown(document.dispose);
      return document;
    }

    Future<PdfDocument> openText(String pdf) async {
      final PdfDocument document = await PdfDocument.openBytes(latin1.encode(pdf));
      addTearDown(document.dispose);
      return document;
    }

    test('page sizes follow rotation and the crop box', () async {
      final PdfDocument document = await open('guide.pdf');
      expect(document.pageCount, 8);
      expect(document.pageSize(0), const ui.Size(612, 792));
      expect(document.pageSize(3), const ui.Size(792, 612), reason: '/Rotate 90');
      expect(document.pageSize(5), const ui.Size(512, 660), reason: 'crop box');
    });

    for (final (int page, String title) in <(int, String)>[
      (0, 'Contents'),
      (3, 'Rotated page'),
      (4, 'Landscape page'),
      (5, 'Cropped page'),
    ]) {
      test('text boxes match the rendered "$title"', () async {
        final PdfDocument document = await open('guide.pdf');
        final PdfTextMatch match = (await document.searchPage(page, title)).first;
        final ui.Rect box = (await document.textLayer(page)).rectsBetween(match.start, match.end).single;
        final ui.Rect ink = await _inkBounds(await document.renderPage(page, width: 1000), box);
        expect(box.left, closeTo(ink.left, 0.01));
        expect(box.right, closeTo(ink.right, 0.01));
        expect(box.center.dy, closeTo(ink.center.dy, 0.012));
      });
    }

    test('search finds Uzbek text with a plain apostrophe', () async {
      final PdfDocument document = await open('guide.pdf');
      expect(await document.searchPage(2, "o'zbekiston respublikasi"), hasLength(1));
      expect(await document.searchPage(2, "tog', bog'"), hasLength(1));
    });

    test('copied text keeps one line break per line', () async {
      final PdfDocument document = await open('guide.pdf');
      final PdfTextLayer layer = await document.textLayer(0);
      final String text = layer.textBetween(0, layer.chars.length - 1);
      expect(text, startsWith('Contents\n2. Sea'));
      expect(text, isNot(contains('\r')));
    });

    test('outline has titles, levels and targets', () async {
      final List<PdfOutlineItem> outline = await (await open('guide.pdf')).outline();
      expect(outline.map((PdfOutlineItem item) => item.title), <String>[
        'Contents',
        'Text',
        'Layouts',
        'Middle of the last page',
      ]);
      expect(outline[1].children.map((PdfOutlineItem item) => item.destination?.page), <int>[1, 2]);
      expect(outline[2].destination, isNull);
      expect(outline[2].children.first.destination?.page, 3);
      expect(outline[2].children.first.destination?.top, closeTo(0, 0.01));
      expect(outline[3].destination?.page, 7);
      expect(outline[3].destination?.top, closeTo(0.5, 0.01));
    });

    test('links have areas and targets, and an unsafe one is dropped', () async {
      final PdfDocument document = await open('guide.pdf');
      final List<PdfLink> links = await document.links(0);
      expect(links, hasLength(8));
      expect(links.map((PdfLink link) => link.destination?.page).nonNulls, <int>[1, 2, 3, 4, 5, 6, 7]);
      expect(links.first.rect.left, closeTo(72 / 612, 0.005));
      expect(links.first.rect.top, closeTo((792 - 692) / 792, 0.005));
      expect(links.last.uri, Uri.parse('https://example.com/'));
      expect(await document.links(1), isEmpty);
    });

    test('a jump into another file is not a link in this one', () async {
      final PdfDocument document = await openText(_remoteLinkPdf);
      final List<PdfLink> links = await document.links(0);
      expect(links.map((PdfLink link) => link.destination?.page), <int>[0], reason: 'only the /GoTo');
    });

    test('a filled form field is drawn', () async {
      final PdfDocument document = await openText(_formPdf);
      final ui.Rect ink = await _inkBounds(
        await document.renderPage(0, width: 200),
        const ui.Rect.fromLTRB(0, 0, 1, 1),
      );
      expect(ink.left, closeTo(0.25, 0.02));
      expect(ink.right, closeTo(0.75, 0.02));
    });

    test('a protected file needs the right password', () async {
      Matcher fails({required bool isWrong}) =>
          throwsA(isA<PdfPasswordException>().having((e) => e.isWrongPassword, 'wrong', isWrong));
      await expectLater(open('protected.pdf'), fails(isWrong: false));
      await expectLater(open('protected.pdf', password: 'nope'), fails(isWrong: true));
      final Uint8List bytes = await File('example/assets/protected.pdf').readAsBytes();
      await expectLater(PdfDocument.openBytes(bytes, password: 'nope'), fails(isWrong: true));
      final PdfDocument document = await PdfDocument.openBytes(bytes, password: 'demo');
      addTearDown(document.dispose);
      expect(document.pageCount, 8);
      expect(await document.searchPage(1, 'search'), isNotEmpty);
    });

    test('a rendered page is exactly as wide as asked', () async {
      final PdfDocument document = await open('guide.pdf');
      for (final int page in <int>[0, 3, 5]) {
        final ui.Size size = document.pageSize(page);
        for (int width = 100; width <= 1500; width += 200) {
          final ui.Image image = await _decode(await document.renderPage(page, width: width));
          expect(image.width, width);
          expect(image.height, closeTo(width * size.height / size.width, 1.01));
          image.dispose();
        }
      }
    });

    test('a page that would need too much memory fails, and the next one works', () async {
      final PdfDocument tall = await openText(_pdf(mediaBox: '0 0 1 14400'));
      await expectLater(tall.renderPage(0, width: 5000), throwsA(isA<PdfException>()));
      expect(await tall.renderPage(0, width: 10), isNotEmpty);
    });

    test('what is not a PDF, or does not exist, fails with PdfException', () async {
      final Matcher fails = throwsA(isA<PdfException>().having((e) => e is PdfPasswordException, 'password', isFalse));
      await expectLater(PdfDocument.openBytes(Uint8List.fromList(<int>[1, 2, 3])), fails);
      await expectLater(PdfDocument.openBytes(Uint8List(0)), fails);
      await expectLater(PdfDocument.openFile('missing.pdf'), fails);
    });

    test('a path outside ASCII opens', () async {
      final Directory directory = await Directory.systemTemp.createTemp('pdfium_test');
      addTearDown(() => directory.delete(recursive: true));
      final File file = await File('example/assets/guide.pdf').copy('${directory.path}/Oʻzbek китоб.pdf');
      final PdfDocument document = await PdfDocument.openFile(file.path);
      expect(document.pageCount, 8);
      document.dispose();
    });

    test('a closed document fails, work queued before the close still finishes', () async {
      final int id = await native.openFile('example/assets/guide.pdf');
      final Future<Uint8List> queued = native.renderPage(id, 0, 100);
      native
        ..close(id)
        ..close(id);
      expect(await queued, isNotEmpty);
      expect(native.pageCount(id), 0);
      expect(native.pageWidth(id, 0), 0);
      await expectLater(native.renderPage(id, 0, 100), throwsA(isA<PdfException>()));
      await expectLater(native.outline(id), throwsA(isA<PdfException>()));
    });

    test('a page that does not exist fails', () async {
      final int id = await native.openFile('example/assets/guide.pdf');
      addTearDown(() => native.close(id));
      await expectLater(native.textLayer(id, 8), throwsA(isA<PdfException>()));
      await expectLater(native.links(id, -1), throwsA(isA<PdfException>()));
    });
  });

  test('a library that cannot be loaded fails with PdfException', () async {
    final PdfNative native = PdfiumPdfNative('${Directory.systemTemp.path}/no-such-library');
    await expectLater(native.openFile('example/assets/guide.pdf'), throwsA(isA<PdfException>()));
  });
}

/// A PDF of one page. PDFium rebuilds the missing cross-reference table.
String _pdf({String mediaBox = '0 0 200 200', String page = '', String objects = '', String catalog = ''}) =>
    '%PDF-1.7\n'
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R $catalog >>\nendobj\n'
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [$mediaBox] $page >>\nendobj\n'
    '$objects'
    'trailer\n<< /Root 1 0 R /Size 10 >>\n%%EOF\n';

final String _remoteLinkPdf = _pdf(
  page:
      '/Annots [ '
      '<< /Type /Annot /Subtype /Link /Rect [10 10 50 50] /A << /S /GoToR /F (other.pdf) /D [0 /Fit] >> >> '
      '<< /Type /Annot /Subtype /Link /Rect [60 60 90 90] /A << /S /GoTo /D [3 0 R /Fit] >> >>]',
);

const String _fieldLook = '0 0 0 rg 0 0 100 20 re f';

final String _formPdf = _pdf(
  page: '/Annots [4 0 R]',
  catalog: '/AcroForm << /Fields [4 0 R] >>',
  objects:
      '4 0 obj\n<< /Type /Annot /Subtype /Widget /FT /Tx /T (name) /V (x) /F 4 /Rect [50 90 150 110] '
      '/AP << /N 5 0 R >> >>\nendobj\n'
      '5 0 obj\n<< /Type /XObject /Subtype /Form /BBox [0 0 100 20] /Length ${_fieldLook.length} >>\n'
      'stream\n$_fieldLook\nendstream\nendobj\n',
);

Future<ui.Image> _decode(Uint8List encoded) async =>
    (await (await ui.instantiateImageCodec(encoded)).getNextFrame()).image;

/// Bounds of the dark pixels in and right around [box], normalized to the page.
Future<ui.Rect> _inkBounds(Uint8List encoded, ui.Rect box) async {
  final ui.Image image = await _decode(encoded);
  final ByteData pixels = (await image.toByteData())!;
  final ui.Rect area = box.inflate(0.03);
  ui.Rect? ink;
  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final ui.Offset point = ui.Offset(x / image.width, y / image.height);
      if (area.contains(point) && pixels.getUint8((y * image.width + x) * 4) < 100) {
        final ui.Rect dot = point & ui.Size(1 / image.width, 1 / image.height);
        ink = ink?.expandToInclude(dot) ?? dot;
      }
    }
  }
  image.dispose();
  return ink ?? ui.Rect.zero;
}
