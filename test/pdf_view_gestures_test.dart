import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';

import 'support/fake_pdf_native.dart';

/// "cat" in the upper part of every page, and a web link in the middle.
const String _layer = '[["c",0.1,0.3,0.2,0.35],["a",0.2,0.3,0.3,0.35],["t",0.3,0.3,0.4,0.35]]';
const String _links = '[[0.4,0.45,0.6,0.55,"https://example.com/",-1,0]]';

/// Renders the first [successes] images and fails after that.
class _FailingNative extends FakePdfNative {
  new({this.successes = 0}) : super(pages: 1, image: onePixelImage);

  int successes;

  @override
  Future<Uint8List> renderPage(int docId, int page, int width) =>
      successes-- > 0 ? super.renderPage(docId, page, width) : Future<Uint8List>.error(const PdfException('broken'));
}

void main() {
  late PdfViewController controller;
  late List<PdfTapDetails> taps;

  setUp(() {
    controller = PdfViewController();
    taps = <PdfTapDetails>[];
  });
  tearDown(() => controller.dispose());

  /// Shows one page of 400 x 517.6 at the top left corner of the window, at y 12.
  Future<void> show(
    WidgetTester tester, {
    FakePdfNative? native,
    bool enableTextSelection = true,
    bool doubleTapToZoom = false,
    PdfViewLabels labels = const PdfViewLabels(),
    PdfLayoutMode layoutMode = PdfLayoutMode.continuous,
    PdfDocument? document,
    ValueChanged<Uri>? onLinkTap,
  }) async {
    PdfDocument? shown = document;
    if (shown == null) {
      PdfNative.instance =
          native ?? FakePdfNative(pages: 1, image: onePixelImage, layerJson: _layer, linksJson: _links);
      shown = await PdfDocument.openBytes(Uint8List(1));
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 580,
            child: PdfView(
              document: shown,
              controller: controller,
              layoutMode: layoutMode,
              enableTextSelection: enableTextSelection,
              doubleTapToZoom: doubleTapToZoom,
              labels: labels,
              onLinkTap: onLinkTap,
              onTap: taps.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Offset onPage(WidgetTester tester, double x, double y) {
    final Rect page = tester.getRect(find.byType(PdfPageView).first);
    return Offset(page.left + x * page.width, page.top + y * page.height);
  }

  Future<void> tapAt(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('onTap', () {
    testWidgets('gives the page and the position', (WidgetTester tester) async {
      await show(tester);
      final Offset at = onPage(tester, 0.5, 0.8);
      await tapAt(tester, at);
      expect(taps.single.page, 0);
      expect(taps.single.pagePosition!.dx, closeTo(0.5, 0.001));
      expect(taps.single.pagePosition!.dy, closeTo(0.8, 0.001));
      expect(taps.single.localPosition, offsetMoreOrLessEquals(at));
    });

    testWidgets('gives no page beside the pages', (WidgetTester tester) async {
      await show(tester);
      await tapAt(tester, const Offset(200, 570));
      expect(taps.single.page, isNull);
      expect(taps.single.pagePosition, isNull);
      expect(taps.single.localPosition, const Offset(200, 570));
    });

    testWidgets('works while the page is loading', (WidgetTester tester) async {
      await show(tester, native: const FakePdfNative(pages: 1));
      await tapAt(tester, onPage(tester, 0.5, 0.8));
      expect(taps.single.page, 0);
    });

    testWidgets('leaves out links, highlights, double taps and long presses', (WidgetTester tester) async {
      final List<Uri> links = <Uri>[];
      await show(tester, onLinkTap: links.add);
      await tapAt(tester, onPage(tester, 0.5, 0.5));
      expect(links, <Uri>[Uri.parse('https://example.com/')]);

      final Offset word = onPage(tester, 0.25, 0.325);
      await tester.tapAt(word);
      await tester.pump(const Duration(milliseconds: 50));
      await tapAt(tester, word);
      expect(controller.selectedText, 'cat');
      await controller.highlightSelection();
      await tester.pump();
      await tapAt(tester, word);
      expect(controller.activeHighlightId, isNotNull);
      expect(taps, isEmpty);
    });

    testWidgets('leaves out a tap that clears the selection', (WidgetTester tester) async {
      await show(tester);
      for (final Offset at in <Offset>[onPage(tester, 0.5, 0.8), const Offset(20, 575)]) {
        await tester.longPressAt(onPage(tester, 0.25, 0.325));
        await tester.pump();
        expect(controller.selectedText, 'cat');
        await tapAt(tester, at);
        expect(controller.selection, isNull);
        expect(taps, isEmpty);
      }
      await tapAt(tester, onPage(tester, 0.5, 0.8));
      expect(taps, hasLength(1));
    });
  });

  group('onTap leaves out', () {
    for (final bool enableTextSelection in <bool>[true, false]) {
      testWidgets('a pinch with a still finger, selection $enableTextSelection', (WidgetTester tester) async {
        await show(tester, enableTextSelection: enableTextSelection);
        final TestGesture still = await tester.startGesture(const Offset(100, 200));
        final TestGesture moving = await tester.startGesture(const Offset(200, 200));
        await moving.moveTo(const Offset(250, 200));
        await tester.pump();
        await moving.up();
        await still.up();
        await tester.pump(const Duration(seconds: 1));
        expect(controller.zoom, closeTo(1.5, 0.001));
        expect(taps, isEmpty);
        await tester.pump(const Duration(seconds: 3));
      });
    }

    for (final PdfLayoutMode mode in <PdfLayoutMode>[PdfLayoutMode.continuous, PdfLayoutMode.single]) {
      testWidgets('a tap that stops moving pages in ${mode.name} mode', (WidgetTester tester) async {
        await show(
          tester,
          layoutMode: mode,
          native: FakePdfNative(pages: 30, image: onePixelImage, layerJson: _layer),
        );
        await tester.longPressAt(onPage(tester, 0.25, 0.325));
        await tester.pump();
        expect(controller.selectedText, 'cat');
        if (mode == PdfLayoutMode.continuous) {
          await tester.flingFrom(const Offset(200, 400), const Offset(0, -200), 2000);
        } else {
          controller.nextPage();
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 60));
        await tapAt(tester, const Offset(200, 300));
        expect(taps, isEmpty);
        expect(controller.selectedText, 'cat');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      });
    }
  });

  group('enableTextSelection', () {
    testWidgets('false reports taps at once', (WidgetTester tester) async {
      await show(tester, enableTextSelection: false);
      final Offset at = onPage(tester, 0.5, 0.8);
      await tester.tapAt(at);
      await tester.pump();
      expect(taps, hasLength(1));
      await tester.tapAt(at);
      await tester.pump();
      expect(taps, hasLength(2));
    });

    testWidgets('false ignores long presses and double taps', (WidgetTester tester) async {
      await show(tester, enableTextSelection: false);
      final Offset word = onPage(tester, 0.25, 0.325);
      await tester.longPressAt(word);
      await tester.pump();
      await tester.tapAt(word);
      await tester.pump(const Duration(milliseconds: 50));
      await tapAt(tester, word);
      expect(controller.selection, isNull);
    });

    testWidgets('false keeps the double tap zoom', (WidgetTester tester) async {
      await show(tester, enableTextSelection: false, doubleTapToZoom: true);
      final Offset word = onPage(tester, 0.25, 0.325);
      await tester.tapAt(word);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(word);
      await tester.pumpAndSettle();
      expect(controller.zoom, 2);
      expect(controller.selection, isNull);
    });

    testWidgets('clears the selection when it is turned off', (WidgetTester tester) async {
      PdfNative.instance = FakePdfNative(pages: 1, image: onePixelImage, layerJson: _layer);
      final PdfDocument document = await PdfDocument.openBytes(Uint8List(1));
      await show(tester, document: document);
      await tester.longPressAt(onPage(tester, 0.25, 0.325));
      await tester.pump();
      expect(controller.selection, isNotNull);
      await show(tester, document: document, enableTextSelection: false);
      expect(controller.selection, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('labels are the tooltips of both toolbars', (WidgetTester tester) async {
    await show(
      tester,
      labels: const PdfViewLabels(
        copy: 'Nusxalash',
        highlight: 'Belgilash',
        selectAll: 'Hammasi',
        clear: 'Tozalash',
        deleteHighlight: "O'chirish",
        close: 'Yopish',
      ),
    );
    await tester.longPressAt(onPage(tester, 0.25, 0.325));
    await tester.pump();
    for (final String label in <String>['Nusxalash', 'Belgilash', 'Hammasi', 'Tozalash']) {
      expect(find.byTooltip(label), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Belgilash'));
    await tester.pump();
    await tapAt(tester, onPage(tester, 0.25, 0.325));
    expect(find.byTooltip("O'chirish"), findsOneWidget);
    expect(find.byTooltip('Yopish'), findsOneWidget);
  });

  group('a page that does not render', () {
    testWidgets('is reported and shown as broken', (WidgetTester tester) async {
      await show(tester, native: _FailingNative());
      expect(tester.takeException(), isA<PdfException>());
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });

    testWidgets('stays on screen when only the sharper image fails', (WidgetTester tester) async {
      await show(tester, native: _FailingNative(successes: 1));
      expect(tester.takeException(), isNull);
      controller.setZoom(3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNotNull);
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    });
  });

  testWidgets('the zoom does not jump when a third finger replaces one of a pinch', (WidgetTester tester) async {
    await show(tester);
    final TestGesture first = await tester.startGesture(const Offset(100, 200));
    final TestGesture second = await tester.startGesture(const Offset(200, 200));
    await second.moveTo(const Offset(250, 200));
    await tester.pump();
    expect(controller.zoom, closeTo(1.5, 0.001));
    final TestGesture third = await tester.startGesture(const Offset(350, 500));
    await first.up();
    await third.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(controller.zoom, closeTo(1.5, 0.02));
    await second.up();
    await third.up();
    await tester.pump(const Duration(seconds: 3));
  });
}
