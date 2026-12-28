import 'package:flutter/foundation.dart';

/// A place in the document: a zero-based [page] and a vertical position on it.
@immutable
class PdfDestination {
  /// Creates a place on [page]. `PdfViewController.goTo` shows it.
  const new({required this.page, this.top = 0});

  /// Zero-based page.
  final int page;

  /// Distance from the top of the page, normalized 0..1. Defaults to 0.
  final double top;

  @override
  bool operator ==(Object other) => other is PdfDestination && other.page == page && other.top == top;

  @override
  int get hashCode => Object.hash(page, top);
}
