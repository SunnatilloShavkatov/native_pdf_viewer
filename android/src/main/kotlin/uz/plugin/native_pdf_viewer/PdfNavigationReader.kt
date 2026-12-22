package uz.plugin.native_pdf_viewer

import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.interactive.action.PDAction
import com.tom_roush.pdfbox.pdmodel.interactive.action.PDActionGoTo
import com.tom_roush.pdfbox.pdmodel.interactive.action.PDActionURI
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationLink
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDNamedDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDPageDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDPageFitWidthDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.destination.PDPageXYZDestination
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.outline.PDOutlineItem
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.outline.PDOutlineNode
import java.io.IOException
import org.json.JSONArray
import org.json.JSONObject

/** Reads bookmarks and links with PDFBox. A broken entry loses its target instead of failing the whole read. */
internal object PdfNavigationReader {
    // The tree comes from an untrusted file and may be huge or cyclic. The iOS reader uses the same limits.
    private const val MAX_OUTLINE_ITEMS = 10_000
    private const val MAX_OUTLINE_DEPTH = 32

    private class Target(val page: Int, val y: Double)

    private val noTarget = Target(-1, 0.0)

    fun outline(document: PDDocument): String {
        val root = document.documentCatalog.documentOutline ?: return "[]"
        var remaining = MAX_OUTLINE_ITEMS

        fun children(node: PDOutlineNode, depth: Int): JSONArray {
            val items = JSONArray()
            var item: PDOutlineItem? = if (depth < MAX_OUTLINE_DEPTH) node.firstChild else null
            while (item != null && remaining > 0) {
                remaining--
                val target = target(document, item)
                items.put(
                    JSONObject()
                        .put("title", item.title.orEmpty())
                        .put("page", target.page)
                        .put("y", target.y)
                        .put("children", children(item, depth + 1)),
                )
                item = item.nextSibling
            }
            return items
        }
        return children(root, 0).toString()
    }

    fun links(document: PDDocument, pageIndex: Int): String {
        val page = document.getPage(pageIndex)
        val geometry = PdfPageGeometry(page)
        val links = JSONArray()
        for (link in page.annotations.filterIsInstance<PDAnnotationLink>()) {
            val box = link.rectangle ?: continue
            val uri = (link.action as? PDActionURI)?.uri.orEmpty()
            val target = if (uri.isEmpty()) target(document, link) else noTarget
            if (uri.isEmpty() && target.page < 0) continue
            val (ax, ay) = geometry.normalize(box.lowerLeftX, box.lowerLeftY)
            val (bx, by) = geometry.normalize(box.upperRightX, box.upperRightY)
            links.put(
                JSONArray()
                    .put(minOf(ax, bx)).put(minOf(ay, by)).put(maxOf(ax, bx)).put(maxOf(ay, by))
                    .put(uri).put(target.page).put(target.y),
            )
        }
        return links.toString()
    }

    private fun target(document: PDDocument, item: PDOutlineItem): Target =
        resolve(document) { item.destination ?: goTo(item.action) }

    private fun target(document: PDDocument, link: PDAnnotationLink): Target =
        resolve(document) { link.destination ?: goTo(link.action) }

    private fun goTo(action: PDAction?): PDDestination? = (action as? PDActionGoTo)?.destination

    private fun resolve(document: PDDocument, read: () -> PDDestination?): Target {
        val destination = try {
            when (val raw = read()) {
                is PDNamedDestination -> document.documentCatalog.findNamedDestinationPage(raw)
                else -> raw as? PDPageDestination
            }
        } catch (e: IOException) {
            null
        }
        val index = destination?.retrievePageNumber() ?: -1
        if (destination == null || index !in 0 until document.numberOfPages) return noTarget
        val top = when (destination) {
            is PDPageXYZDestination -> destination.top
            is PDPageFitWidthDestination -> destination.top
            else -> -1
        }
        val page = document.getPage(index)
        // PDFBox reports a missing coordinate as -1: go to the page top.
        val y = if (top < 0) 0.0 else PdfPageGeometry(page).normalize(page.cropBox.lowerLeftX, top.toFloat()).second
        return Target(index, y)
    }
}
