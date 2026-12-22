/// Thrown when a native PDF operation fails (unreadable file, page out of range, encoder error).
class PdfException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'PdfException: $message';
}

/// Thrown when a PDF needs a password, or the given one does not open it. Ask the user and open the document again.
class PdfPasswordException extends PdfException {
  const new(super.message, {required this.isWrongPassword});

  /// False when no password was given, true when the given one is wrong.
  final bool isWrongPassword;

  @override
  String toString() => 'PdfPasswordException: $message';
}
