import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';

/// Builds [page] at [size] logical pixels. [zoom] is the zoom that [size] includes.
typedef PdfPageBuilder = Widget Function(BuildContext context, int page, Size size, double zoom);

/// Base of the page arrangements a `PdfView` can show. The state owns the live zoom and scroll position; the
/// `initial` values matter only when it is created.
abstract class PdfPages extends StatefulWidget {
  const new({
    super.key,
    required this.document,
    required this.viewport,
    required this.axis,
    required this.spacing,
    required this.initialPage,
    required this.initialZoom,
    required this.scrollEnabled,
    required this.pageBuilder,
    required this.onMoved,
  });

  final PdfDocument document;
  final Size viewport;
  final Axis axis;
  final double spacing;
  final int initialPage;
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

  /// Scrolls to a share of the document (0..1).
  void scrollTo(double progress);

  static const Duration animationDuration = Duration(milliseconds: 250);
  static const Curve animationCurve = Curves.easeInOut;
}

/// Moves [controller] to [offset], animated or at once.
void movePdfScroll(ScrollController controller, double offset, {required bool animate}) {
  if (animate) {
    controller
        .animateTo(offset, duration: PdfPagesState.animationDuration, curve: PdfPagesState.animationCurve)
        .ignore();
  } else {
    controller.jumpTo(offset);
  }
}
