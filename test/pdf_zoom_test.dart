import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_zoom.dart';

void main() {
  group('zoomForPinch', () {
    test('doubling the finger distance doubles the zoom', () {
      expect(zoomForPinch(startZoom: 1, startDistance: 100, distance: 200), 2);
    });

    test('zoom never goes below 1 or above the maximum', () {
      expect(zoomForPinch(startZoom: 1, startDistance: 100, distance: 10), 1);
      expect(zoomForPinch(startZoom: 1, startDistance: 10, distance: 1000), pdfMaxZoom);
    });

    test('a zero start distance keeps the current zoom', () {
      expect(zoomForPinch(startZoom: 2, startDistance: 0, distance: 50), 2);
    });
  });

  test('renderZoomFor moves in quarter steps so pages are not re-rendered for every small change', () {
    expect(renderZoomFor(1), 1);
    expect(renderZoomFor(1.01), 1.25);
    expect(renderZoomFor(1.25), 1.25);
    expect(renderZoomFor(3.9), 4);
  });

  test('pixelWidthFor follows the screen density but caps the image size', () {
    expect(pixelWidthFor(const Size(400, 600), 3), 1200);
    final int width = pixelWidthFor(const Size(1600, 2400), 3);
    expect(width * width * 1.5, closeTo(12000000, 20000));
  });

  group('zoomedOffset', () {
    test('keeps the point under the fingers', () {
      // The point at 300 of 400 moves to 600 of 800, and stays 200 from the view edge.
      expect(zoomedOffset(offset: 100, from: 200, to: 200, viewport: 400, oldExtent: 400, newExtent: 800), 400);
      expect(zoomedOffset(offset: 0, from: 300, to: 200, viewport: 400, oldExtent: 400, newExtent: 800), 400);
    });

    test('stays inside the content and is 0 when the content fits', () {
      expect(zoomedOffset(offset: 0, from: 0, to: 50, viewport: 400, oldExtent: 400, newExtent: 800), 0);
      expect(zoomedOffset(offset: 50, from: 200, to: 200, viewport: 400, oldExtent: 800, newExtent: 300), 0);
    });
  });
}
