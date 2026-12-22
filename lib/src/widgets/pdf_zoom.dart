import 'dart:math';
import 'dart:ui';

/// Smallest zoom: the page fits the view.
const double pdfMinZoom = 1;

/// Largest zoom a pinch can reach by default.
const double pdfMaxZoom = 4;

/// Zoom after a pinch: scales [startZoom] by how far the fingers moved apart, clamped to the zoom range.
double zoomForPinch({
  required double startZoom,
  required double startDistance,
  required double distance,
  double maxZoom = pdfMaxZoom,
}) {
  if (startDistance <= 0) {
    return startZoom;
  }
  return (startZoom * distance / startDistance).clamp(pdfMinZoom, maxZoom);
}

/// Zoom to render pages at for [zoom], rounded up to quarter steps so that small changes reuse the rendered image.
double renderZoomFor(double zoom) => (zoom * 4).ceilToDouble() / 4;

/// Largest page image: 12 megapixels take 48 MB decoded. A deeply zoomed page gets a little softer instead of
/// running the app out of memory.
const double _maxPagePixels = 12000000;

/// Width in pixels to render a page shown at [size] logical pixels.
int pixelWidthFor(Size size, double devicePixelRatio) {
  final Size pixels = size * devicePixelRatio;
  final double shrink = min(1, sqrt(_maxPagePixels / (pixels.width * pixels.height)));
  return max(1, (pixels.width * shrink).round());
}

/// Scroll offset on one axis after its content grew from [oldExtent] to [newExtent], so that the point under [from]
/// ends up under [to]. Content smaller than the [viewport] is centered.
double zoomedOffset({
  required double offset,
  required double from,
  required double to,
  required double viewport,
  required double oldExtent,
  required double newExtent,
}) {
  double inset(double extent) => max(0, (viewport - extent) / 2);
  final double fraction = (offset + from - inset(oldExtent)) / oldExtent;
  return (fraction * newExtent + inset(newExtent) - to).clamp(0, max(0, newExtent - viewport));
}
