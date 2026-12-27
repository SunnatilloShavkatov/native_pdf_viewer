import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_theme.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_scroll_head.dart';

import 'support/fake_pdf_native.dart';

void main() {
  late PdfViewController controller;
  late PdfDocument document;

  setUp(() async {
    PdfNative.instance = const FakePdfNative(pages: 20);
    controller = PdfViewController();
    document = await PdfDocument.openBytes(Uint8List(1));
  });
  tearDown(() => controller.dispose());

  Future<void> pump(WidgetTester tester, PdfPageTheme? theme) async {
    await tester.pumpWidget(
      MaterialApp(
        // Gives its body loose constraints, which the viewer must still fill.
        home: Scaffold(
          body: theme == null
              ? PdfView(document: document, controller: controller)
              : PdfView(document: document, controller: controller, pageTheme: theme),
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets pages load and the scroll head fade out, so no timer is left.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('keeps the colors of the document by default', (WidgetTester tester) async {
    await pump(tester, null);
    expect(find.byType(ColorFiltered), findsNothing);
    await settle(tester);
  });

  for (final PdfPageTheme theme in <PdfPageTheme>[PdfPageTheme.sepia, PdfPageTheme.night, PdfPageTheme.black]) {
    testWidgets('${theme.name} recolors the pages but not the scroll head', (WidgetTester tester) async {
      await pump(tester, theme);
      final Finder filtered = find.byType(ColorFiltered);
      expect(tester.widget<ColorFiltered>(filtered).colorFilter, theme.colorFilter);
      expect(tester.getSize(filtered), tester.getSize(find.byType(Scaffold)));
      expect(find.descendant(of: filtered, matching: find.byType(PdfPageView)), findsWidgets);
      expect(find.byType(PdfScrollHead), findsOneWidget);
      expect(find.descendant(of: filtered, matching: find.byType(PdfScrollHead)), findsNothing);
      await settle(tester);
    });
  }

  testWidgets('a new theme keeps the page, the zoom and the loaded pages', (WidgetTester tester) async {
    await pump(tester, PdfPageTheme.light);
    controller
      ..setZoom(2)
      ..jumpToPage(7);
    await tester.pump();
    final Finder page = find.byWidgetPredicate((Widget w) => w is PdfPageView && w.page == 7);
    final State<StatefulWidget> state = tester.state(page);
    final Rect rect = tester.getRect(page);

    for (final PdfPageTheme theme in <PdfPageTheme>[PdfPageTheme.night, PdfPageTheme.sepia, PdfPageTheme.light]) {
      await pump(tester, theme);
      expect(controller.currentPage, 7);
      expect(controller.zoom, 2);
      expect(tester.state(page), same(state));
      expect(tester.getRect(page), rect);
    }
    await settle(tester);
  });
}
