import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:native_pdf_viewer/src/native/pdf_native.dart';

/// A valid 1x1 PNG, for tests that need a rendered page.
final Uint8List onePixelImage = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// In-memory [PdfNative] for tests. Pages are letter size. Without an [image], rendering never completes, so widgets
/// stay in their loading state and tests can check layout without decoding images.
class FakePdfNative implements PdfNative {
  const new({this.pages = 2, this.layerJson = '[]', this.linksJson = '[]', this.outlineJson = '[]', this.image});

  final int pages;

  final Uint8List? image;

  /// Text layer and links returned for every page.
  final String layerJson;
  final String linksJson;
  final String outlineJson;

  @override
  Future<int> openFile(String path) async => 1;

  @override
  Future<int> openBytes(Uint8List bytes) async => 1;

  @override
  int pageCount(int docId) => pages;

  @override
  double pageWidth(int docId, int page) => 612;

  @override
  double pageHeight(int docId, int page) => 792;

  @override
  Future<Uint8List> renderPage(int docId, int page, int width) {
    final Uint8List? image = this.image;
    return image == null ? Completer<Uint8List>().future : Future<Uint8List>.value(image);
  }

  @override
  Future<String> textLayer(int docId, int page) async => layerJson;

  @override
  Future<String> outline(int docId) async => outlineJson;

  @override
  Future<String> links(int docId, int page) async => linksJson;

  @override
  void close(int docId) {}
}
