package uz.plugin.native_pdf_viewer

/**
 * The only surface Dart sees through JNI. Primitives, String, ByteArray and callback
 * interfaces only, so jnigen can read the compiled class. Regenerate bindings with
 * `dart run tool/jnigen.dart` after changing this file.
 */
object PdfViewerApi {
    /**
     * Opens a file, asynchronously. Reports a document id, or -1 when the file cannot be opened, also because it
     * needs a password.
     */
    @JvmStatic
    fun openFile(path: String, callback: PdfOpenCallback) {
        PdfDocumentHost.openFile(path, callback)
    }

    /** Opens PDF bytes, asynchronously. Reports the same results as [openFile]. */
    @JvmStatic
    fun openBytes(data: ByteArray, callback: PdfOpenCallback) {
        PdfDocumentHost.openBytes(data, callback)
    }

    @JvmStatic
    fun pageCount(docId: Int): Int = PdfDocumentHost.pageCount(docId)

    /** Page width in PDF points (crop box). */
    @JvmStatic
    fun pageWidth(docId: Int, page: Int): Double = PdfDocumentHost.pageWidth(docId, page)

    /** Page height in PDF points (crop box). */
    @JvmStatic
    fun pageHeight(docId: Int, page: Int): Double = PdfDocumentHost.pageHeight(docId, page)

    /** Renders [page] at [width] pixels wide (height follows the aspect ratio) as JPEG, asynchronously. */
    @JvmStatic
    fun renderPage(docId: Int, page: Int, width: Int, callback: PdfRenderCallback) {
        PdfDocumentHost.render(docId, page, width, callback)
    }

    /** Always reports `[]` on Android: there is no text to select, search or highlight. */
    @JvmStatic
    fun textLayer(docId: Int, page: Int, callback: PdfTextCallback) {
        PdfDocumentHost.readNothing(docId, callback)
    }

    /** Always reports `[]` on Android: bookmarks written in the PDF are not read. */
    @JvmStatic
    fun outline(docId: Int, callback: PdfTextCallback) {
        PdfDocumentHost.readNothing(docId, callback)
    }

    /** Always reports `[]` on Android: links are not read. */
    @JvmStatic
    fun links(docId: Int, page: Int, callback: PdfTextCallback) {
        PdfDocumentHost.readNothing(docId, callback)
    }

    @JvmStatic
    fun close(docId: Int) = PdfDocumentHost.close(docId)
}
