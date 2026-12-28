import 'package:flutter/foundation.dart';

/// One search hit: glyphs [start] to [end] (inclusive) of the text layer of [page].
@immutable
class PdfTextMatch {
  /// Creates a match. `PdfDocument.searchPage` and `PdfTextSearcher.matches` return them.
  const new({required this.page, required this.start, required this.end});

  /// Zero-based page.
  final int page;

  /// Index of the first glyph in `PdfTextLayer.chars`.
  final int start;

  /// Index of the last glyph, inclusive.
  final int end;

  @override
  bool operator ==(Object other) =>
      other is PdfTextMatch && other.page == page && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(page, start, end);
}
