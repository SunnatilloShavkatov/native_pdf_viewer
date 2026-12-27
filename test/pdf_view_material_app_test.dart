import 'dart:typed_data';

// This test covers apps that still use the deprecated SDK library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as sdk;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

void main() {
  // The viewer is built with package:material_ui, while most apps still use the SDK's Material library.
  testWidgets('the toolbars and the scroll head work in an app built with the SDK Material library', (
    WidgetTester tester,
  ) async {
    PdfNative.instance = FakePdfNative(
      pages: 5,
      image: onePixelImage,
      layerJson: '[["c",0.1,0.3,0.2,0.35],["a",0.2,0.3,0.3,0.35],["t",0.3,0.3,0.4,0.35]]',
    );
    final PdfDocument document = await PdfDocument.openBytes(Uint8List(1));
    final PdfViewController controller = PdfViewController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      sdk.MaterialApp(
        home: sdk.Scaffold(
          body: PdfView(document: document, controller: controller),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    final Size page = tester.getSize(find.byType(PdfView));
    await tester.longPressAt(Offset(page.width * 0.25, 12 + page.width * 792 / 612 * 0.325));
    await tester.pumpAndSettle();
    expect(controller.selectedText, 'cat');
    expect(tester.takeException(), isNull);
    // The icon button tooltips need an Overlay and Material localizations.
    await tester.longPress(find.byType(Icon).first);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    controller.jumpToPage(3);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
