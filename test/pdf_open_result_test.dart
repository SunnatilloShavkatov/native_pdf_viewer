import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

void main() {
  group('checkOpened', () {
    test('returns a usable document id unchanged', () {
      expect(checkOpened(7, 'sample.pdf'), 7);
    });

    test('reports a failure as an open error', () {
      expect(
        () => checkOpened(-1, 'broken.pdf'),
        throwsA(isA<PdfException>().having((PdfException e) => e.message, 'message', contains('Cannot open'))),
      );
    });
  });
}
