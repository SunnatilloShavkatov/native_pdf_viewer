import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

/// Checks the gestures of the viewer on really rendered pages: `flutter test integration_test`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> waitFor(WidgetTester tester, bool Function() isDone) async {
    for (int i = 0; i < 100 && !isDone(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(isDone(), isTrue);
  }

  testWidgets('taps, selection, labels and zoom work on a rendered page', (WidgetTester tester) async {
    final PdfViewController controller = PdfViewController();
    addTearDown(controller.dispose);
    final List<PdfTapDetails> taps = <PdfTapDetails>[];
    PdfDocument? document;
    Widget app({required bool enableTextSelection}) => MaterialApp(
      home: Scaffold(
        body: PdfLoader.asset(
          'assets/guide.pdf',
          onLoaded: (PdfDocument loaded) => document = loaded,
          builder: (BuildContext context, PdfDocument document) => PdfView(
            document: document,
            controller: controller,
            enableTextSelection: enableTextSelection,
            labels: const PdfViewLabels(copy: 'Nusxalash'),
            onTap: taps.add,
          ),
        ),
      ),
    );

    await tester.pumpWidget(app(enableTextSelection: true));
    await waitFor(tester, () => document != null && find.byType(Image).evaluate().isNotEmpty);
    final PdfTextMatch title = (await document!.searchPage(0, 'Contents')).first;
    final PdfTextLayer layer = await document!.textLayer(0);
    await tester.pump(const Duration(milliseconds: 300));

    Rect page() => tester.getRect(find.byType(Image).first);
    Offset at(Offset point) => page().topLeft + Offset(point.dx * page().width, point.dy * page().height);
    final Offset word = at(layer.rectsBetween(title.start, title.end).single.center);

    // The bottom of the page is below the edge of a desktop window.
    await tester.tapAt(at(const Offset(0.5, 0.02)));
    await waitFor(tester, () => taps.isNotEmpty);
    expect(taps.single.page, 0);
    expect(taps.single.pagePosition!.dy, closeTo(0.02, 0.01));

    await tester.longPressAt(word);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.selectedText, 'Contents');
    expect(find.byTooltip('Nusxalash'), findsOneWidget);

    await tester.pumpWidget(app(enableTextSelection: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.selection, isNull);
    await tester.longPressAt(word);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.selection, isNull);

    controller.setZoom(3);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.zoom, 3);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  }, skip: defaultTargetPlatform == TargetPlatform.android); // It selects text, which Android lacks.
}
