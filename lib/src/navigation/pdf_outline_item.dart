import 'dart:convert';

import 'package:native_pdf_viewer/src/navigation/pdf_destination.dart';

/// One bookmark of the document outline (table of contents).
class PdfOutlineItem {
  const new({required this.title, this.destination, this.children = const <PdfOutlineItem>[]});

  factory _fromJson(Map<String, Object?> json) {
    final int page = json['page']! as int;
    return PdfOutlineItem(
      title: json['title']! as String,
      destination: page < 0 ? null : PdfDestination(page: page, top: (json['y']! as num).toDouble()),
      children: _parseAll(json['children']! as List<dynamic>),
    );
  }

  /// Parses the JSON array the native side returns.
  static List<PdfOutlineItem> listFromJson(String json) => _parseAll(jsonDecode(json) as List<dynamic>);

  static List<PdfOutlineItem> _parseAll(List<dynamic> items) => List<PdfOutlineItem>.unmodifiable(<PdfOutlineItem>[
    for (final dynamic item in items) PdfOutlineItem._fromJson(item as Map<String, Object?>),
  ]);

  final String title;

  /// Null when the bookmark only groups its [children] or points outside the document.
  final PdfDestination? destination;
  final List<PdfOutlineItem> children;
}
