package uz.plugin.native_pdf_viewer

import com.tom_roush.pdfbox.pdmodel.PDPage

/** Maps page user space (bottom-left origin, not rotated) to the displayed page: normalized 0..1, top-left origin. */
internal class PdfPageGeometry(page: PDPage) {
    private val crop = page.cropBox
    private val rotation = ((page.rotation % 360) + 360) % 360

    /** The displayed point for user-space ([x], [y]). PDF /Rotate turns the page clockwise. */
    fun normalize(x: Float, y: Float): Pair<Double, Double> {
        val left = ((x - crop.lowerLeftX) / crop.width).toDouble().coerceIn(0.0, 1.0)
        val top = ((crop.upperRightY - y) / crop.height).toDouble().coerceIn(0.0, 1.0)
        return when (rotation) {
            90 -> 1 - top to left
            180 -> 1 - left to 1 - top
            270 -> top to 1 - left
            else -> left to top
        }
    }
}
