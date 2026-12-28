import 'dart:convert';
import 'dart:ui';

import 'package:native_pdf_viewer/src/navigation/pdf_destination.dart';

/// A tappable link area on a page. It has either a [uri] or a [destination] inside the document.
class PdfLink {
  /// Creates a link area. `PdfDocument.links` returns the ones of a page.
  const new({required this.rect, this.uri, this.destination});

  /// Schemes a tap may report. A PDF is untrusted input: `javascript:`, `file:`, `intent:` and app schemes are dropped.
  static const Set<String> safeSchemes = <String>{'https', 'http', 'mailto', 'tel'};

  /// Parses the JSON array the native side returns. Links with an unsafe or unreadable URI are left out.
  static List<PdfLink> listFromJson(String json) => List<PdfLink>.unmodifiable(<PdfLink>[
    for (final dynamic item in jsonDecode(json) as List<dynamic>) ?_parse(item as List<dynamic>),
  ]);

  static PdfLink? _parse(List<dynamic> item) {
    double number(int index) => (item[index] as num).toDouble();

    final Rect rect = Rect.fromLTRB(number(0), number(1), number(2), number(3));
    final String rawUri = item[4] as String;
    if (rawUri.isEmpty) {
      return PdfLink(
        rect: rect,
        destination: PdfDestination(page: item[5] as int, top: number(6)),
      );
    }
    final Uri? uri = Uri.tryParse(rawUri);
    return uri != null && safeSchemes.contains(uri.scheme) ? PdfLink(rect: rect, uri: uri) : null;
  }

  /// Area on the page, normalized 0..1 with a top-left origin.
  final Rect rect;

  /// Web, mail or phone address with one of the [safeSchemes], or null for a link inside the document. It comes from the
  /// PDF, so ask the user before opening it.
  final Uri? uri;

  /// Target inside the document, or null for a link with a [uri].
  final PdfDestination? destination;
}
