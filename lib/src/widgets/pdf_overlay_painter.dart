import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/src/highlight/pdf_highlight.dart';

/// Paints saved highlights, search matches and the live selection over a page. Rects are normalized (0..1).
class PdfOverlayPainter extends CustomPainter {
  const new({
    required this.highlights,
    required this.selection,
    required this.selectionColor,
    this.matches = const <Rect>[],
    this.currentMatch = const <Rect>[],
    this.matchColor = const Color(0xFFFFC107),
    this.currentMatchColor = const Color(0xFFFF5722),
  });

  final List<PdfHighlight> highlights;
  final List<Rect> selection;
  final Color selectionColor;

  /// Search matches without the one shown now, which is [currentMatch].
  final List<Rect> matches;
  final List<Rect> currentMatch;
  final Color matchColor;
  final Color currentMatchColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (final PdfHighlight highlight in highlights) {
      _fill(canvas, size, highlight.rects, Color(highlight.color).withValues(alpha: 0.4));
    }
    _fill(canvas, size, matches, matchColor.withValues(alpha: 0.4));
    _fill(canvas, size, currentMatch, currentMatchColor.withValues(alpha: 0.5));
    _fill(canvas, size, selection, selectionColor.withValues(alpha: 0.35));
  }

  static void _fill(Canvas canvas, Size size, List<Rect> rects, Color color) {
    final Paint paint = Paint()..color = color;
    for (final Rect rect in rects) {
      canvas.drawRect(_scale(rect, size), paint);
    }
  }

  static Rect _scale(Rect rect, Size size) =>
      Rect.fromLTRB(rect.left * size.width, rect.top * size.height, rect.right * size.width, rect.bottom * size.height);

  /// Compares contents: the page rebuilds these lists on every frame, so identity would repaint needlessly.
  @override
  bool shouldRepaint(PdfOverlayPainter oldDelegate) =>
      !listEquals(oldDelegate.highlights, highlights) ||
      !listEquals(oldDelegate.selection, selection) ||
      !listEquals(oldDelegate.matches, matches) ||
      !listEquals(oldDelegate.currentMatch, currentMatch) ||
      oldDelegate.selectionColor != selectionColor ||
      oldDelegate.matchColor != matchColor ||
      oldDelegate.currentMatchColor != currentMatchColor;
}
