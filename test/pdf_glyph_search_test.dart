import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/text/pdf_glyph_search.dart';

void main() {
  // A long line, a short one below it, and a second column whose lines sit a little lower.
  final PdfTextLayer layer = PdfTextLayer(const <PdfChar>[
    PdfChar('a', Rect.fromLTRB(0.1, 0.100, 0.2, 0.114)),
    PdfChar('b', Rect.fromLTRB(0.2, 0.118, 0.3, 0.132)),
    PdfChar(' ', Rect.zero),
    PdfChar('c', Rect.fromLTRB(0.1, 0.136, 0.4, 0.150)),
    PdfChar('d', Rect.fromLTRB(0.6, 0.108, 0.9, 0.122)),
  ]);

  test('finds the glyph under the pointer', () {
    expect(glyphNearest(layer, const Offset(0.15, 0.105)), 0);
    expect(glyphNearest(layer, const Offset(0.7, 0.110)), 4);
  });

  test('beside the end of a short line its last glyph wins over the next line', () {
    expect(glyphNearest(layer, const Offset(0.38, 0.120)), 1);
  });

  test('between two lines the column under the pointer wins', () {
    expect(glyphNearest(layer, const Offset(0.25, 0.134)), isNot(4));
  });

  test('far below the text the last line wins', () {
    expect(glyphNearest(layer, const Offset(0.3, 5)), 3);
  });

  test('gives nothing without text', () {
    expect(glyphNearest(PdfTextLayer.empty, Offset.zero), isNull);
    expect(glyphNearest(PdfTextLayer(const <PdfChar>[PdfChar(' ', Rect.zero)]), Offset.zero), isNull);
  });
}
