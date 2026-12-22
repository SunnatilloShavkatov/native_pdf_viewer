import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/search/pdf_text_index.dart';

/// One glyph per item of [glyphs], side by side; every list is a line.
PdfTextIndex _index(List<List<String>> glyphs) => PdfTextIndex.of(
  PdfTextLayer(<PdfChar>[
    for (int line = 0; line < glyphs.length; line++)
      for (int i = 0; i < glyphs[line].length; i++)
        PdfChar(glyphs[line][i], Rect.fromLTWH(i * 0.01, line * 0.05, 0.01, 0.02)),
  ]),
);

PdfTextIndex _line(String text) => _index(<List<String>>[text.split('')]);

void main() {
  test('finds every match without overlaps', () {
    expect(_line('banana na').find('na'), <(int, int)>[(2, 3), (4, 5), (7, 8)]);
    expect(_line('aaaa').find('aa'), <(int, int)>[(0, 1), (2, 3)]);
  });

  test('ignores case unless asked', () {
    final PdfTextIndex index = _line('Pdf PDF');
    expect(index.find('pdf'), hasLength(2));
    expect(index.find('PDF', caseSensitive: true), <(int, int)>[(4, 6)]);
  });

  test('a phrase continues on the next line', () {
    final PdfTextIndex index = _index(<List<String>>['one'.split(''), 'two'.split('')]);
    expect(index.find('one two'), <(int, int)>[(0, 5)]);
    expect(index.find('one   two'), <(int, int)>[(0, 5)]);
  });

  test('wholeWord skips parts of words', () {
    final PdfTextIndex index = _line('art party art');
    expect(index.find('art', wholeWord: true), <(int, int)>[(0, 2), (10, 12)]);
  });

  test('all Uzbek apostrophes are equal', () {
    final PdfTextIndex index = _line('O\u02BBzbekiston o\u2018zbek');
    expect(index.find("o'zbek"), hasLength(2));
    expect(index.find('o\u2019zbek'), hasLength(2));
    expect(index.find('zbek', wholeWord: true), isEmpty, reason: 'the apostrophe belongs to the letter');
  });

  test('a ligature glyph matches its letters', () {
    final PdfTextIndex index = _index(<List<String>>[
      <String>['o', '\uFB03', 'c', 'e'],
    ]);
    expect(index.find('office'), <(int, int)>[(0, 3)]);
    expect(index.find('fi'), <(int, int)>[(1, 1)]);
  });

  test('a letter that grows in lower case keeps the positions right', () {
    expect(_line('\u0130\u0130 abc').find('abc'), <(int, int)>[(3, 5)]);
  });

  test('a blank query finds nothing', () {
    expect(_line('a b').find(' '), isEmpty);
    expect(_line('a b').find(''), isEmpty);
    expect(_index(const <List<String>>[]).find('a'), isEmpty);
  });
}
