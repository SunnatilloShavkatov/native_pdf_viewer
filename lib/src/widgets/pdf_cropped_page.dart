import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/util/pdf_crop.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_layout.dart';

/// Builds a whole page at [size] and calls [onImage] with every image it shows.
typedef PdfFullPageBuilder = Widget Function(Size size, ValueChanged<Uint8List> onImage);

/// Shows a page without its margins: the whole page, larger than [size], behind a window of [size]. The page keeps
/// its own coordinates, so text, links and highlights need no conversion.
class PdfCroppedPage extends StatefulWidget {
  const new({
    super.key,
    required this.document,
    required this.page,
    required this.size,
    required this.crop,
    required this.builder,
  });

  final PdfDocument document;
  final int page;
  final Size size;

  /// Part of the page shown on most pages of the document.
  final Rect crop;
  final PdfFullPageBuilder builder;

  @override
  State<PdfCroppedPage> createState() => _PdfCroppedPageState();
}

class _PdfCroppedPageState extends State<PdfCroppedPage> {
  /// What the last build showed.
  Rect _shown = pdfFullPage;

  Rect get _part => widget.document.shownPartOf(widget.page, widget.crop);

  /// A page with something in its margins shows more than the others. It is known once the page is rendered.
  Future<void> _onImage(Uint8List image) async {
    await widget.document.measureInk(widget.page, image);
    if (mounted && _part != _shown) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    _shown = _part;
    final Rect place = placePage(
      page: pageSizeOrDefault(widget.document.pageSize(widget.page)),
      slot: widget.size,
      shown: _shown,
    );
    return SizedBox.fromSize(
      size: widget.size,
      child: Stack(
        children: <Widget>[
          Positioned.fromRect(
            rect: place,
            child: widget.builder(place.size, (Uint8List image) => unawaited(_onImage(image))),
          ),
        ],
      ),
    );
  }
}
