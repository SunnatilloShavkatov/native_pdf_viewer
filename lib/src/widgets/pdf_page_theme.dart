import 'dart:ui';

/// Colors a `PdfView` shows the pages in. Pages are always rendered as they are in the document and recolored on
/// screen, so a switch is instant and renders nothing again.
enum PdfPageTheme {
  /// The colors of the document.
  light,

  /// Warm paper.
  sepia,

  /// Light text on dark grey paper. Colors keep their hue, so highlights stay recognizable; pictures are inverted too.
  night,

  /// Like [night] on black paper, with a black background: an OLED screen uses the least power.
  black,
}

/// Not exported: apps only choose a [PdfPageTheme].
extension PdfPageThemeFilter on PdfPageTheme {
  /// Null when nothing changes, so that the default costs no extra layer.
  ColorFilter? get colorFilter => switch (this) {
    PdfPageTheme.light => null,
    PdfPageTheme.sepia => _sepia,
    PdfPageTheme.night => _night,
    PdfPageTheme.black => _black,
  };

  /// Color to paint behind the pages before the filter. The black theme treats the background as paper.
  Color backgroundFor(Color color) => this == PdfPageTheme.black ? const Color(0xFFFFFFFF) : color;

  /// Multiplies every color by the paper color.
  static const ColorFilter _sepia = ColorFilter.matrix(<double>[
    0.96, 0, 0, 0, 0, //
    0, 0.91, 0, 0, 0, //
    0, 0, 0.82, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  /// Flips the lightness and keeps the hue. White on black is softened: the paper becomes a dark grey and the text a
  /// light grey.
  static const ColorFilter _night = ColorFilter.matrix(<double>[
    0.4483, -1.1157, -0.1126, 0, 216.75, //
    -0.3317, -0.3357, -0.1126, 0, 216.75, //
    -0.3317, -1.1157, 0.6674, 0, 216.75, //
    0, 0, 0, 1, 0, //
  ]);

  /// Same as [_night] with paper that is fully black.
  static const ColorFilter _black = ColorFilter.matrix(<double>[
    0.48858, -1.21584, -0.12274, 0, 216.75, //
    -0.36142, -0.36584, -0.12274, 0, 216.75, //
    -0.36142, -1.21584, 0.72726, 0, 216.75, //
    0, 0, 0, 1, 0, //
  ]);
}
