import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_layout.dart';

/// Pages of 100x200 points; [sizes] replaces the first ones.
PdfPageLayout _layout({
  int pageCount = 10,
  List<Size> sizes = const <Size>[],
  Size viewport = const Size(100, 300),
  Axis axis = Axis.vertical,
  double zoom = 1,
}) => PdfPageLayout(
  pageCount: pageCount,
  pageSize: (int page) => page < sizes.length ? sizes[page] : const Size(100, 200),
  viewport: viewport,
  axis: axis,
  zoom: zoom,
  spacing: 10,
);

void main() {
  test('a vertical list fills the width, a horizontal one shows whole pages', () {
    expect(_layout(viewport: const Size(200, 300)).sizeOf(0), const Size(200, 400));
    expect(_layout(viewport: const Size(200, 300), axis: Axis.horizontal).sizeOf(0), const Size(150, 300));
    expect(_layout(viewport: const Size(200, 300), zoom: 2).sizeOf(0), const Size(400, 800));
  });

  test('a page without a size gets a stand-in', () {
    expect(_layout(sizes: <Size>[Size.zero]).sizeOf(0).height, greaterThan(100));
  });

  test('pages follow each other with a gap', () {
    final PdfPageLayout layout = _layout(sizes: const <Size>[Size(100, 50)]);
    expect(layout.startOf(0), 10);
    expect(layout.startOf(1), 70);
    expect(layout.startOf(2), 280);
  });

  test('pageAt finds the page under an offset', () {
    final PdfPageLayout layout = _layout();
    expect(layout.pageAt(0), 0);
    expect(layout.pageAt(219), 0);
    expect(layout.pageAt(220), 1);
    expect(layout.pageAt(100000), 9);
    expect(layout.pageAt(430), 2);
  });

  test('currentPageAt is the page that fills most of the view', () {
    final PdfPageLayout layout = _layout();
    expect(layout.currentPageAt(0), 0);
    expect(layout.currentPageAt(100), 1);
    expect(layout.currentPageAt(210), 1);
  });

  test('clampOffset stops at the end of the last page', () {
    final PdfPageLayout layout = _layout(pageCount: 2);
    expect(layout.clampOffset(-5), 0);
    expect(layout.clampOffset(50), 50);
    expect(layout.clampOffset(1000), 10 + 2 * 210 - 300);
    expect(_layout(pageCount: 1).clampOffset(1000), 0);
    expect(_layout(pageCount: 0).clampOffset(1000), 0);
  });

  test('offsetFrom keeps the point under the fingers when the zoom changes', () {
    final PdfPageLayout old = _layout();
    final PdfPageLayout zoomed = _layout(zoom: 2);
    // 100 px below the top of the view is the middle of page 1 (starts at 220, 200 long).
    final double offset = zoomed.offsetFrom(old, 220, from: 100, to: 100);
    expect(offset + 100, zoomed.startOf(1) + 200);
  });
}
