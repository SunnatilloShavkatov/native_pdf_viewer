import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Opaque PDFium handles. The aliases only say which one a function takes.
typedef PdfiumDocument = Pointer<Void>;
typedef PdfiumPage = Pointer<Void>;
typedef PdfiumTextPage = Pointer<Void>;
typedef PdfiumBitmap = Pointer<Void>;
typedef PdfiumBookmark = Pointer<Void>;
typedef PdfiumDest = Pointer<Void>;
typedef PdfiumAction = Pointer<Void>;
typedef PdfiumLink = Pointer<Void>;
typedef PdfiumForm = Pointer<Void>;

/// `FS_SIZEF`.
final class PdfiumSize extends Struct {
  @Float()
  external double width;

  @Float()
  external double height;
}

/// `FS_RECTF`, in page space: [top] is above [bottom].
final class PdfiumRect extends Struct {
  @Float()
  external double left;

  @Float()
  external double top;

  @Float()
  external double right;

  @Float()
  external double bottom;
}

/// Bytes for a `FPDF_FORMFILLINFO`, more than any version of the struct has.
const int pdfiumFormInfoSize = 1024;

/// `FPDF_FORMFILLINFO.version`.
const int pdfiumFormInfoVersion = 2;

/// `FPDF_ERR_PASSWORD`: the password is missing or wrong.
const int pdfiumErrorPassword = 4;

/// `FPDFBitmap_BGRx`: four bytes per pixel, the last one unused.
const int pdfiumBitmapBgrx = 3;

/// `FPDF_ANNOT`: draw annotations.
const int pdfiumRenderAnnotations = 0x01;

/// `FPDF_REVERSE_BYTE_ORDER`: write RGB instead of BGR.
const int pdfiumRenderRgb = 0x10;

/// `PDFACTION_GOTO`: a target in the same document.
const int pdfiumActionGoTo = 1;

/// `PDFACTION_URI`.
const int pdfiumActionUri = 3;

/// `PDFDEST_VIEW_XYZ`, `FITH`, `FITR` and `FITBH`: the destinations that have a top coordinate.
const int pdfiumViewXyz = 1;
const int pdfiumViewFitH = 3;
const int pdfiumViewFitR = 5;
const int pdfiumViewFitBh = 7;

/// The part of the PDFium C API that the package uses. Hand-written from the public headers (`fpdfview.h`,
/// `fpdf_text.h`, `fpdf_doc.h`,
/// `fpdf_formfill.h`): a signature that does not match them crashes at runtime.
///
/// PDFium is not thread safe. Only the worker isolate may use this class.
class PdfiumBindings {
  new(this._library);

  final DynamicLibrary _library;

  late final void Function() initLibrary = _library.lookupFunction<Void Function(), void Function()>(
    'FPDF_InitLibrary',
  );

  late final PdfiumDocument Function(Pointer<Utf8> path, Pointer<Utf8> password) loadDocument = _library
      .lookupFunction<
        PdfiumDocument Function(Pointer<Utf8>, Pointer<Utf8>),
        PdfiumDocument Function(Pointer<Utf8>, Pointer<Utf8>)
      >('FPDF_LoadDocument');

  late final PdfiumDocument Function(Pointer<Void> data, int size, Pointer<Utf8> password) loadMemDocument = _library
      .lookupFunction<
        PdfiumDocument Function(Pointer<Void>, Size, Pointer<Utf8>),
        PdfiumDocument Function(Pointer<Void>, int, Pointer<Utf8>)
      >('FPDF_LoadMemDocument64');

  /// A leaf call: on Windows this is the last error of the thread, which other calls of the VM could change.
  late final int Function() getLastError = _library.lookupFunction<UnsignedLong Function(), int Function()>(
    'FPDF_GetLastError',
    isLeaf: true,
  );

  late final void Function(PdfiumDocument) closeDocument = _library
      .lookupFunction<Void Function(PdfiumDocument), void Function(PdfiumDocument)>('FPDF_CloseDocument');

  late final int Function(PdfiumDocument) getPageCount = _library
      .lookupFunction<Int Function(PdfiumDocument), int Function(PdfiumDocument)>('FPDF_GetPageCount');

  /// Size as displayed: crop box, with the rotation applied.
  late final int Function(PdfiumDocument, int page, Pointer<PdfiumSize>) getPageSize = _library
      .lookupFunction<
        Int Function(PdfiumDocument, Int, Pointer<PdfiumSize>),
        int Function(PdfiumDocument, int, Pointer<PdfiumSize>)
      >('FPDF_GetPageSizeByIndexF');

  late final PdfiumPage Function(PdfiumDocument, int page) loadPage = _library
      .lookupFunction<PdfiumPage Function(PdfiumDocument, Int), PdfiumPage Function(PdfiumDocument, int)>(
        'FPDF_LoadPage',
      );

  late final void Function(PdfiumPage) closePage = _library
      .lookupFunction<Void Function(PdfiumPage), void Function(PdfiumPage)>('FPDF_ClosePage');

  late final int Function(
    PdfiumPage,
    int startX,
    int startY,
    int sizeX,
    int sizeY,
    int rotate,
    double pageX,
    double pageY,
    Pointer<Int> deviceX,
    Pointer<Int> deviceY,
  )
  pageToDevice = _library
      .lookupFunction<
        Int Function(PdfiumPage, Int, Int, Int, Int, Int, Double, Double, Pointer<Int>, Pointer<Int>),
        int Function(PdfiumPage, int, int, int, int, int, double, double, Pointer<Int>, Pointer<Int>)
      >('FPDF_PageToDevice');

  late final PdfiumBitmap Function(int width, int height, int format, Pointer<Void> buffer, int stride) createBitmap =
      _library.lookupFunction<
        PdfiumBitmap Function(Int, Int, Int, Pointer<Void>, Int),
        PdfiumBitmap Function(int, int, int, Pointer<Void>, int)
      >('FPDFBitmap_CreateEx');

  /// Returns void in older versions, so the result is not read.
  late final void Function(PdfiumBitmap, int left, int top, int width, int height, int color) fillRect = _library
      .lookupFunction<
        Void Function(PdfiumBitmap, Int, Int, Int, Int, UnsignedLong),
        void Function(PdfiumBitmap, int, int, int, int, int)
      >('FPDFBitmap_FillRect');

  late final Pointer<Uint8> Function(PdfiumBitmap) bitmapBuffer = _library
      .lookupFunction<Pointer<Uint8> Function(PdfiumBitmap), Pointer<Uint8> Function(PdfiumBitmap)>(
        'FPDFBitmap_GetBuffer',
      );

  late final int Function(PdfiumBitmap) bitmapStride = _library
      .lookupFunction<Int Function(PdfiumBitmap), int Function(PdfiumBitmap)>('FPDFBitmap_GetStride');

  late final void Function(PdfiumBitmap) destroyBitmap = _library
      .lookupFunction<Void Function(PdfiumBitmap), void Function(PdfiumBitmap)>('FPDFBitmap_Destroy');

  late final void Function(
    PdfiumBitmap,
    PdfiumPage,
    int startX,
    int startY,
    int sizeX,
    int sizeY,
    int rotate,
    int flags,
  )
  renderPage = _library
      .lookupFunction<
        Void Function(PdfiumBitmap, PdfiumPage, Int, Int, Int, Int, Int, Int),
        void Function(PdfiumBitmap, PdfiumPage, int, int, int, int, int, int)
      >('FPDF_RenderPageBitmap');

  /// 0 for a document without form fields.
  late final int Function(PdfiumDocument) formType = _library
      .lookupFunction<Int Function(PdfiumDocument), int Function(PdfiumDocument)>('FPDF_GetFormType');

  /// The info is a zeroed `FPDF_FORMFILLINFO` with its version set. It must live as long as the form.
  late final PdfiumForm Function(PdfiumDocument, Pointer<Void> info) initForm = _library
      .lookupFunction<
        PdfiumForm Function(PdfiumDocument, Pointer<Void>),
        PdfiumForm Function(PdfiumDocument, Pointer<Void>)
      >('FPDFDOC_InitFormFillEnvironment');

  late final void Function(PdfiumForm) exitForm = _library
      .lookupFunction<Void Function(PdfiumForm), void Function(PdfiumForm)>('FPDFDOC_ExitFormFillEnvironment');

  late final void Function(PdfiumPage, PdfiumForm) formPageLoaded = _library
      .lookupFunction<Void Function(PdfiumPage, PdfiumForm), void Function(PdfiumPage, PdfiumForm)>(
        'FORM_OnAfterLoadPage',
      );

  late final void Function(PdfiumPage, PdfiumForm) formPageCloses = _library
      .lookupFunction<Void Function(PdfiumPage, PdfiumForm), void Function(PdfiumPage, PdfiumForm)>(
        'FORM_OnBeforeClosePage',
      );

  /// Draws the form fields, which rendering the page leaves out.
  late final void Function(
    PdfiumForm,
    PdfiumBitmap,
    PdfiumPage,
    int startX,
    int startY,
    int sizeX,
    int sizeY,
    int rotate,
    int flags,
  )
  drawForm = _library
      .lookupFunction<
        Void Function(PdfiumForm, PdfiumBitmap, PdfiumPage, Int, Int, Int, Int, Int, Int),
        void Function(PdfiumForm, PdfiumBitmap, PdfiumPage, int, int, int, int, int, int)
      >('FPDF_FFLDraw');

  late final PdfiumTextPage Function(PdfiumPage) loadTextPage = _library
      .lookupFunction<PdfiumTextPage Function(PdfiumPage), PdfiumTextPage Function(PdfiumPage)>('FPDFText_LoadPage');

  late final void Function(PdfiumTextPage) closeTextPage = _library
      .lookupFunction<Void Function(PdfiumTextPage), void Function(PdfiumTextPage)>('FPDFText_ClosePage');

  late final int Function(PdfiumTextPage) countChars = _library
      .lookupFunction<Int Function(PdfiumTextPage), int Function(PdfiumTextPage)>('FPDFText_CountChars');

  late final int Function(PdfiumTextPage, int index) charUnicode = _library
      .lookupFunction<UnsignedInt Function(PdfiumTextPage, Int), int Function(PdfiumTextPage, int)>(
        'FPDFText_GetUnicode',
      );

  /// 1 for a hyphen at the end of a line.
  late final int Function(PdfiumTextPage, int index) isHyphen = _library
      .lookupFunction<Int Function(PdfiumTextPage, Int), int Function(PdfiumTextPage, int)>('FPDFText_IsHyphen');

  /// Advance width by the full height of the font, so all boxes of a line are equally high.
  late final int Function(PdfiumTextPage, int index, Pointer<PdfiumRect>) looseCharBox = _library
      .lookupFunction<
        Int Function(PdfiumTextPage, Int, Pointer<PdfiumRect>),
        int Function(PdfiumTextPage, int, Pointer<PdfiumRect>)
      >('FPDFText_GetLooseCharBox');

  late final PdfiumBookmark Function(PdfiumDocument, PdfiumBookmark parent) firstChild = _library
      .lookupFunction<
        PdfiumBookmark Function(PdfiumDocument, PdfiumBookmark),
        PdfiumBookmark Function(PdfiumDocument, PdfiumBookmark)
      >('FPDFBookmark_GetFirstChild');

  late final PdfiumBookmark Function(PdfiumDocument, PdfiumBookmark) nextSibling = _library
      .lookupFunction<
        PdfiumBookmark Function(PdfiumDocument, PdfiumBookmark),
        PdfiumBookmark Function(PdfiumDocument, PdfiumBookmark)
      >('FPDFBookmark_GetNextSibling');

  /// UTF-16LE with a terminator. Returns the length in bytes and writes nothing when the buffer is too small.
  late final int Function(PdfiumBookmark, Pointer<Void> buffer, int length) bookmarkTitle = _library
      .lookupFunction<
        UnsignedLong Function(PdfiumBookmark, Pointer<Void>, UnsignedLong),
        int Function(PdfiumBookmark, Pointer<Void>, int)
      >('FPDFBookmark_GetTitle');

  late final PdfiumDest Function(PdfiumDocument, PdfiumBookmark) bookmarkDest = _library
      .lookupFunction<
        PdfiumDest Function(PdfiumDocument, PdfiumBookmark),
        PdfiumDest Function(PdfiumDocument, PdfiumBookmark)
      >('FPDFBookmark_GetDest');

  late final PdfiumAction Function(PdfiumBookmark) bookmarkAction = _library
      .lookupFunction<PdfiumAction Function(PdfiumBookmark), PdfiumAction Function(PdfiumBookmark)>(
        'FPDFBookmark_GetAction',
      );

  late final int Function(PdfiumAction) actionType = _library
      .lookupFunction<UnsignedLong Function(PdfiumAction), int Function(PdfiumAction)>('FPDFAction_GetType');

  /// Bytes with a terminator. Returns the length in bytes and writes nothing when the buffer is too small.
  late final int Function(PdfiumDocument, PdfiumAction, Pointer<Void> buffer, int length) actionUri = _library
      .lookupFunction<
        UnsignedLong Function(PdfiumDocument, PdfiumAction, Pointer<Void>, UnsignedLong),
        int Function(PdfiumDocument, PdfiumAction, Pointer<Void>, int)
      >('FPDFAction_GetURIPath');

  late final int Function(PdfiumDocument, PdfiumDest) destPageIndex = _library
      .lookupFunction<Int Function(PdfiumDocument, PdfiumDest), int Function(PdfiumDocument, PdfiumDest)>(
        'FPDFDest_GetDestPageIndex',
      );

  /// Returns the kind of view and writes up to four parameters.
  late final int Function(PdfiumDest, Pointer<UnsignedLong> count, Pointer<Float> params) destView = _library
      .lookupFunction<
        UnsignedLong Function(PdfiumDest, Pointer<UnsignedLong>, Pointer<Float>),
        int Function(PdfiumDest, Pointer<UnsignedLong>, Pointer<Float>)
      >('FPDFDest_GetView');

  late final int Function(
    PdfiumDest,
    Pointer<Int> hasX,
    Pointer<Int> hasY,
    Pointer<Int> hasZoom,
    Pointer<Float> x,
    Pointer<Float> y,
    Pointer<Float> zoom,
  )
  destLocation = _library
      .lookupFunction<
        Int Function(
          PdfiumDest,
          Pointer<Int>,
          Pointer<Int>,
          Pointer<Int>,
          Pointer<Float>,
          Pointer<Float>,
          Pointer<Float>,
        ),
        int Function(
          PdfiumDest,
          Pointer<Int>,
          Pointer<Int>,
          Pointer<Int>,
          Pointer<Float>,
          Pointer<Float>,
          Pointer<Float>,
        )
      >('FPDFDest_GetLocationInPage');

  late final int Function(PdfiumPage, Pointer<Int> position, Pointer<PdfiumLink> link) nextLink = _library
      .lookupFunction<
        Int Function(PdfiumPage, Pointer<Int>, Pointer<PdfiumLink>),
        int Function(PdfiumPage, Pointer<Int>, Pointer<PdfiumLink>)
      >('FPDFLink_Enumerate');

  late final PdfiumDest Function(PdfiumDocument, PdfiumLink) linkDest = _library
      .lookupFunction<PdfiumDest Function(PdfiumDocument, PdfiumLink), PdfiumDest Function(PdfiumDocument, PdfiumLink)>(
        'FPDFLink_GetDest',
      );

  late final PdfiumAction Function(PdfiumLink) linkAction = _library
      .lookupFunction<PdfiumAction Function(PdfiumLink), PdfiumAction Function(PdfiumLink)>('FPDFLink_GetAction');

  late final int Function(PdfiumLink, Pointer<PdfiumRect>) linkRect = _library
      .lookupFunction<Int Function(PdfiumLink, Pointer<PdfiumRect>), int Function(PdfiumLink, Pointer<PdfiumRect>)>(
        'FPDFLink_GetAnnotRect',
      );
}
