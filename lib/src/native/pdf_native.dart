import 'dart:io';
import 'dart:typed_data';

import 'package:native_pdf_viewer/src/native/pdf_native_android.dart';
import 'package:native_pdf_viewer/src/native/pdf_native_darwin.dart';
import 'package:native_pdf_viewer/src/native/pdf_native_pdfium.dart';
import 'package:native_pdf_viewer/src/pdf_exception.dart';

/// Open result the native side returns for a password-protected file (any negative id is a failure).
const int pdfPasswordRequired = -2;

/// Open result the native side returns when the given password does not open the file.
const int pdfPasswordWrong = -3;

/// Turns a native open result into a document id, or throws [PdfException] naming [source].
int checkOpened(int id, String source) {
  if (id >= 0) {
    return id;
  }
  if (id == pdfPasswordRequired) {
    throw PdfPasswordException('PDF is password protected: $source', isWrongPassword: false);
  }
  if (id == pdfPasswordWrong) {
    throw PdfPasswordException('Wrong password for PDF: $source', isWrongPassword: true);
  }
  throw PdfException('Cannot open PDF: $source');
}

/// Native PDF operations. Android goes through JNI; iOS, macOS, Windows and Linux through FFI. Tests replace [instance].
abstract interface class PdfNative {
  static PdfNative? _instance;

  /// The platform implementation, created on first use so tests can replace it before it is touched.
  static PdfNative get instance => _instance ??= _platformNative();

  static set instance(PdfNative value) => _instance = value;

  static PdfNative _platformNative() {
    if (Platform.isAndroid) {
      return AndroidPdfNative();
    }
    if (Platform.isIOS || (Platform.isMacOS && DarwinPdfNative.isLinked)) {
      return DarwinPdfNative();
    }
    if ((Platform.isWindows || Platform.isLinux) && PdfiumPdfNative.isBundled) {
      return PdfiumPdfNative(PdfiumPdfNative.bundledLibraryPath);
    }
    throw UnsupportedError(
      'native_pdf_viewer supports Android, iOS, macOS, Windows and Linux only, and not flutter test.',
    );
  }

  /// Returns a document id. Throws `PdfException` when the file cannot be opened and `PdfPasswordException` when
  /// [password] is missing or wrong.
  Future<int> openFile(String path, {String? password});

  /// Returns a document id. Throws `PdfException` when the bytes are not a readable PDF and `PdfPasswordException`
  /// when [password] is missing or wrong.
  Future<int> openBytes(Uint8List bytes, {String? password});

  int pageCount(int docId);

  /// Page width in PDF points.
  double pageWidth(int docId, int page);

  /// Page height in PDF points.
  double pageHeight(int docId, int page);

  /// Encoded image of [page] rendered [width] pixels wide: PNG on Windows and Linux, JPEG elsewhere.
  Future<Uint8List> renderPage(int docId, int page, int width);

  /// JSON `[[char, x0, y0, x1, y1], ...]`, normalized 0..1 with a top-left origin.
  Future<String> textLayer(int docId, int page);

  /// JSON `[{"title", "page", "y", "children"}, ...]`. `page` is -1 for a bookmark without a target; `y` is 0..1.
  Future<String> outline(int docId);

  /// JSON `[[x0, y0, x1, y1, uri, targetPage, targetY], ...]`, normalized like [textLayer]. `uri` is empty for a
  /// link inside the document.
  Future<String> links(int docId, int page);

  void close(int docId);
}
