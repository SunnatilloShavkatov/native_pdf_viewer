/// Thrown when a native PDF operation fails (unreadable file, page out of range, encoder error).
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
