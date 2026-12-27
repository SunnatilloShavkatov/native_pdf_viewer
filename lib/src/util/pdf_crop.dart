import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// A whole page in normalized coordinates (0..1, top-left origin).
const Rect pdfFullPage = Rect.fromLTRB(0, 0, 1, 1);

/// Width in pixels at which a page is searched for its margins: enough to see a line of text.
const int inkImageWidth = 240;

/// Difference (0..255) from the paper in one color channel that counts as ink. JPEG noise stays below it.
const int _inkContrast = 32;

/// White space kept around the text, as a share of the page.
const double _breathingSpace = 0.015;

/// Cropping never shows less than this share of the page width and height.
const double _minShown = 0.5;

/// Normalized box of everything on an encoded page image that is not paper. Null for an empty page.
Future<Rect?> findInk(Uint8List encoded) async {
  final ui.Codec codec = await ui.instantiateImageCodec(encoded, targetWidth: inkImageWidth, allowUpscaling: false);
  try {
    final ui.Image image = (await codec.getNextFrame()).image;
    try {
      final ByteData? pixels = await image.toByteData();
      return pixels == null ? null : inkBounds(pixels, image.width, image.height);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Same as [findInk] for decoded RGBA [pixels]. The corners of the page tell the color of the paper.
Rect? inkBounds(ByteData pixels, int width, int height) {
  int brightness(int at) => pixels.getUint8(at) * 54 + pixels.getUint8(at + 1) * 183 + pixels.getUint8(at + 2) * 19;

  // One corner may be dark, for example the shadow of a scan, so the paper is not the extreme one.
  final List<int> corners = <int>[0, (width - 1) * 4, (height - 1) * width * 4, (height * width - 1) * 4]
    ..sort((int a, int b) => brightness(a).compareTo(brightness(b)));
  final int red = pixels.getUint8(corners[2]);
  final int green = pixels.getUint8(corners[2] + 1);
  final int blue = pixels.getUint8(corners[2] + 2);

  // Channels are compared one by one: yellow on white is almost as bright as the paper.
  bool isInk(int at) =>
      (pixels.getUint8(at) - red).abs() > _inkContrast ||
      (pixels.getUint8(at + 1) - green).abs() > _inkContrast ||
      (pixels.getUint8(at + 2) - blue).abs() > _inkContrast;

  int left = width;
  int right = -1;
  int top = height;
  int bottom = -1;
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      if (isInk((y * width + x) * 4)) {
        left = min(left, x);
        right = max(right, x);
        top = min(top, y);
        bottom = y;
      }
    }
  }
  return right < 0 ? null : Rect.fromLTRB(left / width, top / height, (right + 1) / width, (bottom + 1) / height);
}

/// Pages to look at to find the margins of a document: up to four pairs of a left and a right page, spread over it.
List<int> cropSamplePages(int pageCount) {
  const int pairs = 4;
  return pageCount <= pairs * 2
      ? <int>[for (int page = 0; page < pageCount; page++) page]
      : <int>[
          for (int pair = 0; pair < pairs; pair++)
            for (final int side in const <int>[0, 1]) pair * (pageCount - 2) ~/ (pairs - 1) ~/ 2 * 2 + side,
        ];
}

/// The part of the page to show for pages with these [inks]. Follows the usual page, so a cover without margins does
/// not switch cropping off. [pdfFullPage] when there is nothing worth cropping.
Rect commonCrop(List<Rect> inks) {
  if (inks.isEmpty) {
    return pdfFullPage;
  }
  // Left and right pages have mirrored margins, so take the outer edge that a quarter of the pages reach.
  double edge(double Function(Rect ink) of, {required bool smallest}) {
    final List<double> edges = <double>[for (final Rect ink in inks) of(ink)]..sort();
    final int skipped = (edges.length - 1) ~/ 4;
    return smallest ? edges[skipped] : edges[edges.length - 1 - skipped];
  }

  final (double left, double right) = _widen(
    edge((Rect ink) => ink.left, smallest: true),
    edge((Rect ink) => ink.right, smallest: false),
  );
  final (double top, double bottom) = _widen(
    edge((Rect ink) => ink.top, smallest: true),
    edge((Rect ink) => ink.bottom, smallest: false),
  );
  final Rect crop = Rect.fromLTRB(left, top, right, bottom);
  return crop.width > 0.97 && crop.height > 0.97 ? pdfFullPage : crop;
}

/// Adds the breathing space, and more when less than [_minShown] would be left. What does not fit on one side goes to
/// the other.
(double, double) _widen(double start, double end) {
  final double missing = max(0, _minShown - (end - start)) / 2;
  final double from = max(0, start - max(_breathingSpace, missing));
  final double to = min(1, end + max(_breathingSpace, missing));
  return (min(from, max(0, to - _minShown)), max(to, min(1, from + _minShown)));
}

/// The part of one page to show: [crop], or more when the [ink] of this page reaches outside. Nothing is cut off.
Rect shownPart(Rect crop, Rect? ink) => ink == null || crop.expandToInclude(ink) == crop
    ? crop
    : crop.expandToInclude(ink.inflate(_breathingSpace)).intersect(pdfFullPage);

/// Where to put a whole [page] so that its part [shown] fills [slot] as far as its shape allows.
Rect placePage({required Size page, required Size slot, required Rect shown}) {
  final double scale = min(slot.width / (page.width * shown.width), slot.height / (page.height * shown.height));
  final Size size = page * scale;
  return (slot.center(Offset.zero) - Offset(shown.center.dx * size.width, shown.center.dy * size.height)) & size;
}
