package dev.qcopy.qcopy_app.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/// Gated tests for the pure entry model and the row budget (T-5 follow-up
/// fix, issue #115).
///
/// These pin the rules the device checklist verifies visually, so a
/// regression turns red here first:
///   - P0-3: a TEXT row copies the full original; everything else opens
///     the app;
///   - P0-5 / AC-9: an image row shows the kind glyph + the localized
///     label (no thumbnail);
///   - AC-10: a file row shows the glyph + its filename;
///   - an over-budget text (no text in the snapshot, ARCH-AS-12) opens the
///     app instead of copying.

private val labels = WidgetLabels(image = "图片", oversize = "内容过长")

private fun item(
    kind: WidgetItemKind,
    text: String? = null,
    name: String? = null,
) = WidgetSnapshotItem(key = "k", kind = kind, text = text, name = name, truncated = text == null)

class WidgetEntryMapperTest {

    @Test
    fun `a text row copies the full original and shows no glyph`() {
        val model = WidgetEntryMapper.of(item(WidgetItemKind.TEXT, text = "hello world"), labels)

        assertEquals("hello world", model.display)
        assertFalse(model.showsKindIcon)
        assertEquals(WidgetTap.COPY, model.tap)
    }

    @Test
    fun `an image row shows the glyph and the image label and opens the app (AC-9)`() {
        val model = WidgetEntryMapper.of(item(WidgetItemKind.IMAGE), labels)

        assertEquals("图片", model.display)
        assertTrue(model.showsKindIcon)
        assertEquals(WidgetTap.OPEN, model.tap)
    }

    @Test
    fun `document, archive and other rows show the glyph and the filename (AC-10)`() {
        for (kind in listOf(WidgetItemKind.DOCUMENT, WidgetItemKind.ARCHIVE, WidgetItemKind.OTHER)) {
            val model = WidgetEntryMapper.of(item(kind, name = "报告.pdf"), labels)

            assertEquals("报告.pdf", model.display)
            assertTrue(model.showsKindIcon)
            assertEquals(WidgetTap.OPEN, model.tap)
        }
    }

    @Test
    fun `a file row without a name shows the glyph and no text`() {
        val model = WidgetEntryMapper.of(item(WidgetItemKind.DOCUMENT), labels)

        assertEquals("", model.display)
        assertTrue(model.showsKindIcon)
        assertEquals(WidgetTap.OPEN, model.tap)
    }

    @Test
    fun `an over-budget text row opens the app with the oversize label`() {
        val model = WidgetEntryMapper.of(item(WidgetItemKind.TEXT, text = null), labels)

        assertEquals("内容过长", model.display)
        assertFalse(model.showsKindIcon)
        assertEquals(WidgetTap.OPEN, model.tap)
    }

    @Test
    fun `blank text is treated as no text`() {
        val model = WidgetEntryMapper.of(item(WidgetItemKind.TEXT, text = "   "), labels)

        assertEquals(WidgetTap.OPEN, model.tap)
    }
}

/// Row budget from the widget height. Reference heights follow the Android
/// cell formula (n rows ≈ 70n − 30 dp): 4x2 = 110, 4x3 = 180, 4x4 = 250,
/// 4x5 = 320, 4x6 = 390.
class WidgetRowBudgetTest {

    @Test
    fun `list rows follow the widget height`() {
        assertEquals(1, WidgetRowBudget.listRows(110))
        assertEquals(2, WidgetRowBudget.listRows(180))
        assertEquals(4, WidgetRowBudget.listRows(250))
        assertEquals(5, WidgetRowBudget.listRows(320))
        assertEquals(6, WidgetRowBudget.listRows(390))
    }

    @Test
    fun `list rows are capped at 6 and never drop below 1`() {
        assertEquals(6, WidgetRowBudget.listRows(900))
        assertEquals(1, WidgetRowBudget.listRows(40))
    }

    @Test
    fun `list rows default to the cap while the height is still unknown`() {
        assertEquals(6, WidgetRowBudget.listRows(0))
        assertEquals(6, WidgetRowBudget.listRows(-1))
    }

    @Test
    fun `hybrid sub rows follow the widget height and cap at 4`() {
        assertEquals(1, WidgetRowBudget.hybridSubRows(180))
        assertEquals(2, WidgetRowBudget.hybridSubRows(250))
        assertEquals(4, WidgetRowBudget.hybridSubRows(320))
        assertEquals(4, WidgetRowBudget.hybridSubRows(390))
    }

    @Test
    fun `hybrid sub rows are conservative while the height is still unknown`() {
        assertEquals(2, WidgetRowBudget.hybridSubRows(0))
        assertEquals(0, WidgetRowBudget.hybridSubRows(100))
    }
}
