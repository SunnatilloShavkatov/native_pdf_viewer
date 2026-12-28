import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';

/// Builds [page] at [size] logical pixels. [zoom] is the zoom that [size] includes.
typedef PdfPageBuilder = Widget Function(BuildContext context, int page, Size size, double zoom);

/// A point of the shown part of a page (0..1).
typedef PdfAnchor = ({int page, Offset point});

/// Base of the page arrangements a `PdfView` can show. The state owns the live zoom and scroll position; the
/// `initial` values matter only when it is created.
abstract class PdfPages extends StatefulWidget {
  const new({
    super.key,
    required this.document,
    required this.pageSize,
    required this.viewport,
    required this.axis,
    required this.spacing,
    required this.initialPage,
    required this.initialZoom,
    required this.scrollEnabled,
    required this.pageBuilder,
    required this.onMoved,
    this.initialAnchor,
  });

  final PdfDocument document;

  /// Size of the shown part of a page, in PDF points.
  final Size Function(int page) pageSize;
  final Size viewport;
  final Axis axis;
  final double spacing;
  final int initialPage;

  /// Place at the top left of the view at first. Null shows the start of [initialPage].
  final PdfAnchor? initialAnchor;
  final double initialZoom;

  /// False while two fingers zoom, so the list does not scroll at the same time.
  final bool scrollEnabled;
  final PdfPageBuilder pageBuilder;

  /// Reports the current page and how far the document is scrolled (0..1).
  final void Function(int page, double progress) onMoved;

  /// Null keeps the platform's scroll physics.
  ScrollPhysics? get physics => scrollEnabled ? null : const NeverScrollableScrollPhysics();
}

abstract class PdfPagesState<T extends PdfPages> extends State<T> {
  /// Changes the zoom so that the content under [from] ends up under [to] (view coordinates).
  void setZoom(double zoom, {required Offset from, required Offset to});

  /// See `PdfViewport.reveal`.
  void reveal(int page, {double? x, double y = 0, double alignment = 0, bool animate = false});

  /// The current page and the place at the top left of the view, for an arrangement that replaces this one. While the
  /// view is moving on request, where it moves to.
  ({int page, PdfAnchor anchor}) get position;

  /// Turns [delta] pages from [page], or from the page the view is moving to. Returns false when there is none.
  bool turn(int page, int delta, {required bool animate}) {
    final int target = page + delta;
    if (target < 0 || target >= widget.document.pageCount) {
      return false;
    }
    reveal(target, animate: animate);
    return true;
  }

  /// Scrolls by [delta] logical pixels along one axis, as far as the pages reach. Returns false when a key for that
  /// direction should turn the page instead.
  bool scrollBy(Offset delta, {required bool animate});

  /// True while the pages move, by the user or on request.
  bool get isScrolling;

  /// Pages that are shown together with [page], in reading order.
  List<int> pagesWith(int page) => <int>[page];

  /// Scrolls to a share of the document (0..1).
  void scrollTo(double progress);

  static const Duration animationDuration = Duration(milliseconds: 250);
  static const Curve animationCurve = Curves.easeInOut;
}

/// Scrolls [controller] by [delta] as far as its content reaches. Returns false when it is already at that end.
bool scrollPdfBy(ScrollController controller, double delta, {required bool animate}) {
  final ScrollPosition position = controller.position;
  final double target = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
  if ((target - position.pixels).abs() < 0.5) {
    return false;
  }
  unawaited(movePdfScroll(controller, target, animate: animate));
  return true;
}

/// Moves [controller] to [offset], animated or at once. Completes when it stops, also when the user stops it.
Future<void> movePdfScroll(ScrollController controller, double offset, {required bool animate}) async {
  if (animate) {
    await controller.animateTo(offset, duration: PdfPagesState.animationDuration, curve: PdfPagesState.animationCurve);
  } else {
    controller.jumpTo(offset);
  }
}
