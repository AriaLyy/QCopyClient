package dev.qcopy.qcopy_app.widget

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

/// Gate for the launcher-side view-type whitelist (T-5 / T-6 fix-up).
///
/// App-widget layouts are inflated by the LAUNCHER, not by this app, and a
/// launcher may accept fewer view classes than AOSP's RemoteViews set. On
/// the HyperOS test device a bare `<View>` (the status dot, the hybrid
/// divider) failed with
///   InflateException: Error inflating class View:
///     Unsupported view type in widget layout
/// and the widget showed the launcher's "problem loading widget" placeholder
/// — the launcher stops at the FIRST offender, so every other risky
/// construct has to go in the same change rather than one per device round.
///
/// This test keeps the widget layouts inside the small set every launcher
/// is known to inflate: the basic layouts plus TextView / ImageView, with no
/// `<include>` (inlined instead) and no bare `View`.
class WidgetLayoutCompatTest {

    private val allowed = setOf(
        "FrameLayout",
        "LinearLayout",
        "RelativeLayout",
        "GridLayout",
        "TextView",
        "ImageView",
        "ImageButton",
        "Button",
        "ProgressBar",
    )

    private val layoutDir: File?
        get() = generateSequence(File(System.getProperty("user.dir"))) { it.parentFile }
            .firstOrNull { File(it, "src/main/res/layout/widget_list.xml").isFile }
            ?.resolve("src/main/res/layout")

    private fun elementTags(file: File): List<String> {
        // Elements only — XML comments often name the tags they warn about.
        val markup = file.readText().replace(Regex("<!--[\\s\\S]*?-->"), "")
        return Regex("<([A-Za-z][A-Za-z0-9_.]*)")
            .findAll(markup)
            .map { it.groupValues[1] }
            .filter { it != "xml" }
            .toList()
    }

    @Test
    fun `every widget layout file is covered by the scan`() {
        val dir = requireNotNull(layoutDir) {
            "could not locate src/main/res/layout from ${System.getProperty("user.dir")}"
        }
        val files = dir.listFiles { f -> f.extension == "xml" }!!.map { it.name }.sorted()

        // The three roots and the two row layouts must all be under test.
        for (required in listOf(
            "widget_list.xml",
            "widget_hybrid.xml",
            "view_widget_row.xml",
            "view_widget_small_row.xml",
        )) {
            assertTrue("$required missing from $files", required in files)
        }
    }

    @Test
    fun `widget layouts only use view types a launcher will inflate`() {
        val dir = requireNotNull(layoutDir) {
            "could not locate src/main/res/layout from ${System.getProperty("user.dir")}"
        }
        val files = dir.listFiles { f -> f.extension == "xml" }!!.sortedBy { it.name }

        val offending = files.flatMap { file ->
            (elementTags(file) - allowed).map { tag -> "${file.name}: <$tag>" }
        }
        assertTrue(
            "Unsupported view types in widget layouts (launcher shows " +
                "\"problem loading widget\"): $offending",
            offending.isEmpty(),
        )
    }
}
