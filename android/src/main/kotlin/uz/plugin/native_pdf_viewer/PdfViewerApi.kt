package uz.plugin.native_pdf_viewer

/**
 * The only surface Dart sees through JNI. Primitives, String, ByteArray and callback
 * interfaces only, so jnigen can read the compiled class. Regenerate bindings with
 * `dart run tool/jnigen.dart` after changing this file.
 */
object PdfViewerApi {
    /**
     * Opens a file, asynchronously. Reports a document id, -1 when the file cannot be opened, -2 when it needs
     * a [password], or -3 when [password] is wrong.
     */
    @JvmStatic
    fun openFile(path: String, password: String?, callback: PdfOpenCallback) {
        PdfDocumentHost.openFile(path, password, callback)
    }

    /** Opens PDF bytes, asynchronously. Reports the same results as [openFile]. */
    @JvmStatic
    fun openBytes(data: ByteArray, password: String?, callback: PdfOpenCallback) {
        PdfDocumentHost.openBytes(data, password, callback)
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

    /**
     * Extracts per-character boxes for [page], asynchronously, as `[[char, x0, y0, x1, y1], ...]`, normalized 0..1
     * with a top-left origin.
     */
    @JvmStatic
    fun textLayer(docId: Int, page: Int, callback: PdfTextCallback) {
        PdfDocumentHost.textLayer(docId, page, callback)
    }

    /**
     * Reads the bookmarks, asynchronously, as `[{"title", "page", "y", "children"}, ...]`. `page` is -1 when the
     * bookmark has no target in this document; `y` is normalized 0..1 from the page top.
     */
    @JvmStatic
    fun outline(docId: Int, callback: PdfTextCallback) {
        PdfDocumentHost.outline(docId, callback)
    }

    /**
     * Reads the links of [page], asynchronously, as `[[x0, y0, x1, y1, uri, targetPage, targetY], ...]`. A web link
     * has a `uri` and targetPage -1; a link inside the document has an empty `uri`.
     */
    @JvmStatic
    fun links(docId: Int, page: Int, callback: PdfTextCallback) {
        PdfDocumentHost.links(docId, page, callback)
    }

    @JvmStatic
    fun close(docId: Int) = PdfDocumentHost.close(docId)
}
