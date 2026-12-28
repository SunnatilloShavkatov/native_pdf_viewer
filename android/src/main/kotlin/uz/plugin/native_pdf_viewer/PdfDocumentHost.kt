package uz.plugin.native_pdf_viewer

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.os.Process
import android.system.ErrnoException
import android.system.Os
import android.util.Size
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt

/**
 * Owns open documents. Every page operation runs on [worker], because [PdfRenderer] allows only
 * one open page at a time and PDFBox is not thread safe.
 */
internal object PdfDocumentHost {
    /** Reported by the open calls for an unreadable file. Dart maps every failure to a PdfException. */
    private const val OPEN_FAILED = -1

    /** Reported by the open calls for a password-protected file opened without a password. */
    private const val PASSWORD_REQUIRED = -2

    /** Reported by the open calls when the given password does not open the file. */
    private const val PASSWORD_WRONG = -3

    /** Temporary copies are named `pdf_viewer_<process id>_<random>.pdf`. */
    private const val TEMP_PREFIX = "pdf_viewer_"
    private const val TEMP_SUFFIX = ".pdf"

    /** Only names made by [createTemp]. The app may keep own files in the same directory. Older copies have no id. */
    private val tempName = Regex("""pdf_viewer_(?:(\d+)_)?-?\d+\.pdf""")

    private class Doc(
        val file: File,
        val ownsFile: Boolean,
        val renderer: PdfRenderer,
        val descriptor: ParcelFileDescriptor,
        /** Displayed size of every page in points. */
        val sizes: List<Size>,
    ) {
        var pdfBox: PDDocument? = null
    }

    private val documents = ConcurrentHashMap<Int, Doc>()
    private val nextId = AtomicInteger(1)
    private val engines = AtomicInteger(0)

    @Volatile
    private var appContext: Context? = null

    /** One thread, so tasks run in order. It ends when idle and is never shut down: a late call cannot be rejected. */
    private val worker: ExecutorService =
        ThreadPoolExecutor(1, 1, 30, TimeUnit.SECONDS, LinkedBlockingQueue()).apply { allowCoreThreadTimeOut(true) }

    fun attach(context: Context) {
        engines.incrementAndGet()
        if (appContext == null) {
            val app = context.applicationContext
            appContext = app
            worker.execute { deleteLeftovers(app.cacheDir) }
        }
    }

    /**
     * Closes all documents once the last engine is gone. Engines share this object, and a call does not tell which one
     * it came from, so a background engine that ends must not close the documents of the app's own engine.
     *
     * The price: when an engine is destroyed without disposing its documents while another one lives on, they stay open
     * until the last engine or the process ends.
     */
    fun detach() {
        if (engines.decrementAndGet() > 0) return
        // On the worker, so a document that is still opening is closed too. Later opens are queued behind this.
        worker.execute { documents.keys.toList().forEach { id -> documents.remove(id)?.let(::release) } }
    }

    /** Deletes temporary copies of processes that were killed before they could do it. Runs before the first own copy. */
    private fun deleteLeftovers(directory: File) {
        directory.listFiles()?.forEach { file ->
            val match = tempName.matchEntire(file.name) ?: return@forEach
            val processId = match.groupValues[1].toIntOrNull()
            // Another process of this app may still use its copies.
            if (processId == null || processId == Process.myPid() || !isOwnProcess(processId)) file.delete()
        }
    }

    /** True for a live process of this app. Not read from /proc, which hides even own processes in release builds. */
    private fun isOwnProcess(processId: Int): Boolean = try {
        // Signal 0 only checks. It fails for a dead process and for one of another app that got the same id.
        Os.kill(processId, 0)
        true
    } catch (e: ErrnoException) {
        false
    }

    private fun createTemp(context: Context): File =
        File.createTempFile("$TEMP_PREFIX${Process.myPid()}_", TEMP_SUFFIX, context.cacheDir)

    fun openFile(path: String, password: String?, callback: PdfOpenCallback) {
        worker.execute { callback.onResult(open(File(path), ownsFile = false, password)) }
    }

    fun openBytes(data: ByteArray, password: String?, callback: PdfOpenCallback) {
        worker.execute { callback.onResult(openTemp(data, password)) }
    }

    private fun openTemp(data: ByteArray, password: String?): Int {
        val context = appContext ?: return OPEN_FAILED
        var temp: File? = null
        return try {
            val file = createTemp(context).also { temp = it }
            file.writeBytes(data)
            open(file, ownsFile = true, password)
        } catch (e: Throwable) {
            temp?.delete()
            OPEN_FAILED
        }
    }

    /**
     * Returns the document id or a negative failure. A failed open deletes an owned [file] and leaks no descriptor.
     *
     * Errors are caught too, here and in [answer]: a large or damaged file can cause an OutOfMemoryError or a
     * StackOverflowError, which would end the app and leave Dart without an answer.
     */
    private fun open(file: File, ownsFile: Boolean, password: String?): Int {
        val result = try {
            register(file, ownsFile, pdfBox = null)
        } catch (e: SecurityException) {
            if (password == null) PASSWORD_REQUIRED else openProtected(file, password)
        } catch (e: Throwable) {
            OPEN_FAILED
        }
        if (ownsFile && documents[result]?.ownsFile != true) file.delete()
        return result
    }

    /**
     * [PdfRenderer] takes a password only from API 35, so PDFBox writes a decrypted copy into the app's private cache.
     * The copy is unlinked as soon as both readers hold it open: no plain text stays on disk, even after a crash.
     */
    private fun openProtected(file: File, password: String): Int {
        val context = appContext ?: return OPEN_FAILED
        var plain: File? = null
        var pdfBox: PDDocument? = null
        return try {
            val copy = createTemp(context).also { plain = it }
            PDDocument.load(file, password).use { source ->
                source.isAllSecurityToBeRemoved = true
                source.save(copy)
            }
            val text = PDDocument.load(copy).also { pdfBox = it }
            register(copy, ownsFile = false, text)
        } catch (e: InvalidPasswordException) {
            PASSWORD_WRONG
        } catch (e: Throwable) {
            pdfBox?.close()
            OPEN_FAILED
        } finally {
            plain?.delete()
        }
    }

    /** Opens [file] for rendering and returns its new id. Closes whatever it opened when it throws. */
    private fun register(file: File, ownsFile: Boolean, pdfBox: PDDocument?): Int {
        val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        var renderer: PdfRenderer? = null
        try {
            renderer = PdfRenderer(descriptor)
            // Dart lays out all pages at once, so measure them here on the worker and not on the UI thread.
            val sizes = List(renderer.pageCount) { measure(renderer, it) }
            val doc = Doc(file, ownsFile, renderer, descriptor, sizes)
            doc.pdfBox = pdfBox
            val id = nextId.getAndIncrement()
            documents[id] = doc
            return id
        } catch (e: Throwable) {
            renderer?.close()
            descriptor.close()
            throw e
        }
    }

    /** A damaged page gets an empty size, so the rest of the document still opens. */
    private fun measure(renderer: PdfRenderer, page: Int): Size = try {
        renderer.openPage(page).use { Size(it.width, it.height) }
    } catch (e: RuntimeException) {
        Size(0, 0)
    }

    fun pageCount(docId: Int): Int = documents[docId]?.sizes?.size ?: 0

    fun pageWidth(docId: Int, page: Int): Double = pageSize(docId, page).width.toDouble()

    fun pageHeight(docId: Int, page: Int): Double = pageSize(docId, page).height.toDouble()

    private fun pageSize(docId: Int, page: Int): Size = documents[docId]?.sizes?.getOrNull(page) ?: Size(0, 0)

    fun render(docId: Int, page: Int, width: Int, callback: PdfRenderCallback) {
        answer(docId, callback::onResult) { renderJpeg(it, page, width) }
    }

    /** Runs [block] on the worker and reports its result, or why it failed, exactly once. */
    private fun <T : Any> answer(docId: Int, onResult: (T?, String?) -> Unit, block: (Doc) -> T) {
        worker.execute {
            val result = runCatching { block(documents[docId] ?: error("document $docId is closed")) }
            onResult(result.getOrNull(), result.exceptionOrNull()?.let { it.message ?: it.javaClass.simpleName })
        }
    }

    private fun renderJpeg(doc: Doc, page: Int, width: Int): ByteArray {
        doc.renderer.openPage(page).use { pdfPage ->
            val height = (width * pdfPage.height / pdfPage.width.toDouble()).roundToInt().coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            try {
                bitmap.eraseColor(Color.WHITE)
                pdfPage.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val out = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
                return out.toByteArray()
            } finally {
                bitmap.recycle()
            }
        }
    }

    fun textLayer(docId: Int, page: Int, callback: PdfTextCallback) =
        read(docId, callback) { PdfTextExtractor.extract(it, page) }

    fun outline(docId: Int, callback: PdfTextCallback) = read(docId, callback, PdfNavigationReader::outline)

    fun links(docId: Int, page: Int, callback: PdfTextCallback) =
        read(docId, callback) { PdfNavigationReader.links(it, page) }

    /** Runs [block] on the worker with the PDFBox document, which is loaded on first use. */
    private fun read(docId: Int, callback: PdfTextCallback, block: (PDDocument) -> String) =
        answer(docId, callback::onResult) { doc ->
            block(doc.pdfBox ?: PDDocument.load(doc.file).also { doc.pdfBox = it })
        }

    fun close(docId: Int) {
        val doc = documents.remove(docId) ?: return
        worker.execute { release(doc) }
    }

    /** Runs on the worker, where nothing else can use [doc]. */
    private fun release(doc: Doc) {
        doc.pdfBox?.close()
        doc.renderer.close()
        doc.descriptor.close()
        if (doc.ownsFile) doc.file.delete()
    }
}
