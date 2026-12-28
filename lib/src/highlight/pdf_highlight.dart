import 'dart:ui';

/// A user highlight on one page. [rects] are normalized to the page (0..1, top-left origin).
class PdfHighlight {
  /// Creates a highlight. Add it with `PdfDocument.addHighlight`.
  const new({required this.id, required this.page, required this.rects, required this.text, this.color = 0xFFFFEB3B});

  /// Reads a highlight written by [toJson]. Throws when the data is damaged.
  factory fromJson(Map<String, Object?> json) {
    final List<dynamic> rects = json['rects']! as List<dynamic>;
    return PdfHighlight(
      id: json['id']! as String,
      page: json['page']! as int,
      text: json['text']! as String,
      color: json['color']! as int,
      rects: <Rect>[
        for (final dynamic r in rects)
          Rect.fromLTRB(
            ((r as List<dynamic>)[0] as num).toDouble(),
            (r[1] as num).toDouble(),
            (r[2] as num).toDouble(),
            (r[3] as num).toDouble(),
          ),
      ],
    );
  }

  /// Identifies the highlight in its document. `PdfDocument.removeHighlight` takes it.
  final String id;

  /// Zero-based page.
  final int page;

  /// Boxes of the highlighted text, one per line, from 0 to 1 with a top left origin.
  final List<Rect> rects;

  /// The highlighted text.
  final String text;

  /// ARGB color. Defaults to yellow, `0xFFFFEB3B`.
  final int color;

  /// Data for `jsonEncode`, for example to send highlights to a server. Read it with [PdfHighlight.fromJson].
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'page': page,
    'text': text,
    'color': color,
    'rects': <List<double>>[
      for (final Rect r in rects) <double>[r.left, r.top, r.right, r.bottom],
    ],
  };
}
