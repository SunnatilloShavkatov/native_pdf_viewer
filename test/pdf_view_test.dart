import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_overlay_painter.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_scroll_head.dart';

import 'support/fake_pdf_native.dart';

const Size _view = Size(400, 600);

/// "cat" near the bottom of every page.
const String _layer = '[["c",0.1,0.8,0.2,0.85],["a",0.2,0.8,0.3,0.85],["t",0.3,0.8,0.4,0.85]]';

Future<PdfDocument> _open(FakePdfNative native) {
  PdfNative.instance = native;
  return PdfDocument.openBytes(Uint8List(1));
}

Future<void> _pump(WidgetTester tester, PdfView view, {Size size = _view}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(size: size, child: view),
      ),
    ),
  );
  await tester.pump();
}

/// Lets pages load and the scroll head fade out, so no timer is left.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 2));
  await tester.pump(const Duration(milliseconds: 300));
}

/// Runs a page animation to its end. `pumpAndSettle` would wait forever for the loading spinners.
Future<void> _animate(WidgetTester tester) async {
  for (int i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Rect _pageRect(WidgetTester tester, int page) =>
    tester.getRect(find.byWidgetPredicate((Widget w) => w is PdfPageView && w.page == page));

void main() {
  late PdfViewController controller;

  setUp(() => controller = PdfViewController());
  tearDown(() => controller.dispose());

  testWidgets('starts at initialPage and initialZoom', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 20));
    await _pump(tester, PdfView(document: document, controller: controller, initialPage: 7, initialZoom: 2));
    expect(controller.isAttached, isTrue);
    expect(controller.pageCount, 20);
    expect(controller.currentPage, 7);
    expect(controller.zoom, 2);
    expect(_pageRect(tester, 7).top, 12);
    expect(_pageRect(tester, 7).width, 800);
    await _settle(tester);
  });

  for (final PdfLayoutMode mode in PdfLayoutMode.values) {
    for (final Axis axis in Axis.values) {
      testWidgets('navigates in ${mode.name} ${axis.name} mode', (WidgetTester tester) async {
        final List<int> pages = <int>[];
        final PdfDocument document = await _open(const FakePdfNative(pages: 20));
        await _pump(
          tester,
          PdfView(
            document: document,
            controller: controller,
            layoutMode: mode,
            scrollDirection: axis,
            onPageChanged: pages.add,
          ),
        );

        controller.jumpToPage(12);
        await tester.pump();
        expect(controller.currentPage, 12);
        expect(controller.nextPage(), isTrue);
        await _animate(tester);
        expect(controller.currentPage, 13);
        expect(controller.previousPage(animate: false), isTrue);
        await tester.pump();
        expect(controller.currentPage, 12);
        controller.jumpToPage(19);
        await tester.pump();
        expect(controller.currentPage, 19);
        expect(controller.nextPage(), isFalse);
        controller.jumpToPage(0);
        await tester.pump();
        expect(controller.previousPage(), isFalse);
        expect(pages, <int>[12, 13, 12, 19, 0]);
        expect(() => controller.jumpToPage(20), throwsRangeError);
        expect(() => controller.jumpToPage(-1), throwsRangeError);
        await _settle(tester);
      });

      testWidgets('zooms around the middle in ${mode.name} ${axis.name} mode', (WidgetTester tester) async {
        final PdfDocument document = await _open(const FakePdfNative(pages: 5));
        final List<double> zooms = <double>[];
        await _pump(
          tester,
          PdfView(
            document: document,
            controller: controller,
            layoutMode: mode,
            scrollDirection: axis,
            initialPage: 2,
            maxZoom: 3,
            onZoomChanged: zooms.add,
          ),
        );
        final Rect before = _pageRect(tester, 2);
        final Offset center = _view.center(Offset.zero);
        controller.setZoom(2);
        await tester.pump();
        final Rect after = _pageRect(tester, 2);
        expect(after.width, closeTo(before.width * 2, 0.01));
        expect((center.dx - after.left) / after.width, closeTo((center.dx - before.left) / before.width, 0.01));
        expect((center.dy - after.top) / after.height, closeTo((center.dy - before.top) / before.height, 0.01));

        controller.setZoom(99);
        expect(controller.zoom, 3);
        controller.setZoom(0.1);
        await tester.pump();
        expect(controller.zoom, 1);
        expect(zooms, <double>[2, 3, 1]);
        expect(controller.currentPage, 2);
        await _settle(tester);
      });
    }
  }

  testWidgets('a swipe turns the page in single mode', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 3));
    await _pump(
      tester,
      PdfView(
        document: document,
        controller: controller,
        layoutMode: PdfLayoutMode.single,
        scrollDirection: Axis.horizontal,
      ),
    );
    await tester.fling(find.byType(PdfView), const Offset(-300, 0), 1000);
    await _animate(tester);
    expect(controller.currentPage, 1);
    await _settle(tester);
  });

  testWidgets('changing the arrangement keeps the page and zoom', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 9));
    await _pump(tester, PdfView(document: document, controller: controller));
    controller
      ..jumpToPage(5)
      ..setZoom(2);
    await tester.pump();
    await _pump(tester, PdfView(document: document, controller: controller, layoutMode: PdfLayoutMode.single));
    expect(controller.currentPage, 5);
    expect(controller.zoom, 2);
    expect(_pageRect(tester, 5).width, 800);
    await _settle(tester);
  });

  testWidgets('a new view size keeps the page', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 9));
    final PdfView view = PdfView(document: document, controller: controller, initialPage: 6);
    await _pump(tester, view);
    await _pump(tester, view, size: const Size(700, 300));
    expect(controller.currentPage, 6);
    expect(_pageRect(tester, 6).width, 700);
    await _settle(tester);
  });

  testWidgets('a new document starts from its first page and drops the search', (WidgetTester tester) async {
    final PdfDocument first = await _open(const FakePdfNative(pages: 9, layerJson: _layer));
    await _pump(tester, PdfView(document: first, controller: controller));
    await controller.searcher.search('cat');
    controller.jumpToPage(6);
    await tester.pump();
    final PdfDocument second = await _open(const FakePdfNative(pages: 3));
    await _pump(tester, PdfView(document: second, controller: controller));
    expect(controller.pageCount, 3);
    expect(controller.currentPage, 0);
    expect(controller.searcher.matchCount, 0);
    await _settle(tester);
  });

  testWidgets('a replaced controller is detached and the new one takes over', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 9));
    await _pump(tester, PdfView(document: document, controller: controller, initialPage: 4));
    final PdfViewController other = PdfViewController();
    addTearDown(other.dispose);
    await _pump(tester, PdfView(document: document, controller: other));
    expect(controller.isAttached, isFalse);
    expect(() => controller.jumpToPage(1), throwsStateError);
    expect(other.currentPage, 4);
    await tester.pumpWidget(const SizedBox());
    expect(other.isAttached, isFalse);
  });

  testWidgets('dragging the scroll head moves through the document', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 50));
    await _pump(tester, PdfView(document: document, controller: controller));
    controller.jumpToPage(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('2 / 50'), findsOneWidget);
    await tester.drag(find.text('2 / 50'), const Offset(0, 2000));
    await tester.pump();
    expect(controller.currentPage, greaterThanOrEqualTo(48));
    await _settle(tester);
    final AnimatedOpacity head = tester.widget(
      find.descendant(of: find.byType(PdfScrollHead), matching: find.byType(AnimatedOpacity)),
    );
    expect(head.opacity, 0);
  });

  testWidgets('search shows the first match from the current page and steps around', (WidgetTester tester) async {
    final PdfDocument document = await _open(FakePdfNative(pages: 6, layerJson: _layer, image: onePixelImage));
    await _pump(tester, PdfView(document: document, controller: controller, initialPage: 3));
    final PdfTextSearcher searcher = controller.searcher;
    await searcher.search('CAT');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(searcher.matchCount, 6);
    expect(searcher.isSearching, isFalse);
    expect(searcher.currentIndex, 3);

    final Rect page = _pageRect(tester, 3);
    expect(page.top + page.height * 0.825, closeTo(300, 1), reason: 'the match is in the middle of the view');
    final Iterable<PdfOverlayPainter> painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((CustomPaint paint) => paint.foregroundPainter)
        .whereType<PdfOverlayPainter>();
    expect(painters.where((PdfOverlayPainter p) => p.currentMatch.isNotEmpty), hasLength(1));

    searcher
      ..next()
      ..next();
    expect(searcher.currentIndex, 5);
    searcher.next();
    expect(searcher.currentIndex, 0);
    searcher.previous();
    expect(searcher.currentIndex, 5);
    await tester.pump();
    expect(controller.currentPage, 5);

    searcher.clear();
    expect(searcher.matches, isEmpty);
    expect(searcher.currentMatch, isNull);
    await _settle(tester);
  });

  testWidgets('a new search replaces the running one', (WidgetTester tester) async {
    final PdfDocument document = await _open(const FakePdfNative(pages: 6, layerJson: _layer));
    await _pump(tester, PdfView(document: document, controller: controller));
    final Future<void> replaced = controller.searcher.search('cat');
    final Future<void> last = controller.searcher.search('dog');
    await Future.wait(<Future<void>>[replaced, last]);
    expect(controller.searcher.query, 'dog');
    expect(controller.searcher.matchCount, 0);
    await _settle(tester);
  });

  testWidgets('links: a web link is reported, an internal one is followed', (WidgetTester tester) async {
    final List<Uri> opened = <Uri>[];
    final PdfDocument document = await _open(
      FakePdfNative(
        pages: 9,
        image: onePixelImage,
        linksJson: '[[0,0,1,0.2,"https://example.com/",-1,0],[0,0.3,1,0.6,"",5,0.5]]',
      ),
    );
    await _pump(tester, PdfView(document: document, controller: controller, onLinkTap: opened.add));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    await tester.tapAt(const Offset(200, 50));
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened.map((Uri uri) => uri.host), <String>['example.com']);

    await tester.tapAt(const Offset(200, 250));
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.currentPage, 5);
    final Rect page = _pageRect(tester, 5);
    expect(page.top + page.height * 0.5, closeTo(12, 1));
    await _settle(tester);
  });

  testWidgets('double tap selects a word, or zooms when asked', (WidgetTester tester) async {
    final List<String?> selections = <String?>[];
    final PdfDocument document = await _open(FakePdfNative(image: onePixelImage, layerJson: _layer));
    Future<void> doubleTap() async {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      final Rect page = _pageRect(tester, 0);
      final Offset word = page.topLeft + Offset(page.width * 0.25, page.height * 0.82);
      await tester.tapAt(word);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(word);
      await tester.pumpAndSettle();
    }

    await _pump(tester, PdfView(document: document, controller: controller, onSelectionChanged: selections.add));
    await doubleTap();
    expect(selections, <String?>['cat']);
    expect(controller.zoom, 1);
    controller.clearSelection();
    expect(selections, <String?>['cat', null]);

    await _pump(tester, PdfView(document: document, controller: controller, doubleTapToZoom: true));
    await doubleTap();
    expect(controller.zoom, 2);
    await doubleTap();
    expect(controller.zoom, 1);
    expect(controller.selection, isNull);
    await _settle(tester);
  });

  testWidgets('a long press selects whole words and grows word by word', (WidgetTester tester) async {
    const String text = 'one two three';
    final String layer = jsonEncode(<Object>[
      for (int i = 0; i < text.length; i++) <Object>[text[i], 0.1 + i * 0.05, 0.5, 0.15 + i * 0.05, 0.55],
    ]);
    final PdfDocument document = await _open(FakePdfNative(image: onePixelImage, layerJson: layer));
    await _pump(tester, PdfView(document: document, controller: controller));
    await _settle(tester);
    final Rect page = _pageRect(tester, 0);
    Offset glyph(int index) => page.topLeft + Offset((0.125 + index * 0.05) * page.width, 0.525 * page.height);

    final TestGesture finger = await tester.startGesture(glyph(5));
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.selectedText, 'two');
    await finger.moveTo(glyph(4));
    await tester.pump();
    expect(controller.selectedText, 'two', reason: 'moving inside the word must not cut it');
    await finger.moveTo(glyph(9));
    await tester.pump();
    expect(controller.selectedText, 'two three');
    await finger.moveTo(glyph(1));
    await tester.pump();
    expect(controller.selectedText, 'one two');
    await finger.up();
    await _settle(tester);
  });

  testWidgets('an empty document shows nothing and does not fail', (WidgetTester tester) async {
    for (final PdfLayoutMode mode in PdfLayoutMode.values) {
      final PdfDocument document = await _open(const FakePdfNative(pages: 0));
      await _pump(tester, PdfView(document: document, controller: controller, layoutMode: mode));
      controller.setZoom(2);
      await tester.pump();
      expect(find.byType(PdfPageView), findsNothing);
      expect(() => controller.jumpToPage(0), throwsRangeError);
    }
  });
}
