import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

void main() {
  const String json = '[["a",0.1,0.1,0.2,0.2],["b",0.2,0.1,0.3,0.2],["c",0.3,0.1,0.4,0.2]]';

  setUp(() => PdfNative.instance = const FakePdfNative(pages: 1));

  Future<(PdfDocument, PdfViewController)> openWithController() async {
    final PdfDocument doc = await PdfDocument.openBytes(Uint8List(4));
    final PdfViewController controller = PdfViewController()..attach(doc);
    return (doc, controller);
  }

  test('highlightSelection adds one highlight', () async {
    final (PdfDocument doc, PdfViewController controller) = await openWithController();
    controller
      ..startSelection(0, PdfTextLayer.fromJson(json), 0)
      ..extendSelection(2);
    await controller.highlightSelection();
    expect(doc.highlights, hasLength(1));
    expect(doc.highlights.single.text, 'abc');
  });

  test('highlighting the same text again replaces instead of stacking', () async {
    final (PdfDocument doc, PdfViewController controller) = await openWithController();
    final PdfTextLayer layer = PdfTextLayer.fromJson(json);
    controller
      ..startSelection(0, layer, 0)
      ..extendSelection(2);
    await controller.highlightSelection();
    controller
      ..startSelection(0, layer, 1)
      ..extendSelection(2);
    await controller.highlightSelection();
    expect(doc.highlights, hasLength(1));
    expect(doc.highlights.single.text, 'bc');
  });

  test('a picked highlight can be deleted', () async {
    final (PdfDocument doc, PdfViewController controller) = await openWithController();
    controller
      ..startSelection(0, PdfTextLayer.fromJson(json), 0)
      ..extendSelection(2);
    await controller.highlightSelection();
    controller.selectHighlight(doc.highlights.single.id);
    expect(controller.activeHighlightId, isNotNull);
    expect(await controller.deleteActiveHighlight(), isTrue);
    expect(doc.highlights, isEmpty);
    expect(controller.activeHighlightId, isNull);
  });
}
