/// Thrown when a PDF cannot be opened, downloaded, rendered or read.
///
/// Wrong use throws other types: [StateError] after a document is disposed or without a `PdfView`, [RangeError] for a
/// page that does not exist in navigation and bookmarks, and a `FlutterError` for an asset that is not declared.
class PdfException implements Exception {
  /// Creates an exception with a [message].
  const new(this.message);

  /// What went wrong, in English and for developers. It can name a file, so do not show or log it unchecked.
  final String message;

  @override
  String toString() => 'PdfException: $message';
}
