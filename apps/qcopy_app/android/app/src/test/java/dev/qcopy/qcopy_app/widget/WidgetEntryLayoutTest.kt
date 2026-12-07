package dev.qcopy.qcopy_app.widget

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element

/// Gate for the per-entry copy button (device acceptance feedback,
/// 2026-12-07 second round: the self-drawn launcher-icon badges were ugly
/// and oversized — replace them with the SYSTEM Button control labelled
/// 「复制」, sized per Material Design 3).
///
/// M3 sizing pinned here (m3.material.io/components/buttons/specs):
///   - container height 40dp
///   - label 14sp, not all-caps (M3 label = Medium weight; the framework
///     button renders the weight from the host theme)
///   - horizontal padding 24dp
///   - legacy framework buttons carry an 88dp minWidth — overridden to 0
///     so label + padding size the control (2 CJK chars + 2×24dp ≈ 76dp,
///     above the 48dp minimum touch target, which the 48/40dp rows supply
///     vertically).
/// The visuals (shape, corner, colors) stay whatever the HOST launcher's
/// theme renders for a framework Button — that is the "系统自带" part.
///
/// Layout contract pinned here: every text-carrying entry surface carries
/// the button; body and button are weight siblings in one horizontal row
/// (no fixed trailing margin — the button may size to its label), and the
/// featured text stops at two lines so its zone can never outgrow the 64dp
/// [WidgetRowBudget] reserves for it.
class WidgetEntryLayoutTest {

    private companion object {
        const val ANDROID_NS = "http://schemas.android.com/apk/res/android"

        /// M3 filled-button container height.
        const val BUTTON_HEIGHT_DP = 40

        /// M3 button label size.
        const val BUTTON_LABEL_SP = 14

        /// M3 horizontal padding.
        const val BUTTON_PADDING_DP = 24

        /// The featured zone reserves 64dp (WidgetRowBudget.HYBRID_FIXED_DP):
        /// two 17sp lines fit, three push the sub rows out of the widget.
        const val PRIMARY_MAX_LINES = 2
    }

    private val resDir: File
        get() {
            var dir: File? = File(System.getProperty("user.dir"))
            while (dir != null && !File(dir, "src/main/res/layout/widget_hybrid.xml").isFile) {
                dir = dir.parentFile
            }
            return File(requireNotNull(dir) {
                "could not locate src/main/res from ${System.getProperty("user.dir")}"
            }, "src/main/res")
        }

    private fun layout(name: String): Element {
        val file = File(resDir, "layout/$name")
        assertTrue("$name missing", file.isFile)
        val factory = DocumentBuilderFactory.newInstance()
        // getAttributeNS needs namespace-aware parsing to see android:* attrs.
        factory.isNamespaceAware = true
        factory.setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false)
        return factory.newDocumentBuilder().parse(file).documentElement
    }

    private fun strings(file: String): Map<String, String> {
        val factory = DocumentBuilderFactory.newInstance()
        factory.isNamespaceAware = true
        val doc = factory.newDocumentBuilder().parse(File(resDir, file))
        val nodes = doc.getElementsByTagName("string")
        val map = mutableMapOf<String, String>()
        for (i in 0 until nodes.length) {
            val el = nodes.item(i) as Element
            map[el.getAttribute("name")] = el.textContent
        }
        return map
    }

    private fun Element.byid(id: String): Element? {
        val nodes = getElementsByTagName("*")
        for (i in 0 until nodes.length) {
            val el = nodes.item(i) as Element
            if (el.attr("id") == "@+id/$id") return el
        }
        return null
    }

    // DOM returns "" for a missing attribute; normalize to null.
    private fun Element.attr(name: String): String? =
        getAttributeNS(ANDROID_NS, name).ifEmpty { null }

    private fun Element.dp(name: String): Int =
        attr(name)?.removeSuffix("dp")?.toInt() ?: error("<$tagName> has no dp $name")

    private fun assertCopyButton(file: String, buttonId: String, bodyId: String) {
        val root = layout(file)
        val button = requireNotNull(root.byid(buttonId)) {
            "$file: no @$buttonId — the system copy button is required"
        }
        assertEquals(
            "$file: @$buttonId must be the SYSTEM Button control (launcher whitelist)",
            "Button", button.tagName,
        )
        assertEquals(
            "$file: button label must be @string/widget_copy",
            "@string/widget_copy", button.attr("text"),
        )
        assertEquals(
            "$file: M3 button container height is 40dp",
            "${BUTTON_HEIGHT_DP}dp", button.attr("layout_height"),
        )
        assertEquals(
            "$file: M3 label is 14sp",
            "${BUTTON_LABEL_SP}sp", button.attr("textSize"),
        )
        assertEquals(
            "$file: M3 labels are sentence case, not all-caps",
            "false", button.attr("textAllCaps"),
        )
        assertEquals(
            "$file: legacy framework minWidth (88dp) must be overridden — M3 sizes by label+padding",
            "0dp", button.attr("minWidth"),
        )
        assertEquals(
            "$file: M3 horizontal padding is 24dp",
            "${BUTTON_PADDING_DP}dp", button.attr("paddingStart"),
        )
        assertEquals("${BUTTON_PADDING_DP}dp", button.attr("paddingEnd"))
        assertEquals(
            "$file: button must stay on one line",
            "1", button.attr("maxLines"),
        )

        // Body and button are WEIGHT SIBLINGS in one horizontal row: the
        // body yields, the button sizes to its label, nothing overlaps.
        val body = requireNotNull(root.byid(bodyId)) { "$file: no @$bodyId" }
        assertEquals(
            "$file: $bodyId must flex (0dp + weight 1) so the button can size freely",
            "0dp", body.attr("layout_width"),
        )
        assertNotNull("$file: $bodyId needs layout_weight", body.attr("layout_weight"))
    }

    @Test
    fun `every text-carrying entry surface has the system copy button`() {
        assertCopyButton("view_widget_row.xml", "widget_row_copy", "widget_row_body")
        assertCopyButton("view_widget_small_row.xml", "widget_row_copy", "widget_row_body")
        assertCopyButton("widget_hybrid.xml", "widget_primary_copy", "widget_primary_body")
    }

    @Test
    fun `copy button label is 复制 in Chinese and Copy in English`() {
        assertEquals("复制", strings("values-zh/widget_strings.xml")["widget_copy"])
        assertEquals("Copy", strings("values/widget_strings.xml")["widget_copy"])
    }

    @Test
    fun `featured text stops at two lines with an end ellipsis`() {
        val text = requireNotNull(layout("widget_hybrid.xml").byid("widget_primary_text"))
        assertEquals("android:maxLines", PRIMARY_MAX_LINES.toString(), text.attr("maxLines"))
        assertEquals("android:ellipsize", "end", text.attr("ellipsize"))
        // singleLine=true would silently override maxLines back to one line.
        assertEquals("android:singleLine", "false", text.attr("singleLine") ?: "false")
    }
}
