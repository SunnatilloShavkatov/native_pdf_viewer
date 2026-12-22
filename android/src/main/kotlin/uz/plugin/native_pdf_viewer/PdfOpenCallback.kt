package uz.plugin.native_pdf_viewer

/** Called on a native worker thread. [docId] is a document id, or one of the negative open failures of [PdfDocumentHost]. */
interface PdfOpenCallback {
    fun onResult(docId: Int)
}
