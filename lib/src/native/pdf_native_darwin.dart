import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:native_pdf_viewer/src/bindings/pdf_viewer_darwin.g.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/pdf_exception.dart';
import 'package:objective_c/objective_c.dart';

/// [PdfNative] over FFI: Dart calls the Swift `PdfViewerApi` through the Objective-C runtime.
class DarwinPdfNative implements PdfNative {
  /// False in a process without the plugin, like `flutter test` on a Mac.
  static bool get isLinked {
    final Pointer<Void> Function(Pointer<Utf8>) getClass = DynamicLibrary.process()
        .lookupFunction<Pointer<Void> Function(Pointer<Utf8>), Pointer<Void> Function(Pointer<Utf8>)>('objc_getClass');
    return using((Arena arena) => getClass('PdfViewerApi'.toNativeUtf8(allocator: arena)) != nullptr);
  }

  @override
  Future<int> openFile(String path, {String? password}) async {
    final Completer<int> completer = Completer<int>();
    PdfViewerApi.openFile(
      path.toNSString(),
      password: password?.toNSString(),
      completion: ObjCBlock_ffiVoid_Int32.listener(completer.complete),
    );
    return checkOpened(await completer.future, path);
  }

  @override
  Future<int> openBytes(Uint8List bytes, {String? password}) async {
    final Completer<int> completer = Completer<int>();
    PdfViewerApi.openBytes(
      bytes.toNSData(),
      password: password?.toNSString(),
      completion: ObjCBlock_ffiVoid_Int32.listener(completer.complete),
    );
    return checkOpened(await completer.future, 'bytes');
  }

  @override
  int pageCount(int docId) => PdfViewerApi.pageCount(docId);

  @override
  double pageWidth(int docId, int page) => PdfViewerApi.pageWidth(docId, page: page);

  @override
  double pageHeight(int docId, int page) => PdfViewerApi.pageHeight(docId, page: page);

  @override
  Future<Uint8List> renderPage(int docId, int page, int width) {
    final Completer<Uint8List> completer = Completer<Uint8List>();
    PdfViewerApi.renderPage(
      docId,
      page: page,
      width: width,
      completion: ObjCBlock_ffiVoid_NSData_NSString.listener((NSData? data, NSString? error) {
        if (data != null) {
          completer.complete(data.toList());
        } else {
          completer.completeError(PdfException(error?.toDartString() ?? 'Render failed'));
        }
      }),
    );
    return completer.future;
  }

  @override
  Future<String> textLayer(int docId, int page) => _json(
    'Text extraction failed',
    (completion) => PdfViewerApi.textLayer(docId, page: page, completion: completion),
  );

  @override
  Future<String> outline(int docId) =>
      _json('Reading the outline failed', (completion) => PdfViewerApi.outline(docId, completion: completion));

  @override
  Future<String> links(int docId, int page) =>
      _json('Reading links failed', (completion) => PdfViewerApi.links(docId, page: page, completion: completion));

  /// Runs a native read that answers with JSON. [failure] is the message when the native side gives none.
  static Future<String> _json(
    String failure,
    void Function(ObjCBlock<Void Function(NSString?, NSString?)> completion) call,
  ) {
    final Completer<String> completer = Completer<String>();
    call(
      ObjCBlock_ffiVoid_NSString_NSString.listener((NSString? json, NSString? error) {
        if (json != null) {
          completer.complete(json.toDartString());
        } else {
          completer.completeError(PdfException(error?.toDartString() ?? failure));
        }
      }),
    );
    return completer.future;
  }

  @override
  void close(int docId) => PdfViewerApi.close(docId);
}
