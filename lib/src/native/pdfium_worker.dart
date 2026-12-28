import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/native/pdfium_bindings.dart';
import 'package:native_pdf_viewer/src/pdf_exception.dart';
import 'package:native_pdf_viewer/src/util/png_encoder.dart';

/// What opening a document answers: its id, or a negative open result, and the displayed sizes of its pages in points
/// as width and height pairs.
typedef PdfiumOpened = ({int id, Float64List sizes});

/// Everything that touches PDFium. It lives in one isolate, because PDFium is not thread safe.
class PdfiumWorker {
  new(DynamicLibrary library) : _pdfium = PdfiumBindings(library) {
    _pdfium
      ..initLibrary()
      // Finds the function now. On Windows looking it up resets the error that it returns, so when the first document
      // needs a password that would be reported as a broken file.
      ..getLastError();
  }

  final PdfiumBindings _pdfium;
  final Map<int, _Document> _documents = <int, _Document>{};
  int _nextId = 1;

  // Limits for the bookmark tree of an untrusted file. The other platforms use the same ones.
  static const int _maxOutlineItems = 10000;
  static const int _maxOutlineDepth = 32;

  /// Pixels of the largest image, 256 MB. A page of an untrusted file can be a thousand times as high as wide.
  static const int _maxPixels = 64 * 1024 * 1024;

  /// Opens the file at [path].
  PdfiumOpened openFile(String path, String? password) => using(
    (Arena arena) => _open(
      _pdfium.loadDocument(path.toNativeUtf8(allocator: arena), _password(password, arena)),
      password,
      data: nullptr,
    ),
  );

  /// Opens [length] bytes at [address], allocated with [malloc]. Takes them over: PDFium reads them until [close].
  PdfiumOpened openBytes(int address, int length, String? password) {
    final Pointer<Void> data = Pointer<Void>.fromAddress(address);
    return using(
      (Arena arena) => _open(_pdfium.loadMemDocument(data, length, _password(password, arena)), password, data: data),
    );
  }

  static Pointer<Utf8> _password(String? password, Arena arena) =>
      password == null ? nullptr : password.toNativeUtf8(allocator: arena);

  PdfiumOpened _open(PdfiumDocument handle, String? password, {required Pointer<Void> data}) {
    // Must be the first call after loading, or the error is lost.
    final int error = handle == nullptr ? _pdfium.getLastError() : 0;
    if (handle == nullptr) {
      malloc.free(data);
      final int result = switch (error) {
        pdfiumErrorPassword when password == null => pdfPasswordRequired,
        pdfiumErrorPassword => pdfPasswordWrong,
        _ => -1,
      };
      return (id: result, sizes: Float64List(0));
    }
    final int id = _nextId++;
    final Float64List sizes = _sizes(handle);
    _documents[id] = _Document(handle, data, sizes.length ~/ 2, _openForm(handle));
    return (id: id, sizes: sizes);
  }

  /// Null for a document without form fields. The callbacks stay empty: fields are only drawn, never edited.
  ({PdfiumForm handle, Pointer<Void> info})? _openForm(PdfiumDocument handle) {
    if (_pdfium.formType(handle) == 0) {
      return null;
    }
    final Pointer<Uint8> info = calloc<Uint8>(pdfiumFormInfoSize);
    info.cast<Int>().value = pdfiumFormInfoVersion;
    final PdfiumForm form = _pdfium.initForm(handle, info.cast());
    if (form == nullptr) {
      calloc.free(info);
      return null;
    }
    return (handle: form, info: info.cast());
  }

  Float64List _sizes(PdfiumDocument handle) => using((Arena arena) {
    final int count = _pdfium.getPageCount(handle);
    final Float64List sizes = Float64List(count * 2);
    final Pointer<PdfiumSize> size = arena<PdfiumSize>();
    for (int page = 0; page < count; page++) {
      if (_pdfium.getPageSize(handle, page, size) != 0) {
        sizes[page * 2] = size.ref.width;
        sizes[page * 2 + 1] = size.ref.height;
      }
    }
    return sizes;
  });

  /// Closes the document [id]. An id that is not open is ignored.
  void close(int id) {
    final _Document? document = _documents.remove(id);
    if (document != null) {
      if (document.form case (:final PdfiumForm handle, :final Pointer<Void> info)) {
        _pdfium.exitForm(handle);
        calloc.free(info);
      }
      _pdfium.closeDocument(document.handle);
      malloc.free(document.data);
    }
  }

  /// PNG bytes of [page], exactly [width] pixels wide.
  Uint8List renderPage(int id, int page, int width) => _withPage(id, page, (_Document document, PdfiumPage handle) {
    final (double shownWidth, double shownHeight) = _pageSize(id, page);
    if (shownWidth <= 0 || shownHeight <= 0) {
      throw PdfException('page $page of document $id has no size');
    }
    final double exactHeight = width * shownHeight / shownWidth;
    if (width <= 0 || width * exactHeight > _maxPixels) {
      throw PdfException('page $page of document $id is too large to render $width pixels wide');
    }
    final int height = exactHeight.round().clamp(1, _maxPixels);
    final PdfiumBitmap bitmap = _pdfium.createBitmap(width, height, pdfiumBitmapBgrx, nullptr, 0);
    if (bitmap == nullptr) {
      throw PdfException('Not enough memory for page $page of document $id');
    }
    try {
      const int flags = pdfiumRenderAnnotations | pdfiumRenderRgb;
      _pdfium
        ..fillRect(bitmap, 0, 0, width, height, 0xFFFFFFFF)
        ..renderPage(bitmap, handle, 0, 0, width, height, 0, flags);
      if (document.form?.handle case final PdfiumForm form) {
        _pdfium
          ..formPageLoaded(handle, form)
          ..drawForm(form, bitmap, handle, 0, 0, width, height, 0, flags)
          ..formPageCloses(handle, form);
      }
      final int stride = _pdfium.bitmapStride(bitmap);
      return encodePng(
        _pdfium.bitmapBuffer(bitmap).asTypedList(stride * height),
        width: width,
        height: height,
        stride: stride,
      );
    } finally {
      _pdfium.destroyBitmap(bitmap);
    }
  });

  (double, double) _pageSize(int id, int page) => using((Arena arena) {
    final Pointer<PdfiumSize> size = arena<PdfiumSize>();
    final bool isKnown = _pdfium.getPageSize(_document(id).handle, page, size) != 0;
    return isKnown ? (size.ref.width, size.ref.height) : (0, 0);
  });

  /// See `PdfNative.textLayer`.
  String textLayer(int id, int page) => _withPage(id, page, (_, PdfiumPage handle) {
    final _Geometry geometry = _geometry(id, page, handle);
    final PdfiumTextPage text = _pdfium.loadTextPage(handle);
    if (text == nullptr) {
      throw PdfException('Text extraction failed for page $page of document $id');
    }
    try {
      return using((Arena arena) {
        final Pointer<PdfiumRect> box = arena<PdfiumRect>();
        final List<List<Object>> glyphs = <List<Object>>[];
        final int count = _pdfium.countChars(text);
        for (int i = 0; i < count; i++) {
          int code = _pdfium.charUnicode(text, i);
          if (code == _carriageReturn) {
            continue; // PDFium ends a line with CR and LF. One break is enough.
          }
          final bool hasBox = _pdfium.looseCharBox(text, i, box) != 0;
          if (_isLead(code) && i + 1 < count) {
            // Windows reports a character outside the BMP as two halves. Keep it whole.
            final int trail = _pdfium.charUnicode(text, i + 1);
            if (_isTrail(trail)) {
              code = 0x10000 + ((code - 0xD800) << 10) + (trail - 0xDC00);
              i++;
            }
          }
          final String char = _pdfium.isHyphen(text, i) == 1 ? '-' : _char(code);
          glyphs.add(<Object>[char, ...hasBox ? geometry.normalize(box.ref) : _noBox]);
        }
        return jsonEncode(glyphs);
      });
    } finally {
      _pdfium.closeTextPage(text);
    }
  });

  static const int _carriageReturn = 0x0D;
  static const List<double> _noBox = <double>[0, 0, 0, 0];

  static bool _isLead(int code) => code >= 0xD800 && code < 0xDC00;

  static bool _isTrail(int code) => code >= 0xDC00 && code < 0xE000;

  /// Empty for a glyph without a Unicode value.
  static String _char(int code) => code == 0 || code == 0xFFFE || code == 0xFFFF || code > 0x10FFFF || _isHalf(code)
      ? ''
      : String.fromCharCode(code);

  static bool _isHalf(int code) => code >= 0xD800 && code < 0xE000;

  /// See `PdfNative.outline`.
  String outline(int id) {
    int remaining = _maxOutlineItems;
    final _Document document = _document(id);

    List<Map<String, Object>> children(PdfiumBookmark parent, int depth) {
      final List<Map<String, Object>> items = <Map<String, Object>>[];
      if (depth >= _maxOutlineDepth) {
        return items;
      }
      PdfiumBookmark item = _pdfium.firstChild(document.handle, parent);
      while (item != nullptr && remaining > 0) {
        remaining--;
        final PdfiumAction action = _pdfium.bookmarkAction(item);
        final (int page, double y) = _leadsElsewhere(action)
            ? _noTarget
            : _target(id, _pdfium.bookmarkDest(document.handle, item));
        items.add(<String, Object>{'title': _title(item), 'page': page, 'y': y, 'children': children(item, depth + 1)});
        item = _pdfium.nextSibling(document.handle, item);
      }
      return items;
    }

    return jsonEncode(children(nullptr, 0));
  }

  String _title(PdfiumBookmark bookmark) => using((Arena arena) {
    final int length = _pdfium.bookmarkTitle(bookmark, nullptr, 0);
    if (length <= 2) {
      return '';
    }
    final Pointer<Uint16> buffer = arena<Uint16>((length + 1) ~/ 2);
    _pdfium.bookmarkTitle(bookmark, buffer.cast(), length);
    return String.fromCharCodes(buffer.asTypedList(length ~/ 2 - 1));
  });

  /// See `PdfNative.links`.
  String links(int id, int page) => _withPage(id, page, (_Document document, PdfiumPage handle) {
    final _Geometry geometry = _geometry(id, page, handle);
    return using((Arena arena) {
      final Pointer<Int> position = arena<Int>()..value = 0;
      final Pointer<PdfiumLink> link = arena<PdfiumLink>();
      final Pointer<PdfiumRect> area = arena<PdfiumRect>();
      final List<List<Object>> links = <List<Object>>[];
      while (_pdfium.nextLink(handle, position, link) != 0) {
        if (_pdfium.linkRect(link.value, area) == 0) {
          continue;
        }
        final List<double> box = geometry.normalize(area.ref);
        final PdfiumAction action = _pdfium.linkAction(link.value);
        final String uri = _uri(document, action);
        if (uri.isNotEmpty) {
          links.add(<Object>[...box, uri, -1, 0]);
        } else if (!_leadsElsewhere(action)) {
          final (int target, double y) = _target(id, _pdfium.linkDest(document.handle, link.value));
          if (target >= 0) {
            links.add(<Object>[...box, '', target, y]);
          }
        }
      }
      return jsonEncode(links);
    });
  });

  String _uri(_Document document, PdfiumAction action) => using((Arena arena) {
    if (action == nullptr || _pdfium.actionType(action) != pdfiumActionUri) {
      return '';
    }
    final int length = _pdfium.actionUri(document.handle, action, nullptr, 0);
    if (length <= 1) {
      return '';
    }
    final Pointer<Uint8> buffer = arena<Uint8>(length);
    _pdfium.actionUri(document.handle, action, buffer.cast(), length);
    return utf8.decode(buffer.asTypedList(length - 1), allowMalformed: true);
  });

  /// True for an action that is not a jump in this document. PDFium reads the page of a jump into another file too, and
  /// it would look like a page of this one.
  bool _leadsElsewhere(PdfiumAction action) => action != nullptr && _pdfium.actionType(action) != pdfiumActionGoTo;

  static const (int, double) _noTarget = (-1, 0);

  /// Page index and normalized top of [dest], or page -1 when it does not lead into the document.
  (int, double) _target(int id, PdfiumDest dest) {
    final _Document document = _document(id);
    if (dest == nullptr) {
      return _noTarget;
    }
    final int page = _pdfium.destPageIndex(document.handle, dest);
    if (page < 0 || page >= document.pageCount) {
      return _noTarget;
    }
    final double? top = _top(dest);
    // A destination without a coordinate goes to the page top.
    return (page, top == null ? 0 : _geometry(id, page).topOf(top));
  }

  double? _top(PdfiumDest dest) => using((Arena arena) {
    final Pointer<Float> params = arena<Float>(4);
    final int view = _pdfium.destView(dest, arena<UnsignedLong>(), params);
    switch (view) {
      case pdfiumViewXyz:
        final Pointer<Int> has = arena<Int>(3);
        final Pointer<Float> location = arena<Float>(3);
        final bool isRead =
            _pdfium.destLocation(dest, has, has + 1, has + 2, location, location + 1, location + 2) != 0;
        return isRead && has[1] != 0 ? location[1] : null;
      case pdfiumViewFitH || pdfiumViewFitBh:
        return params[0];
      case pdfiumViewFitR:
        return params[3];
      default:
        return null;
    }
  });

  _Geometry _geometry(int id, int page, [PdfiumPage? handle]) => _document(id).geometry[page] ??= handle == null
      ? _withPage(id, page, (_, PdfiumPage handle) => _measure(id, page, handle))
      : _measure(id, page, handle);

  /// Asks PDFium where three points of the page are displayed, so crop box and rotation are always the ones it draws
  /// with.
  _Geometry _measure(int id, int page, PdfiumPage handle) => using((Arena arena) {
    const int device = 1000000;
    const double step = 1000;
    final Pointer<Int> out = arena<Int>(2);
    (double, double) shown(double x, double y) {
      _pdfium.pageToDevice(handle, 0, 0, device, device, 0, x, y, out, out + 1);
      return (out[0] / device, out[1] / device);
    }

    final (double x, double y) = shown(0, 0);
    final (double rightX, double rightY) = shown(step, 0);
    final (double upX, double upY) = shown(0, step);
    return _Geometry(
      x: x,
      y: y,
      rightX: (rightX - x) / step,
      rightY: (rightY - y) / step,
      upX: (upX - x) / step,
      upY: (upY - y) / step,
    );
  });

  _Document _document(int id) => _documents[id] ?? (throw PdfException('document $id is closed'));

  T _withPage<T>(int id, int page, T Function(_Document document, PdfiumPage page) read) {
    final _Document document = _document(id);
    final PdfiumPage handle = page < 0 || page >= document.pageCount
        ? nullptr
        : _pdfium.loadPage(document.handle, page);
    if (handle == nullptr) {
      throw PdfException('page $page of document $id is unavailable');
    }
    try {
      return read(document, handle);
    } finally {
      _pdfium.closePage(handle);
    }
  }
}

class _Document {
  new(this.handle, this.data, this.pageCount, this.form);

  final PdfiumDocument handle;

  /// Bytes the document reads from, or [nullptr] for a file.
  final Pointer<Void> data;
  final int pageCount;
  final ({PdfiumForm handle, Pointer<Void> info})? form;
  final Map<int, _Geometry> geometry = <int, _Geometry>{};
}

/// Maps page space (points, y upwards, not rotated) to the displayed page: normalized 0..1 with a top-left origin.
class _Geometry {
  const new({
    required this.x,
    required this.y,
    required this.rightX,
    required this.rightY,
    required this.upX,
    required this.upY,
  });

  /// Where the page space origin is displayed.
  final double x;
  final double y;

  /// How far one point to the right, and one point up, moves on the displayed page.
  final double rightX;
  final double rightY;
  final double upX;
  final double upY;

  List<double> normalize(PdfiumRect rect) {
    final double x0 = _clamp(x + rect.left * rightX + rect.bottom * upX);
    final double x1 = _clamp(x + rect.right * rightX + rect.top * upX);
    final double y0 = _clamp(y + rect.left * rightY + rect.bottom * upY);
    final double y1 = _clamp(y + rect.right * rightY + rect.top * upY);
    return <double>[min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)];
  }

  /// Displayed height of the page space height [pageY]. On a page turned sideways this is the top edge at the left end
  /// of the crop box, like on the other platforms.
  double topOf(double pageY) => _clamp(rightY == 0 ? y + pageY * upY : (rightY > 0 ? 0 : 1));

  static double _clamp(double value) => value.clamp(0, 1).toDouble();
}
