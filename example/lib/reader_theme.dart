import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

/// Colors of the reader: the pages and the bars around them.
enum ReaderTheme {
  light('Light', Brightness.light, PdfPageTheme.light, Color(0xFFE0E0E0)),
  sepia('Sepia', Brightness.light, PdfPageTheme.sepia, Color(0xFFD7CCB8)),
  night('Night', Brightness.dark, PdfPageTheme.night, Color(0xFF2A2A2A)),
  black('Black', Brightness.dark, PdfPageTheme.black, Color(0xFF000000));

  new(this.label, this.brightness, this.pageTheme, this.margin);

  final String label;
  final Brightness brightness;
  final PdfPageTheme pageTheme;

  /// Fills the safe area around the viewer. Same as the viewer's background after [pageTheme] recolors it.
  final Color margin;

  /// Theme of the bars and sheets around the page.
  ThemeData get themeData => brightness == Brightness.dark ? _dark : _light;

  static final ThemeData _light = ThemeData(colorSchemeSeed: Colors.indigo);
  static final ThemeData _dark = ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark);
}
