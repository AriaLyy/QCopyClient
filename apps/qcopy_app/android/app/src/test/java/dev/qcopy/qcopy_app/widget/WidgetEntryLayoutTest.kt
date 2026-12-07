package dev.qcopy.qcopy_app.widget

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element

/// Gate for the per-entry layout contract shared by W1's rows, W2's sub rows
/// and W2's featured first item (device acceptance feedback, 2026-12-07:
/// badge too small, first item had no badge, first item's text must stop at
/// two lines).
///
/// The tap wiring itself is RemoteViews work and is verified on the device
/// (logcat `qcopy_widget: copy ok`, a launcher START from the badge). What
/// can be pinned here is the layout that wiring depends on: every entry
/// surface carries the open-app badge, the badge is big enough to see and
/// hit, the body stops before the badge column, and the featured text stops
/// at two lines so its zone can never outgrow the 64dp [WidgetRowBudget]
/// reserves for it.
class WidgetEntryLayoutTest {

    private companion object {
        const val ANDROID_NS = "http://schemas.android.com/apk/res/android"

        /// Touch-target floor for the badge column (UI §3.2: 44x44dp).
        const val BADGE_ZONE_MIN_DP = 44

        /// Smallest badge glyph a user reads as a button (16dp was reported
        /// "too small" on a 560dpi device).
        const val BADGE_GLYPH_MIN_DP = 24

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

    private fun Element.contains(other: Element): Boolean {
        val nodes = getElementsByTagName("*")
        return (0 until nodes.length).any { i -> nodes.item(i) === other }
    }

    private fun assertBadgeCarrier(
        file: String,
        bodyId: String,
        badgeZoneId: String,
        badgeId: String,
    ) {
        val root = layout(file)
        val zone = requireNotNull(root.byid(badgeZoneId)) { "$file: no @$badgeZoneId" }
        val glyph = requireNotNull(root.byid(badgeId)) { "$file: no @$badgeId" }

        val zoneWidth = zone.dp("layout_width")
        // The small sub rows are shorter than 44dp: there the zone fills the
        // row and neighbouring zones join into one continuous column.
        val zoneHeight = when (val height = zone.attr("layout_height")) {
            "match_parent" -> root.dp("layout_height")
            else -> requireNotNull(height).removeSuffix("dp").toInt()
        }
        assertTrue("$file: $badgeZoneId is ${zoneWidth}x${zoneHeight}dp, under the 44dp touch target",
            zoneWidth >= BADGE_ZONE_MIN_DP && zoneHeight >= 40)

        assertTrue("$file: $badgeId must sit inside $badgeZoneId", zone.contains(glyph))
        assertTrue(
            "$file: <$badgeId> must be an ImageView (launcher view whitelist)",
            glyph.tagName == "ImageView",
        )
        val glyphWidth = glyph.dp("layout_width")
        val glyphHeight = glyph.dp("layout_height")
        assertTrue(
            "$file: $badgeId is ${glyphWidth}x${glyphHeight}dp, below the ${BADGE_GLYPH_MIN_DP}dp floor",
            glyphWidth >= BADGE_GLYPH_MIN_DP && glyphHeight >= BADGE_GLYPH_MIN_DP,
        )
        assertTrue(
            "$file: $badgeId (${glyphWidth}x${glyphHeight}dp) must fit its " +
                "${zoneWidth}x${zoneHeight}dp zone",
            glyphWidth <= zoneWidth && glyphHeight <= zoneHeight,
        )

        // Dual hot zone: the body ends where the badge column starts, so no
        // text is drawn under the badge and the two taps never overlap.
        val body = requireNotNull(root.byid(bodyId)) { "$file: no @$bodyId" }
        assertEquals("$file: $bodyId must stop before the badge column", zoneWidth, body.dp("layout_marginEnd"))
    }

    @Test
    fun `every entry surface carries a full-size open-app badge`() {
        assertBadgeCarrier("view_widget_row.xml", "widget_row_body", "widget_row_badge_zone", "widget_row_badge")
        assertBadgeCarrier(
            "view_widget_small_row.xml",
            "widget_row_body",
            "widget_row_badge_zone",
            "widget_row_badge",
        )
        // The featured first item is an entry like the rows (feedback: it had
        // no badge, so it could not open the app from its own row).
        assertBadgeCarrier(
            "widget_hybrid.xml",
            "widget_primary_body",
            "widget_primary_badge_zone",
            "widget_primary_badge",
        )
    }

    @Test
    fun `featured text stops at two lines with an end ellipsis`() {
        val text = requireNotNull(layout("widget_hybrid.xml").byid("widget_primary_text"))
        assertEquals("android:maxLines", PRIMARY_MAX_LINES.toString(), text.attr("maxLines"))
        assertEquals("android:ellipsize", "end", text.attr("ellipsize"))
        // singleLine=true would silently override maxLines back to one line.
        assertNotEquals("android:singleLine", "true", text.attr("singleLine"))
    }
}
