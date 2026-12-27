import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/util/pdf_crop.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';

import 'support/fake_pdf_native.dart';

/// Letter page with ink on [ink] (0..1).
Future<Uint8List> _picture(Rect ink) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(const Rect.fromLTWH(0, 0, 100, 130), Paint()..color = const Color(0xFFFFFFFF))
    ..drawRect(Rect.fromLTRB(ink.left * 100, ink.top * 130, ink.right * 100, ink.bottom * 130), Paint());
  final ui.Image picture = await recorder.endRecording().toImage(100, 130);
  return (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Answers the low resolution renders, which find the margins, only after [measure] completes.
class _SlowMargins extends FakePdfNative {
  new({required super.image, this.widePage, this.wideImage}) : super(pages: 20);

  final Completer<void> measure = Completer<void>();

  /// A page with content up to its edges.
  final int? widePage;
  final Uint8List? wideImage;

  @override
  Future<Uint8List> renderPage(int docId, int page, int width) async {
    if (width == inkImageWidth) {
      await measure.future;
    }
    return page == widePage ? wideImage! : await super.renderPage(docId, page, width);
  }
}

/// RGBA pixels of a [size]x[size] page with a filled [ink] box.
ByteData _page(int size, {int paper = 255, int inkColor = 0, Rect? ink}) {
  final ByteData data = ByteData(size * size * 4);
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      final bool isInk = ink != null && ink.contains(Offset(x + 0.5, y + 0.5));
      final int value = isInk ? inkColor : paper;
      data.setUint32((y * size + x) * 4, value << 24 | value << 16 | value << 8 | 255);
    }
  }
  return data;
}

const Rect _middle = Rect.fromLTRB(0.2, 0.2, 0.8, 0.8);

Matcher _closeTo(Rect rect) => isA<Rect>()
    .having((Rect r) => r.left, 'left', closeTo(rect.left, 0.011))
    .having((Rect r) => r.top, 'top', closeTo(rect.top, 0.011))
    .having((Rect r) => r.right, 'right', closeTo(rect.right, 0.011))
    .having((Rect r) => r.bottom, 'bottom', closeTo(rect.bottom, 0.011));

void main() {
  test('finds the ink on white, scanned and dark paper', () {
    const Rect ink = Rect.fromLTRB(20, 10, 80, 90);
    for (final (int paper, int color) in <(int, int)>[(255, 0), (225, 60), (10, 240)]) {
      expect(
        inkBounds(_page(100, paper: paper, inkColor: color, ink: ink), 100, 100),
        const Rect.fromLTRB(0.2, 0.1, 0.8, 0.9),
      );
    }
    expect(inkBounds(_page(100), 100, 100), isNull, reason: 'empty page');
    expect(inkBounds(_page(100, inkColor: 235, ink: ink), 100, 100), isNull, reason: 'JPEG noise');
  });

  test('light colors count as ink', () {
    final ByteData pixels = _page(100);
    for (int y = 40; y < 60; y++) {
      for (int x = 0; x < 30; x++) {
        pixels.setUint32((y * 100 + x) * 4, 0xFFFF00FF);
      }
    }
    expect(inkBounds(pixels, 100, 100), const Rect.fromLTRB(0, 0.4, 0.3, 0.6), reason: 'yellow marker');
  });

  test('samples as many left as right pages all over the document', () {
    expect(cropSamplePages(0), isEmpty);
    expect(cropSamplePages(3), <int>[0, 1, 2]);
    for (int count = 9; count <= 1000; count++) {
      final List<int> pages = cropSamplePages(count);
      expect(pages.toSet(), hasLength(8), reason: '$count pages');
      expect(pages.where((int page) => page.isOdd), hasLength(4), reason: '$count pages');
      expect(pages.every((int page) => page >= 0 && page < count), isTrue, reason: '$count pages');
      expect(pages.last, greaterThanOrEqualTo(count - 3), reason: '$count pages');
    }
  });

  test('the common crop ignores a cover and covers mirrored margins', () {
    const Rect left = Rect.fromLTRB(0.1, 0.1, 0.8, 0.9);
    const Rect right = Rect.fromLTRB(0.2, 0.1, 0.9, 0.9);
    expect(
      commonCrop(<Rect>[pdfFullPage, left, right, left, right, left, right, left]),
      _closeTo(const Rect.fromLTRB(0.085, 0.085, 0.915, 0.915)),
    );
    expect(commonCrop(const <Rect>[]), pdfFullPage);
    expect(commonCrop(const <Rect>[Rect.fromLTRB(0.01, 0.01, 0.99, 0.99)]), pdfFullPage, reason: 'nothing to gain');
    final Rect small = commonCrop(const <Rect>[Rect.fromLTRB(0.4, 0, 0.6, 0.1)]);
    expect(small.width, greaterThanOrEqualTo(0.5));
    expect(small.height, greaterThanOrEqualTo(0.5));
    expect(pdfFullPage.expandToInclude(small), pdfFullPage);
  });

  test('a page with content in its margins is not cut', () {
    const Rect crop = Rect.fromLTRB(0.1, 0.1, 0.9, 0.9);
    expect(shownPart(crop, null), crop);
    expect(shownPart(crop, const Rect.fromLTRB(0.2, 0.2, 0.8, 0.8)), crop);
    expect(shownPart(crop, pdfFullPage), pdfFullPage);
    final Rect note = shownPart(crop, const Rect.fromLTRB(0.2, 0.2, 0.95, 0.8));
    expect(note.right, greaterThan(0.95));
    expect(note.left, crop.left);
  });

  test('the shown part fills its slot and stays in the middle when the shape differs', () {
    const Size page = Size(100, 200);
    expect(
      placePage(page: page, slot: const Size(160, 320), shown: const Rect.fromLTRB(0.1, 0.1, 0.9, 0.9)),
      _closeTo(const Rect.fromLTWH(-20, -40, 200, 400)),
    );
    expect(
      placePage(page: page, slot: const Size(200, 200), shown: pdfFullPage),
      _closeTo(const Rect.fromLTWH(50, 0, 100, 200)),
    );
  });

  testWidgets('cropMargins makes the text larger and keeps page, links and search in place', (
    WidgetTester tester,
  ) async {
    final Uint8List image = (await tester.runAsync(() => _picture(_middle)))!;
    PdfNative.instance = FakePdfNative(pages: 20, image: image);
    final PdfDocument document = await PdfDocument.openBytes(Uint8List(1));
    final PdfViewController controller = PdfViewController();
    addTearDown(controller.dispose);

    Future<void> pump({required bool crop}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PdfView(document: document, controller: controller, cropMargins: crop, initialPage: 5),
          ),
        ),
      );
      await tester.runAsync(() async {
        await document.marginCrop();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    Rect pageRect() =>
        tester.getRect(find.byWidgetPredicate((Widget w) => w is PdfPageView && w.page == controller.currentPage));

    await pump(crop: false);
    final double view = tester.getSize(find.byType(PdfView)).width;
    expect(pageRect().width, view);

    await pump(crop: true);
    expect(controller.currentPage, 5);
    // The ink and its breathing space fill the view.
    expect(pageRect().width, closeTo(view / 0.63, view * 0.03));
    expect(pageRect().left, lessThan(0));

    await pump(crop: false);
    expect(pageRect().width, view);
    expect(controller.currentPage, 5);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
  });

  group('margins found while the user reads', () {
    late PdfViewController controller;

    setUp(() => controller = PdfViewController());
    tearDown(() => controller.dispose());

    Future<(_SlowMargins, PdfDocument)> open(WidgetTester tester, {int? widePage}) async {
      // Created outside of the fake clock, because the margins are found in real time.
      final _SlowMargins native = (await tester.runAsync(
        () async => _SlowMargins(
          image: await _picture(_middle),
          widePage: widePage,
          wideImage: await _picture(pdfFullPage.deflate(0.02)),
        ),
      ))!;
      PdfNative.instance = native;
      return (native, await PdfDocument.openBytes(Uint8List(1)));
    }

    Future<void> pump(
      WidgetTester tester,
      PdfDocument document, {
      bool crop = true,
      PdfLayoutMode mode = PdfLayoutMode.continuous,
      Size size = const Size(400, 600),
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: size,
              child: PdfView(
                document: document,
                controller: controller,
                cropMargins: crop,
                layoutMode: mode,
                scrollDirection: mode == PdfLayoutMode.continuous ? Axis.vertical : Axis.horizontal,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// Lets real work such as image decoding finish. The clock of the test stands still.
    Future<void> work(WidgetTester tester) async {
      for (int i = 0; i < 80; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump();
      }
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }

    Rect rectOf(WidgetTester tester, int page) =>
        tester.getRect(find.byWidgetPredicate((Widget w) => w is PdfPageView && w.page == page));

    double yOf(WidgetTester tester, int page, double y) {
      final Rect rect = rectOf(tester, page);
      return rect.top + y * rect.height;
    }

    testWidgets('a place shown before stays where it is, also when cropping is switched', (WidgetTester tester) async {
      final (_SlowMargins native, PdfDocument document) = await open(tester);
      await pump(tester, document);
      controller.goTo(const PdfDestination(page: 7, top: 0.6));
      await tester.pump();
      final double width = rectOf(tester, 7).width;
      expect(yOf(tester, 7, 0.6), closeTo(12, 0.5));

      native.measure.complete();
      await work(tester);
      expect(rectOf(tester, 7).width, greaterThan(width * 1.4), reason: 'cropped');
      expect(yOf(tester, 7, 0.6), closeTo(12, 0.5));
      expect(controller.currentPage, 7);

      await pump(tester, document, crop: false);
      expect(rectOf(tester, 7).width, width);
      expect(yOf(tester, 7, 0.6), closeTo(12, 0.5));
      await finish(tester);
    });

    testWidgets('a running page turn still arrives', (WidgetTester tester) async {
      for (final PdfLayoutMode mode in PdfLayoutMode.values) {
        final (_SlowMargins native, PdfDocument document) = await open(tester);
        await pump(tester, document, mode: mode);
        expect(controller.nextPage(), isTrue);
        await tester.pump(const Duration(milliseconds: 40));
        native.measure.complete();
        await work(tester);
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await work(tester);
        expect(controller.currentPage, 1, reason: mode.name);
        expect(rectOf(tester, 1).width, greaterThan(500), reason: 'cropped after the turn');
        await finish(tester);
      }
    });

    testWidgets('the pages wait for a finger on the screen', (WidgetTester tester) async {
      final (_SlowMargins native, PdfDocument document) = await open(tester);
      await pump(tester, document);
      final double width = rectOf(tester, 0).width;
      final TestGesture finger = await tester.startGesture(const Offset(200, 400));
      await finger.moveBy(const Offset(0, -60));
      native.measure.complete();
      await work(tester);
      expect(rectOf(tester, 0).width, width);
      final double top = rectOf(tester, 0).top;
      await finger.moveBy(const Offset(0, -40));
      await tester.pump();
      expect(rectOf(tester, 0).top, closeTo(top - 40, 0.5), reason: 'the drag goes on');
      await finger.up();
      await work(tester);
      expect(rectOf(tester, 0).width, greaterThan(width * 1.4));
      await finish(tester);
    });

    testWidgets('a swipe is not lost', (WidgetTester tester) async {
      final (_SlowMargins native, PdfDocument document) = await open(tester);
      await pump(tester, document, mode: PdfLayoutMode.single);
      final TestGesture finger = await tester.startGesture(const Offset(350, 300));
      for (int i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(-25, 0), timeStamp: Duration(milliseconds: 10 * i));
        await tester.pump(const Duration(milliseconds: 10));
      }
      native.measure.complete();
      await work(tester);
      await finger.up(timeStamp: const Duration(milliseconds: 60));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await work(tester);
      expect(controller.currentPage, 1);
      expect(rectOf(tester, 1).width, greaterThan(500));
      await finish(tester);
    });

    testWidgets('cropping works after the view had no height', (WidgetTester tester) async {
      final (_SlowMargins native, PdfDocument document) = await open(tester);
      await pump(tester, document, mode: PdfLayoutMode.single, size: const Size(400, 0));
      native.measure.complete();
      await work(tester);
      await pump(tester, document, mode: PdfLayoutMode.single);
      expect(tester.takeException(), isNull);
      expect(rectOf(tester, 0).width, greaterThan(500));
      await finish(tester);
    });

    testWidgets('a page measured by an earlier view shows its margins', (WidgetTester tester) async {
      final (_SlowMargins native, PdfDocument document) = await open(tester, widePage: 5);
      native.measure.complete();
      await tester.runAsync(document.marginCrop);
      await pump(tester, document, mode: PdfLayoutMode.single);
      controller.jumpToPage(5);
      await tester.pump();
      await work(tester);
      final double cut = rectOf(tester, 5).width;
      // Another view of the same document finishes first.
      await tester.runAsync(() => document.measureInk(5, native.wideImage!));
      await tester.pump(const Duration(milliseconds: 100));
      await work(tester);
      expect(rectOf(tester, 5).width, lessThan(cut * 0.8));
      expect(rectOf(tester, 5).left, greaterThanOrEqualTo(-10));
      await finish(tester);
    });
  });
}
