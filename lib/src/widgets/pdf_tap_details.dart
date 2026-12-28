import 'package:flutter/widgets.dart';

/// Where the user tapped a `PdfView`. Passed to `PdfView.onTap`.
@immutable
class PdfTapDetails {
  /// Creates the details of a tap. Useful to call your own `PdfView.onTap` handler in a test.
  const new({required this.localPosition, this.page, this.pagePosition});

  /// Position in logical pixels from the top left corner of the `PdfView`.
  final Offset localPosition;

  /// The zero-based page under the finger, or null when the tap was beside the pages.
  final int? page;

  /// Position on the whole [page], from 0 to 1 with a top left origin, like `PdfHighlight.rects`. Null when [page] is.
  final Offset? pagePosition;

  @override
  String toString() => 'PdfTapDetails(page: $page, pagePosition: $pagePosition, localPosition: $localPosition)';
}
