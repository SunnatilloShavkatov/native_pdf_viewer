import 'package:material_ui/material_ui.dart';

/// Colors of the reader. The PDF is always rendered on white paper; [filter] recolors it on screen.
enum ReaderTheme {
  light('Light', Icons.light_mode_outlined, Brightness.light, <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0, //
    0, 0, 1, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),

  /// Warm paper: every color is multiplied by the paper color.
  sepia('Sepia', Icons.local_cafe_outlined, Brightness.light, <double>[
    0.96, 0, 0, 0, 0, //
    0, 0.91, 0, 0, 0, //
    0, 0, 0.82, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),

  /// Flips the lightness and keeps the hue, so highlights stay recognizable. White on black is softened: the paper
  /// becomes a dark grey and the text a light grey.
  night('Night', Icons.dark_mode_outlined, Brightness.dark, <double>[
    0.4483, -1.1157, -0.1126, 0, 216.75, //
    -0.3317, -0.3357, -0.1126, 0, 216.75, //
    -0.3317, -1.1157, 0.6674, 0, 216.75, //
    0, 0, 0, 1, 0, //
  ]);

  new(this.label, this.icon, this.brightness, this._matrix);

  final String label;
  final IconData icon;
  final Brightness brightness;
  final List<double> _matrix;

  ColorFilter get filter => ColorFilter.matrix(_matrix);

  /// Theme of the bars and sheets around the page.
  ThemeData get themeData => brightness == Brightness.dark ? _dark : _light;

  static final ThemeData _light = ThemeData(colorSchemeSeed: Colors.indigo);
  static final ThemeData _dark = ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark);
}
