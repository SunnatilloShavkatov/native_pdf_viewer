import 'dart:math';
import 'dart:ui';

import 'package:native_pdf_viewer/src/text/pdf_text_layer.dart';

/// How much more a step up or down counts than one sideways. Beside the end of a short line its last glyph wins over
/// the next line, while between two lines the text column under the pointer wins over the one next to it.
const double _lineWeight = 30;

/// Index of the glyph a mouse drag at [point] (normalized) reaches, however far away it is. Null without any text.
int? glyphNearest(PdfTextLayer layer, Offset point) {
  int? nearest;
  double nearestDistance = double.infinity;
  for (int i = 0; i < layer.chars.length; i++) {
    final Rect box = layer.chars[i].box;
    if (box.isEmpty) {
      continue;
    }
    final double dx = max(0, max(box.left - point.dx, point.dx - box.right));
    final double dy = max(0, max(box.top - point.dy, point.dy - box.bottom));
    final double distance = dx + dy * _lineWeight;
    if (distance < nearestDistance) {
      nearestDistance = distance;
      nearest = i;
    }
  }
  return nearest;
}
