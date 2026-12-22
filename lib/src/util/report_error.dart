import 'package:flutter/foundation.dart';

/// Reports a failure the viewer recovers from, so it is visible without breaking the UI.
void reportPdfError(Object error, StackTrace stack, String context) {
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'native_pdf_viewer',
      context: ErrorDescription(context),
    ),
  );
}
