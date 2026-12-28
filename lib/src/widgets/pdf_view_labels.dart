import 'package:flutter/foundation.dart';

/// Texts of the `PdfView` toolbars: shown as tooltips and read by screen readers. English by default.
///
/// ```dart
/// PdfView(
///   document: document,
///   labels: const PdfViewLabels(copy: 'Nusxalash', highlight: 'Belgilash'),
/// )
/// ```
@immutable
class PdfViewLabels {
  /// Creates the texts. A text that is not given stays English.
  const new({
    this.copy = 'Copy',
    this.highlight = 'Highlight',
    this.selectAll = 'Select all',
    this.clear = 'Clear',
    this.deleteHighlight = 'Delete highlight',
    this.close = 'Close',
  });

  /// Copies the selected text. Defaults to `Copy`.
  final String copy;

  /// Highlights the selected text. Defaults to `Highlight`.
  final String highlight;

  /// Selects all text of the page. Defaults to `Select all`.
  final String selectAll;

  /// Clears the selection. Defaults to `Clear`.
  final String clear;

  /// Deletes the tapped highlight. Defaults to `Delete highlight`.
  final String deleteHighlight;

  /// Closes the toolbar of the tapped highlight. Defaults to `Close`.
  final String close;
}
