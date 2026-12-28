import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

void main() {
  test('opening a document without the native side throws UnsupportedError', () {
    expect(PdfDocument.openBytes(Uint8List(1)), throwsUnsupportedError);
  });
}
