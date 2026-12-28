/// Thrown when a PDF cannot be opened, downloaded, rendered or read. Catch [PdfPasswordException] before it.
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

/// Thrown when a PDF needs a password, or the given one does not open it. Ask the user and open the document again.
class PdfPasswordException extends PdfException {
  /// Creates an exception for a missing or wrong password.
  const new(super.message, {required this.isWrongPassword});

  /// False when no password was given, true when the given one is wrong.
  final bool isWrongPassword;

  @override
  String toString() => 'PdfPasswordException: $message';
}
