import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/native/pdfium_worker.dart';
import 'package:native_pdf_viewer/src/pdf_exception.dart';

/// [PdfNative] for Windows and Linux: PDFium over FFI, in one background isolate.
class PdfiumPdfNative implements PdfNative {
  /// Uses the PDFium library at [_libraryPath], which must be absolute.
  new(this._libraryPath);

  /// Where the build puts PDFium: beside the executable on Windows, and in `lib/` on Linux. A full path, so that the
  /// system never searches other directories for the library.
  static String get bundledLibraryPath {
    final String directory = File(Platform.resolvedExecutable).parent.path;
    return Platform.isWindows ? '$directory\\pdfium.dll' : '$directory/lib/libpdfium.so';
  }

  /// False in a process without the plugin, like `flutter test`.
  static bool get isBundled => File(bundledLibraryPath).existsSync();

  final String _libraryPath;
  final Map<int, Float64List> _sizes = <int, Float64List>{};
  late final Future<SendPort> _worker = _start(_libraryPath);

  @override
  Future<int> openFile(String path, {String? password}) async =>
      _register(await _run((PdfiumWorker worker) => worker.openFile(path, password)), path);

  @override
  Future<int> openBytes(Uint8List bytes, {String? password}) async {
    final int length = bytes.length;
    // The worker frees it, also when opening fails.
    final Pointer<Uint8> data = malloc<Uint8>(length == 0 ? 1 : length);
    data.asTypedList(length).setAll(0, bytes);
    return _register(await _openData(data.address, length, password), 'bytes');
  }

  /// Apart from [openBytes], so that the job does not send a copy of the bytes along.
  Future<PdfiumOpened> _openData(int address, int length, String? password) =>
      _run((PdfiumWorker worker) => worker.openBytes(address, length, password));

  int _register(PdfiumOpened opened, String source) {
    final int id = checkOpened(opened.id, source);
    _sizes[id] = opened.sizes;
    return id;
  }

  @override
  int pageCount(int docId) => (_sizes[docId]?.length ?? 0) ~/ 2;

  @override
  double pageWidth(int docId, int page) => _side(docId, page, 0);

  @override
  double pageHeight(int docId, int page) => _side(docId, page, 1);

  double _side(int docId, int page, int side) =>
      page < 0 || page >= pageCount(docId) ? 0 : _sizes[docId]![page * 2 + side];

  @override
  Future<Uint8List> renderPage(int docId, int page, int width) =>
      _run((PdfiumWorker worker) => worker.renderPage(docId, page, width));

  @override
  Future<String> textLayer(int docId, int page) => _run((PdfiumWorker worker) => worker.textLayer(docId, page));

  @override
  Future<String> outline(int docId) => _run((PdfiumWorker worker) => worker.outline(docId));

  @override
  Future<String> links(int docId, int page) => _run((PdfiumWorker worker) => worker.links(docId, page));

  @override
  void close(int docId) {
    if (_sizes.remove(docId) != null) {
      unawaited(_run((PdfiumWorker worker) => worker.close(docId)));
    }
  }

  /// Runs [job] in the worker isolate, after the jobs before it. [job] is sent there, so it may only capture plain
  /// values.
  Future<T> _run<T>(T Function(PdfiumWorker worker) job) async => _send(await _worker, job);

  static Future<T> _send<T>(SendPort worker, T Function(PdfiumWorker worker) job) async {
    final ReceivePort answer = ReceivePort();
    worker.send((job, answer.sendPort));
    final (Object? value, String? error) = await answer.first as (Object?, String?);
    if (error != null) {
      throw PdfException(error);
    }
    return value as T;
  }

  static Future<SendPort> _start(String libraryPath) async {
    final ReceivePort ready = ReceivePort();
    await Isolate.spawn(_work, (libraryPath, ready.sendPort), debugName: 'native_pdf_viewer');
    return await ready.first as SendPort;
  }

  static void _work((String, SendPort) start) {
    final (String libraryPath, SendPort ready) = start;
    final ReceivePort jobs = ReceivePort();
    PdfiumWorker? worker;
    jobs.listen((Object? message) {
      final (Object? Function(PdfiumWorker) job, SendPort answer) =
          message! as (Object? Function(PdfiumWorker), SendPort);
      try {
        final PdfiumWorker running = worker ??= PdfiumWorker(DynamicLibrary.open(libraryPath));
        answer.send((job(running), null));
      } on PdfException catch (error) {
        answer.send((null, error.message));
      } on Object catch (error) {
        answer.send((null, 'PDFium failed: $error'));
      }
    });
    ready.send(jobs.sendPort);
  }
}
