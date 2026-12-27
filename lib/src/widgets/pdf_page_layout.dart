import 'dart:math';

import 'package:flutter/painting.dart';

/// Letter size stands in for a page without a size.
Size pageSizeOrDefault(Size page) => page.isEmpty ? const Size(612, 792) : page;

/// Size at which a page of [page] points fits into [viewport].
Size fitPage(Size page, Size viewport) {
  final Size size = pageSizeOrDefault(page);
  return size * min(viewport.width / size.width, viewport.height / size.height);
}

/// Positions of all pages in one scrolling list. Page sizes are read only as far as a question needs them, because
/// the native side opens every page to measure it.
class PdfPageLayout {
  new({
    required this.pageCount,
    required this.pageSize,
    required this.viewport,
    required this.axis,
    required this.zoom,
    required this.spacing,
  });

  final int pageCount;

  /// Page size in PDF points.
  final Size Function(int page) pageSize;
  final Size viewport;
  final Axis axis;
  final double zoom;

  /// Gap before the first page and after every page.
  final double spacing;

  /// Leading edges of the pages measured so far.
  late final List<double> _starts = <double>[spacing];

  double get _viewExtent => _main(viewport);

  double _main(Size size) => axis == Axis.vertical ? size.height : size.width;

  /// Displayed page size. A vertical list fills the view width, a horizontal one shows whole pages.
  Size sizeOf(int page) {
    final Size bounds = axis == Axis.vertical ? Size(viewport.width, double.infinity) : viewport;
    return fitPage(pageSize(page), bounds) * zoom;
  }

  /// Length of [page] along the list, with the gap after it.
  double extentOf(int page) => _main(sizeOf(page)) + spacing;

  /// Offset of the leading edge of [page].
  double startOf(int page) {
    while (_starts.length <= page) {
      _starts.add(_starts.last + extentOf(_starts.length - 1));
    }
    return _starts[page];
  }

  /// Page at [offset]. The gap after a page belongs to it.
  int pageAt(double offset) {
    while (_starts.length < pageCount && _starts.last <= offset) {
      startOf(_starts.length);
    }
    int low = 0;
    int high = _starts.length - 1;
    while (low < high) {
      final int middle = (low + high + 1) ~/ 2;
      if (_starts[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// The page the user looks at when the list is scrolled to [offset]: the first of the most visible ones.
  int currentPageAt(double offset) {
    final double end = offset + _viewExtent;
    int best = pageAt(offset);
    double bestShare = 0;
    for (int page = best; page < pageCount && startOf(page) < end; page++) {
      final double length = _main(sizeOf(page));
      final double visible = min(startOf(page) + length, end) - max(startOf(page), offset);
      final double share = visible / min(length, _viewExtent);
      if (share > bestShare + 0.001) {
        best = page;
        bestShare = share;
      }
    }
    return best;
  }

  /// [offset] limited to what the list can scroll to.
  double clampOffset(double offset) {
    if (offset <= 0 || pageCount == 0) {
      return 0;
    }
    final int last = pageCount - 1;
    if (pageAt(offset + _viewExtent) < last) {
      return offset;
    }
    return min(offset, max(0, startOf(last) + extentOf(last) - _viewExtent));
  }

  /// Offset in this layout that shows under [to] what [old] shows under [from] when scrolled to [offset].
  double offsetFrom(PdfPageLayout old, double offset, {double from = 0, double to = 0}) {
    if (pageCount == 0) {
      return 0;
    }
    final int page = old.pageAt(offset + from);
    final double fraction = (offset + from - old.startOf(page)) / _main(old.sizeOf(page));
    return clampOffset(startOf(page) + fraction * _main(sizeOf(page)) - to);
  }
}
