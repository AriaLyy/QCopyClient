package dev.qcopy.qcopy_app.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/// Gated tests for the widget snapshot parser (T-4, issue #114).
///
/// Contract source of truth: docs/design/arch-client-widget-2026-12.md §3.2 —
/// the JSON produced by the Dart side (`WidgetSnapshot.encode`). Corruption,
/// a missing key, or an unsupported schema must yield [WidgetSnapshotResult.Invalid]
/// (the provider then renders the empty state) and must NEVER throw.
class WidgetSnapshotParserTest {

    private fun validSnapshotJson(items: String = "[]") = """
        {"schema":1,"generatedAt":1765000000000,"paired":true,
         "connection":"online","items":$items}
    """.trimIndent()

    private fun textItemJson(key: String = "a".repeat(64)) = """
        {"key":"$key","kind":"text","text":"hello"}
    """.trimIndent()

    @Test
    fun `parses a valid schema-1 snapshot preserving item order`() {
        val json = validSnapshotJson(
            items = "[${textItemJson()},{\"key\":\"${"b".repeat(64)}\",\"kind\":\"image\"}," +
                "{\"key\":\"${"c".repeat(64)}\",\"kind\":\"document\",\"name\":\"报告.pdf\"}]",
        )
        val result = WidgetSnapshotParser.parse(json)

        assertTrue(result is WidgetSnapshotResult.Ok)
        val snapshot = (result as WidgetSnapshotResult.Ok).snapshot
        assertEquals(true, snapshot.paired)
        assertEquals(WidgetConnection.ONLINE, snapshot.connection)
        assertEquals(3, snapshot.items.size)
        assertEquals(WidgetItemKind.TEXT, snapshot.items[0].kind)
        assertEquals("hello", snapshot.items[0].text)
        assertEquals(null, snapshot.items[0].name)
        assertEquals(WidgetItemKind.IMAGE, snapshot.items[1].kind)
        assertEquals(WidgetItemKind.DOCUMENT, snapshot.items[2].kind)
        assertEquals("报告.pdf", snapshot.items[2].name)
    }

    @Test
    fun `null and blank snapshots are invalid (key never written)`() {
        assertTrue(WidgetSnapshotParser.parse(null) is WidgetSnapshotResult.Invalid)
        assertTrue(WidgetSnapshotParser.parse("") is WidgetSnapshotResult.Invalid)
        assertTrue(WidgetSnapshotParser.parse("   ") is WidgetSnapshotResult.Invalid)
    }

    @Test
    fun `corrupt JSON is invalid and never throws`() {
        assertTrue(WidgetSnapshotParser.parse("{not json") is WidgetSnapshotResult.Invalid)
        assertTrue(WidgetSnapshotParser.parse("[1,2,3]") is WidgetSnapshotResult.Invalid)
    }

    @Test
    fun `unsupported schema is invalid`() {
        val json = validSnapshotJson().replace("\"schema\":1", "\"schema\":2")
        assertTrue(WidgetSnapshotParser.parse(json) is WidgetSnapshotResult.Invalid)
    }

    @Test
    fun `unknown connection degrades to offline without discarding items`() {
        val json = validSnapshotJson(items = "[${textItemJson()}]")
            .replace("\"connection\":\"online\"", "\"connection\":\"somewhere\"")
        val result = WidgetSnapshotParser.parse(json)

        assertTrue(result is WidgetSnapshotResult.Ok)
        val snapshot = (result as WidgetSnapshotResult.Ok).snapshot
        assertEquals(WidgetConnection.OFFLINE, snapshot.connection)
        assertEquals(1, snapshot.items.size)
    }

    @Test
    fun `unknown kind maps to other`() {
        val json = validSnapshotJson(
            items = "[{\"key\":\"${"d".repeat(64)}\",\"kind\":\"hologram\"}]",
        )
        val snapshot = WidgetSnapshotParser.parse(json) as WidgetSnapshotResult.Ok
        assertEquals(WidgetItemKind.OTHER, snapshot.snapshot.items.single().kind)
    }

    @Test
    fun `entries without a key are skipped`() {
        val json = validSnapshotJson(
            items = "[{\"kind\":\"text\",\"text\":\"x\"},${textItemJson()}]",
        )
        val snapshot = WidgetSnapshotParser.parse(json) as WidgetSnapshotResult.Ok
        assertEquals(1, snapshot.snapshot.items.size)
    }

    @Test
    fun `truncated flag rides through`() {
        val json = validSnapshotJson(
            items = "[{\"key\":\"${"e".repeat(64)}\",\"kind\":\"text\",\"truncated\":true}]",
        )
        val snapshot = WidgetSnapshotParser.parse(json) as WidgetSnapshotResult.Ok
        val item = snapshot.snapshot.items.single()
        assertEquals(true, item.truncated)
        assertEquals(null, item.text)
    }
}
