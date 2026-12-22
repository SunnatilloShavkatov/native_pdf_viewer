package uz.plugin.native_pdf_viewer

/** Called on a native worker thread. [json] is the requested JSON payload and is null when [error] is set. */
interface PdfTextCallback {
    fun onResult(json: String?, error: String?)
}
