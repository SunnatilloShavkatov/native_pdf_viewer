/// What `PdfViewController` can ask the attached `PdfView` to do.
abstract interface class PdfViewport {
  /// Scrolls so that the point ([x], [y]) of [page] (normalized 0..1) sits at [alignment] of the view, where 0 is the
  /// leading edge and 0.5 the middle. A null [x] keeps the sideways position of a zoomed page.
  void reveal(int page, {double? x, double y = 0, double alignment = 0, bool animate = false});

  /// Turns [delta] pages, or spreads when two pages are side by side. Returns false when there is none.
  bool turn(int delta, {required bool animate});

  /// Pages that are shown together with [page], in reading order.
  List<int> pagesWith(int page);

  /// Zooms around the middle of the view. Values outside the allowed range are clamped.
  void zoomTo(double zoom);
}
