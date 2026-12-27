import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';

import 'support/fake_pdf_native.dart';

void main() {
  const Size landscape = Size(800, 400);
  const Size portrait = Size(400, 800);
  late PdfViewController controller;
  late List<int> reported;

  setUp(() {
    controller = PdfViewController();
    reported = <int>[];
  });
  tearDown(() => controller.dispose());

  Future<void> pump(
    WidgetTester tester,
    PdfDocument document,
    Size size, {
    PdfLayoutMode mode = PdfLayoutMode.spread,
    int initialPage = 0,
    double initialZoom = 1,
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
              layoutMode: mode,
              scrollDirection: mode == PdfLayoutMode.continuous ? Axis.vertical : Axis.horizontal,
              initialPage: initialPage,
              initialZoom: initialZoom,
              onPageChanged: reported.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<PdfDocument> open(int pages) {
    PdfNative.instance = FakePdfNative(pages: pages);
    return PdfDocument.openBytes(Uint8List(1));
  }

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Pages inside the view, from left to right.
  List<int> shown(WidgetTester tester, Size size) {
    final List<(double, int)> pages = <(double, int)>[
      for (final Element element in find.byType(PdfPageView, skipOffstage: false).evaluate())
        if (tester.getRect(find.byElementPredicate((Element e) => e == element, skipOffstage: false))
            case final Rect rect when rect.center.dx > 0 && rect.center.dx < size.width)
          (rect.left, (element.widget as PdfPageView).page),
    ]..sort(((double, int) a, (double, int) b) => a.$1.compareTo(b.$1));
    return <int>[for (final (_, int page) in pages) page];
  }

  testWidgets('shows the cover alone and then two pages side by side', (WidgetTester tester) async {
    await pump(tester, await open(6), landscape);
    expect(shown(tester, landscape), <int>[0]);
    expect(controller.nextPage(animate: false), isTrue);
    await settle(tester);
    expect(shown(tester, landscape), <int>[1, 2]);
    expect(controller.nextPage(), isTrue);
    await settle(tester);
    expect(shown(tester, landscape), <int>[3, 4]);
    expect(controller.nextPage(), isTrue);
    await settle(tester);
    expect(shown(tester, landscape), <int>[5], reason: 'the last page has no partner');
    expect(controller.nextPage(), isFalse);
    expect(controller.previousPage(), isTrue);
    await settle(tester);
    expect(shown(tester, landscape), <int>[3, 4]);
  });

  testWidgets('a right page can be the current one, and turning still moves by a spread', (WidgetTester tester) async {
    await pump(tester, await open(9), landscape);
    controller.jumpToPage(4);
    await settle(tester);
    expect(shown(tester, landscape), <int>[3, 4]);
    expect(controller.currentPage, 4);
    controller.jumpToPage(3);
    await tester.pump();
    expect(controller.currentPage, 3);
    controller.jumpToPage(4);
    await tester.pump();
    controller.nextPage();
    await settle(tester);
    expect(controller.currentPage, 5);
    controller.previousPage();
    await settle(tester);
    expect(shown(tester, landscape), <int>[3, 4]);
    expect(reported.last, controller.currentPage);

    controller.jumpToPage(4);
    await settle(tester);
    for (final double drag in <double>[-600, 600]) {
      await tester.fling(find.byType(PdfView), Offset(drag, 0), 2000);
      await settle(tester);
    }
    expect(controller.currentPage, 3, reason: 'a swipe back does not remember the requested page');
  });

  testWidgets('one page is shown when the view is tall, and turning the device keeps the page', (
    WidgetTester tester,
  ) async {
    final PdfDocument document = await open(9);
    await pump(tester, document, portrait);
    controller.jumpToPage(4);
    await settle(tester);
    expect(shown(tester, portrait), <int>[4]);
    await pump(tester, document, landscape);
    await settle(tester);
    expect(shown(tester, landscape), <int>[3, 4]);
    expect(controller.currentPage, 4);
    await pump(tester, document, portrait);
    await settle(tester);
    expect(shown(tester, portrait), <int>[4]);
  });

  testWidgets('zoom and documents without or with one page work', (WidgetTester tester) async {
    await pump(tester, await open(5), landscape);
    controller
      ..jumpToPage(2)
      ..setZoom(2);
    await settle(tester);
    expect(controller.zoom, 2);
    expect(tester.takeException(), isNull);
    for (final int pages in <int>[1, 0]) {
      await pump(tester, await open(pages), landscape);
      await settle(tester);
      expect(shown(tester, landscape), hasLength(pages));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('currentPages has both pages, and the end of the book is its last page', (WidgetTester tester) async {
    final PdfDocument document = await open(5);
    await pump(tester, document, landscape);
    expect(controller.currentPages, <int>[0]);
    controller.nextPage();
    await settle(tester);
    expect(controller.currentPages, <int>[1, 2]);
    controller.nextPage();
    await settle(tester);
    expect(controller.currentPages, <int>[3, 4]);
    controller.previousPage();
    await settle(tester);
    await tester.fling(find.byType(PdfView), const Offset(-600, 0), 2000);
    await settle(tester);
    expect(controller.currentPage, 4);
    expect(reported.last, 4);
    expect(controller.nextPage(), isFalse);
    await pump(tester, document, portrait);
    await settle(tester);
    expect(controller.currentPages, <int>[4]);
  });

  testWidgets('fast turns all count, and a turn can be taken back', (WidgetTester tester) async {
    await pump(tester, await open(20), landscape);
    for (int i = 0; i < 3; i++) {
      controller.nextPage();
      await tester.pump(const Duration(milliseconds: 60));
    }
    await settle(tester);
    expect(shown(tester, landscape), <int>[5, 6]);
    controller.previousPage();
    await tester.pump(const Duration(milliseconds: 60));
    controller.jumpToPage(5);
    await settle(tester);
    expect(shown(tester, landscape), <int>[5, 6]);
    expect(controller.currentPage, 5);
  });

  testWidgets('fast turns count in the other modes too', (WidgetTester tester) async {
    for (final PdfLayoutMode mode in <PdfLayoutMode>[PdfLayoutMode.single, PdfLayoutMode.continuous]) {
      final PdfDocument document = await open(20);
      await tester.pumpWidget(
        MaterialApp(
          home: PdfView(document: document, controller: controller, layoutMode: mode),
        ),
      );
      await tester.pump();
      for (int i = 0; i < 3; i++) {
        controller.nextPage();
        await tester.pump(const Duration(milliseconds: 60));
      }
      await settle(tester);
      expect(controller.currentPage, 3, reason: mode.name);
    }
  });

  testWidgets('a turn stopped by the user is forgotten', (WidgetTester tester) async {
    await pump(tester, await open(9), landscape);
    controller.jumpToPage(4, animate: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final TestGesture finger = await tester.startGesture(const Offset(400, 200));
    await tester.pump();
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(400, 0));
    await finger.up();
    await settle(tester);
    expect(controller.currentPage, 0);
    for (final int page in <int>[1, 3]) {
      await tester.fling(find.byType(PdfView), const Offset(-600, 0), 2000);
      await settle(tester);
      expect(controller.currentPage, page);
    }
  });

  testWidgets('turning the device keeps the page that is zoomed', (WidgetTester tester) async {
    final PdfDocument document = await open(9);
    await pump(tester, document, portrait);
    controller
      ..jumpToPage(4)
      ..setZoom(3);
    await settle(tester);
    await pump(tester, document, landscape);
    await settle(tester);
    expect(controller.currentPage, 4);
    final Rect page = tester.getRect(find.byWidgetPredicate((Widget w) => w is PdfPageView && w.page == 4));
    expect(page.overlaps(Offset.zero & landscape), isTrue);
    expect(page.left, lessThan(landscape.width / 2));
  });

  Rect rectOf(WidgetTester tester, int page) =>
      tester.getRect(find.byWidgetPredicate((Widget w) => w is PdfPageView && w.page == page));

  testWidgets('a view that shrinks to nothing comes back', (WidgetTester tester) async {
    for (final PdfLayoutMode mode in PdfLayoutMode.values) {
      for (final PdfLayoutMode next in PdfLayoutMode.values) {
        final PdfDocument document = await open(9);
        await pump(tester, document, portrait, mode: mode);
        controller.jumpToPage(4);
        await settle(tester);
        for (final Size empty in const <Size>[Size(400, 0), Size(0, 400), Size.zero]) {
          await pump(tester, document, empty, mode: mode);
          await pump(tester, document, empty, mode: next);
          await pump(tester, document, landscape, mode: next);
          await pump(tester, document, portrait, mode: mode);
        }
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '${mode.name} to ${next.name}');
        expect(controller.currentPage, 4, reason: '${mode.name} to ${next.name}');
        await pump(tester, document, Size.zero, mode: mode);
        controller.jumpToPage(6);
        await pump(tester, document, portrait, mode: mode);
        await settle(tester);
        expect(controller.currentPage, 6, reason: 'asked while collapsed');
      }
    }
  });

  testWidgets('a list opens on the current page of a spread', (WidgetTester tester) async {
    final PdfDocument document = await open(9);
    await pump(tester, document, landscape);
    controller.jumpToPage(4);
    await settle(tester);
    await pump(tester, document, landscape, mode: PdfLayoutMode.continuous);
    await settle(tester);
    expect(controller.currentPage, 4);
    expect(rectOf(tester, 4).top, closeTo(12, 0.5));
  });

  testWidgets('turning the device shows the page that took most of the zoomed view', (WidgetTester tester) async {
    final PdfDocument document = await open(9);
    await pump(tester, document, landscape);
    controller.jumpToPage(3);
    await settle(tester);
    controller.setZoom(3);
    await settle(tester);
    await tester.drag(find.byType(PdfView), const Offset(-700, 0));
    await settle(tester);
    expect(rectOf(tester, 4).left, lessThan(200));
    await pump(tester, document, portrait);
    await settle(tester);
    // Zoomed pages are wider than the view, so their neighbors reach under it.
    expect(controller.currentPage, 4);
    expect(rectOf(tester, 4).left, lessThanOrEqualTo(0));
    expect(rectOf(tester, 4).right, greaterThanOrEqualTo(portrait.width));
  });

  testWidgets('opens zoomed in on a right page', (WidgetTester tester) async {
    await pump(tester, await open(9), const Size(800, 700), initialPage: 4, initialZoom: 3);
    await settle(tester);
    expect(controller.currentPage, 4);
    expect(rectOf(tester, 4).left, closeTo(0, 1));
  });

  test('turning pages without a view does nothing', () {
    expect(controller.nextPage(), isFalse);
    expect(controller.previousPage(), isFalse);
  });
}
