import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

/// Checks the native side on a real device or emulator: `flutter test integration_test`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<PdfDocument> open(String asset, {String? password}) async {
    final PdfDocument document = await PdfDocument.openAsset('assets/$asset', password: password);
    addTearDown(document.dispose);
    return document;
  }

  testWidgets('page sizes follow rotation and the crop box', (WidgetTester tester) async {
    final PdfDocument document = await open('guide.pdf');
    expect(document.pageCount, 8);
    expect(document.pageSize(0), const Size(612, 792));
    expect(document.pageSize(3), const Size(792, 612), reason: '/Rotate 90');
    expect(document.pageSize(4), const Size(792, 612));
    expect(document.pageSize(5), const Size(512, 660), reason: 'crop box');
  });

  // The title of every page is the only dark thing near the top, so its boxes must cover the dark pixels.
  for (final (int page, String title) in <(int, String)>[
    (0, 'Contents'),
    (3, 'Rotated page'),
    (4, 'Landscape page'),
    (5, 'Cropped page'),
  ]) {
    testWidgets('text boxes match the rendered "$title"', (WidgetTester tester) async {
      final PdfDocument document = await open('guide.pdf');
      final PdfTextMatch match = (await document.searchPage(page, title)).first;
      final PdfTextLayer layer = await document.textLayer(page);
      final Rect box = layer.rectsBetween(match.start, match.end).single;
      final Rect ink = await _inkBounds(await document.renderPage(page, width: 1000), box);
      debugPrint('$title: box $box ink $ink');
      expect(box.left, closeTo(ink.left, 0.01));
      expect(box.right, closeTo(ink.right, 0.01));
      expect(box.overlaps(ink), isTrue);
      expect(box.center.dy, closeTo(ink.center.dy, 0.012));
    });
  }

  testWidgets('search finds Uzbek text with a plain apostrophe', (WidgetTester tester) async {
    final PdfDocument document = await open('guide.pdf');
    expect(await document.searchPage(2, "o'zbekiston respublikasi"), hasLength(1));
    expect(await document.searchPage(2, "tog', bog'"), hasLength(1));
  });

  testWidgets('outline has titles, levels and targets', (WidgetTester tester) async {
    final PdfDocument document = await open('guide.pdf');
    final List<PdfOutlineItem> outline = await document.outline();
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

  testWidgets('links have areas and targets, and an unsafe one is dropped', (WidgetTester tester) async {
    final PdfDocument document = await open('guide.pdf');
    final List<PdfLink> links = await document.links(0);
    expect(links, hasLength(8));
    expect(links.map((PdfLink link) => link.destination?.page).nonNulls, <int>[1, 2, 3, 4, 5, 6, 7]);
    expect(links.first.rect.left, closeTo(72 / 612, 0.005));
    expect(links.first.rect.top, closeTo((792 - 692) / 792, 0.005));
    expect(links.last.uri, Uri.parse('https://example.com/'));
    expect(await document.links(1), isEmpty);
  });

  testWidgets('a protected file needs the right password', (WidgetTester tester) async {
    await expectLater(
      PdfDocument.openAsset('assets/protected.pdf'),
      throwsA(isA<PdfPasswordException>().having((PdfPasswordException e) => e.isWrongPassword, 'wrong', isFalse)),
    );
    await expectLater(
      PdfDocument.openAsset('assets/protected.pdf', password: 'nope'),
      throwsA(isA<PdfPasswordException>().having((PdfPasswordException e) => e.isWrongPassword, 'wrong', isTrue)),
    );
    final PdfDocument document = await open('protected.pdf', password: 'demo');
    expect(document.pageCount, 8);
    expect(await document.searchPage(1, 'search'), isNotEmpty);
    expect(await document.outline(), hasLength(4));
  });

  testWidgets('a rendered page is exactly as wide as asked', (WidgetTester tester) async {
    final PdfDocument document = await open('guide.pdf');
    for (final int page in <int>[0, 3, 5]) {
      final Size size = document.pageSize(page);
      for (int width = 100; width <= 1500; width += 77) {
        final ui.Codec codec = await ui.instantiateImageCodec(await document.renderPage(page, width: width));
        final ui.Image image = (await codec.getNextFrame()).image;
        expect(image.width, width, reason: 'page $page');
        expect(image.height, closeTo(width * size.height / size.width, 1.01), reason: 'page $page, width $width');
        image.dispose();
      }
    }
  });

  testWidgets('a file that is not a PDF fails with PdfException', (WidgetTester tester) async {
    await expectLater(
      PdfDocument.openBytes(Uint8List.fromList(<int>[1, 2, 3])),
      throwsA(isA<PdfException>().having((PdfException e) => e is PdfPasswordException, 'password', isFalse)),
    );
  });
}

/// Bounds of the dark pixels in and right around [box], normalized to the page.
Future<Rect> _inkBounds(Uint8List jpeg, Rect box) async {
  final ui.Codec codec = await ui.instantiateImageCodec(jpeg);
  final ui.Image image = (await codec.getNextFrame()).image;
  final ByteData pixels = (await image.toByteData())!;
  final Rect area = box.inflate(0.03);
  Rect? ink;
  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final Offset point = Offset(x / image.width, y / image.height);
      if (area.contains(point) && pixels.getUint8((y * image.width + x) * 4) < 100) {
        final Rect dot = point & Size(1 / image.width, 1 / image.height);
        ink = ink?.expandToInclude(dot) ?? dot;
      }
    }
  }
  image.dispose();
  return ink ?? Rect.zero;
}
