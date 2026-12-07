package dev.qcopy.qcopy_app.widget

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element

/// Gate for the per-entry copy button (device acceptance feedback rounds
/// 3-4, 2026-12-07: the self-drawn launcher-icon badges were ugly; the
/// stock-themed system Button then rendered HUGE and purple on the MIUI
/// host theme). Final contract: the SYSTEM Button control labelled 「复制」,
/// styled by THIS widget's Neutral Transit theme — a compact quiet pill
/// (28dp tall, 13sp label, 12dp horizontal padding) with our own background
/// drawable and text color, legacy elevation off.
///
/// Layout contract pinned here: every text-carrying entry surface carries
/// the button; body and button are weight siblings in one horizontal row
/// (no fixed trailing margin — the button may size to its label), and the
/// featured text stops at two lines so its zone can never outgrow the 64dp
/// [WidgetRowBudget] reserves for it.
class WidgetEntryLayoutTest {

    private companion object {
        const val ANDROID_NS = "http://schemas.android.com/apk/res/android"

        /// Compact pill height (device feedback round 4: the M3-default
        /// 40dp system button rendered huge and purple on the host theme —
        /// the widget now styles the system Button itself).
        const val BUTTON_HEIGHT_DP = 28

        /// Compact label size.
        const val BUTTON_LABEL_SP = 13

        /// Compact horizontal padding.
        const val BUTTON_PADDING_DP = 12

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
            "$file: compact button height is 28dp",
            "${BUTTON_HEIGHT_DP}dp", button.attr("layout_height"),
        )
        assertEquals(
            "$file: compact label is 13sp",
            "${BUTTON_LABEL_SP}sp", button.attr("textSize"),
        )
        assertEquals(
            "$file: labels are sentence case, not all-caps",
            "false", button.attr("textAllCaps"),
        )
        assertEquals(
            "$file: legacy framework minWidth (88dp) must be overridden",
            "0dp", button.attr("minWidth"),
        )
        assertEquals(
            "$file: compact horizontal padding is 12dp",
            "${BUTTON_PADDING_DP}dp", button.attr("paddingStart"),
        )
        assertEquals("${BUTTON_PADDING_DP}dp", button.attr("paddingEnd"))
        assertEquals(
            "$file: button must stay on one line",
            "1", button.attr("maxLines"),
        )
        // Theme adaptation (feedback round 4): the host theme painted the
        // button purple with a shadow. The widget styles the system Button
        // itself — its own quiet pill background, its own text color, and
        // no legacy elevation.
        assertEquals(
            "$file: button background must be the theme pill",
            "@drawable/widget_copy_bg", button.attr("background"),
        )
        assertEquals(
            "$file: button label must use the theme text color",
            "@color/widget_text_primary", button.attr("textColor"),
        )
        assertEquals(
            "$file: legacy elevation must be off (no state list animator)",
            "@null", button.attr("stateListAnimator"),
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

    @Test
    fun `refresh pill sits top-right in every widget header`() {
        for (file in listOf("widget_list.xml", "widget_hybrid.xml")) {
            val root = layout(file)
            val button = requireNotNull(root.byid("widget_refresh")) {
                "$file: no @widget_refresh — the refresh pill is required"
            }
            // Round 7: icon-only — a 28dp ImageView circle with the refresh
            // glyph, no text label (the a11y name carries 「刷新」).
            assertEquals(
                "$file: refresh must be an ImageView (icon-only, launcher whitelist)",
                "ImageView", button.tagName,
            )
            assertEquals("$file: refresh pill is a 28dp circle", "28dp", button.attr("layout_width"))
            assertEquals("28dp", button.attr("layout_height"))
            assertEquals(
                "$file: refresh glyph must be the shared vector",
                "@drawable/widget_ic_refresh", button.attr("src"),
            )
            assertEquals(
                "$file: refresh glyph must use the theme text color",
                "@color/widget_text_secondary", button.attr("tint"),
            )
            assertEquals(
                "$file: same pill family as the copy button",
                "@drawable/widget_copy_bg", button.attr("background"),
            )
            assertEquals(
                "$file: icon-only button keeps its a11y label",
                "@string/widget_refresh", button.attr("contentDescription"),
            )

            // The wordmark flexes so the pill lands on the RIGHT edge.
            val header = requireNotNull(root.byid("widget_header")) { "$file: no @widget_header" }
            val nodes = header.getElementsByTagName("*")
            var titleFlexes = false
            for (i in 0 until nodes.length) {
                val el = nodes.item(i) as Element
                if (el.tagName == "TextView" && el.attr("layout_weight") == "1") titleFlexes = true
            }
            assertTrue(
                "$file: header wordmark must flex (weight 1) to push the refresh pill right",
                titleFlexes,
            )
        }
    }

    @Test
    fun `refresh label survives as the a11y string in both languages`() {
        assertEquals("刷新", strings("values-zh/widget_strings.xml")["widget_refresh"])
        assertEquals("Refresh", strings("values/widget_strings.xml")["widget_refresh"])
    }
}
