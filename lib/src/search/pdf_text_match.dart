import 'package:flutter/foundation.dart';

/// One search hit: glyphs [start] to [end] (inclusive) of the text layer of [page].
@immutable
class PdfTextMatch {
  const new({required this.page, required this.start, required this.end});

  final int page;
  final int start;
  final int end;

  @override
  bool operator ==(Object other) =>
      other is PdfTextMatch && other.page == page && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(page, start, end);
}
