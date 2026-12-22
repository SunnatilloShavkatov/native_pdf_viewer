package uz.plugin.native_pdf_viewer

import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import org.json.JSONArray
import kotlin.math.hypot

/**
 * Per-glyph boxes via PDFBox-Android. Coordinates are normalized to the displayed page with a
 * top-left origin, so Dart can map them onto the rendered JPEG directly.
 */
internal object PdfTextExtractor {
    fun extract(document: PDDocument, pageIndex: Int): String {
        val page = document.getPage(pageIndex)
        val geometry = PdfPageGeometry(page)
        val crop = page.cropBox

        val glyphs = JSONArray()
        val stripper = object : PDFTextStripper() {
            override fun writeString(text: String?, textPositions: MutableList<TextPosition>?) {
                textPositions?.forEach { glyphs.put(glyph(it, geometry, crop.lowerLeftX, crop.lowerLeftY)) }
            }
        }
        stripper.startPage = pageIndex + 1
        stripper.endPage = pageIndex + 1
        stripper.getText(document)
        return glyphs.toString()
    }

    /**
     * `[char, x0, y0, x1, y1]`. PDFBox gives the baseline relative to the crop box corner ([left], [bottom]); the glyph
     * stands on it, in the "up" direction of its text matrix. This works for any page and text rotation.
     */
    private fun glyph(position: TextPosition, geometry: PdfPageGeometry, left: Float, bottom: Float): JSONArray {
        val matrix = position.textMatrix
        val startX = left + matrix.translateX
        val startY = bottom + matrix.translateY
        val endX = left + position.endX
        val endY = bottom + position.endY
        val length = hypot(matrix.shearX, matrix.scaleY).takeIf { it > 0 } ?: 1f
        val upX = matrix.shearX / length * position.heightDir
        val upY = matrix.scaleY / length * position.heightDir

        val corners = listOf(
            geometry.normalize(startX, startY),
            geometry.normalize(endX, endY),
            geometry.normalize(startX + upX, startY + upY),
            geometry.normalize(endX + upX, endY + upY),
        )
        return JSONArray()
            .put(position.unicode)
            .put(corners.minOf { it.first })
            .put(corners.minOf { it.second })
            .put(corners.maxOf { it.first })
            .put(corners.maxOf { it.second })
    }
}
