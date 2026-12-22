import 'dart:typed_data';

import 'package:native_pdf_viewer/src/text/pdf_text_layer.dart';

/// The text of one page in a compact, searchable form. Much smaller than the [PdfTextLayer] it is built from, so a
/// document can keep one per page and repeated searches need no new extraction.
class PdfTextIndex {
  new _(this._text, this._glyphs);

  factory of(PdfTextLayer layer) {
    final StringBuffer text = StringBuffer();
    final List<int> glyphs = <int>[];
    bool endsWithSpace = true;
    void add(String value, int glyph) {
      if (value == ' ') {
        if (endsWithSpace) {
          return;
        }
        endsWithSpace = true;
      } else {
        endsWithSpace = false;
      }
      text.write(value);
      glyphs.addAll(List<int>.filled(value.length, glyph));
    }

    for (int i = 0; i < layer.chars.length; i++) {
      if (layer.breaksBefore(i)) {
        add(' ', i);
      }
      final String char = layer.chars[i].char;
      if (char.isNotEmpty) {
        add(_fold(char), i);
      }
    }
    return PdfTextIndex._(text.toString(), Int32List.fromList(glyphs));
  }

  final String _text;

  /// Glyph index of every code unit of [_text].
  final Int32List _glyphs;

  late final String _lowerText = _lower(_text);

  /// Inclusive glyph ranges that match [query]. Line breaks and repeated spaces count as one space, and all
  /// apostrophe forms are equal, so `o'zbek` finds `oʻzbek`.
  List<(int, int)> find(String query, {bool caseSensitive = false, bool wholeWord = false}) {
    final String folded = _fold(query).replaceAll(_spaces, ' ').trim();
    if (folded.isEmpty) {
      return const <(int, int)>[];
    }
    final String text = caseSensitive ? _text : _lowerText;
    final String needle = caseSensitive ? folded : _lower(folded);
    final List<(int, int)> matches = <(int, int)>[];
    int at = text.indexOf(needle);
    while (at >= 0) {
      final int end = at + needle.length;
      if (!wholeWord || _isWord(at, end)) {
        matches.add((_glyphs[at], _glyphs[end - 1]));
        at = text.indexOf(needle, end);
      } else {
        at = text.indexOf(needle, at + 1);
      }
    }
    return matches;
  }

  bool _isWord(int start, int end) =>
      (start == 0 || !_wordChar.hasMatch(_text[start - 1])) && (end == _text.length || !_wordChar.hasMatch(_text[end]));

  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _wordChar = RegExp(r"[\p{L}\p{N}_']", unicode: true);
  static final RegExp _apostrophes = RegExp('[\u2018\u2019\u02BB\u02BC\u0060\u00B4]');
  static final RegExp _ligature = RegExp('[\uFB00-\uFB06]');
  static const List<String> _ligatures = <String>['ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st'];

  static String _fold(String value) => value
      .replaceAll(_spaces, ' ')
      .replaceAll(_apostrophes, "'")
      .replaceAllMapped(_ligature, (Match m) => _ligatures[m[0]!.codeUnitAt(0) - 0xFB00]);

  /// Lower case with the same length: `İ` is the one letter that would grow and shift the glyph positions.
  static String _lower(String value) => value.replaceAll('\u0130', 'I').toLowerCase();
}
