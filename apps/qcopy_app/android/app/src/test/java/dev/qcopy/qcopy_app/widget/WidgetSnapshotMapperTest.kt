package dev.qcopy.qcopy_app.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/// Gated tests for the widget presentation mapper (T-4, issue #114).
///
/// Covers the logic layer of PRD AC-1/2 (row counts & order), AC-7/8
/// (unpaired/empty states), AC-17 (status dot) and the AC-6 support rule
/// (missing/invalid snapshot → empty state, never a crash).

private fun item(key: String, kind: WidgetItemKind = WidgetItemKind.TEXT) =
    WidgetSnapshotItem(key = key, kind = kind, text = "content-$key", name = null, truncated = false)

private fun snapshot(
    paired: Boolean = true,
    connection: WidgetConnection = WidgetConnection.ONLINE,
    items: List<WidgetSnapshotItem> = emptyList(),
) = WidgetSnapshot(paired = paired, connection = connection, items = items)

class WidgetSnapshotMapperTest {

    // -- list widget (W1, PRD AC-1) --

    @Test
    fun `list rows preserve order and respect the requested row budget`() {
        val items = (0 until 6).map { item("k$it") }
        val presentation = WidgetSnapshotMapper.presentList(snapshot(items = items), maxRows = 3)

        assertEquals(listOf("k0", "k1", "k2"), presentation.rows.map { it.key })
    }

    @Test
    fun `list rows are hard-capped at 6 even when asked for more`() {
        val items = (0 until 9).map { item("k$it") }
        val presentation = WidgetSnapshotMapper.presentList(snapshot(items = items), maxRows = 99)

        assertEquals(WidgetSnapshotMapper.MAX_LIST_ROWS, presentation.rows.size)
    }

    // -- hybrid widget (W2, PRD AC-2) --

    @Test
    fun `hybrid takes the first item as primary and caps the rest at 4`() {
        val items = (0 until 7).map { item("k$it") }
        val presentation = WidgetSnapshotMapper.presentHybrid(snapshot(items = items), maxSubRows = 99)

        assertEquals("k0", presentation.primary?.key)
        assertEquals((1..4).map { "k$it" }, presentation.rows.map { it.key })
    }

    @Test
    fun `hybrid with a single item has no sub rows`() {
        val presentation = WidgetSnapshotMapper.presentHybrid(snapshot(items = listOf(item("only"))), maxSubRows = 4)

        assertEquals("only", presentation.primary?.key)
        assertTrue(presentation.rows.isEmpty())
    }

    // -- states (PRD AC-7 / AC-8 / AC-6 support) --

    @Test
    fun `unpaired snapshot yields the unpaired state`() {
        assertEquals(WidgetState.UNPAIRED, WidgetSnapshotMapper.stateOf(snapshot(paired = false, items = listOf(item("k")))))
    }

    @Test
    fun `paired empty snapshot yields the empty state`() {
        assertEquals(WidgetState.EMPTY, WidgetSnapshotMapper.stateOf(snapshot()))
    }

    @Test
    fun `missing snapshot yields the empty state, not a crash`() {
        // The provider maps an Invalid parse result (corrupt / schema
        // mismatch) to null before calling the mapper — covered here.
        assertEquals(WidgetState.EMPTY, WidgetSnapshotMapper.stateOf(null))
    }

    @Test
    fun `ready state when paired with content`() {
        assertEquals(WidgetState.READY, WidgetSnapshotMapper.stateOf(snapshot(items = listOf(item("k")))))
    }

    // -- status dot (PRD AC-17) --

    @Test
    fun `dot follows the last-known connection`() {
        assertEquals(WidgetDot.GREEN, WidgetSnapshotMapper.dotOf(snapshot(connection = WidgetConnection.ONLINE)))
        assertEquals(WidgetDot.AMBER, WidgetSnapshotMapper.dotOf(snapshot(connection = WidgetConnection.RECONNECTING)))
        assertEquals(WidgetDot.RED, WidgetSnapshotMapper.dotOf(snapshot(connection = WidgetConnection.OFFLINE)))
    }

    @Test
    fun `unpaired or missing snapshot always shows the offline dot`() {
        assertEquals(WidgetDot.RED, WidgetSnapshotMapper.dotOf(snapshot(paired = false, connection = WidgetConnection.ONLINE)))
        assertEquals(WidgetDot.RED, WidgetSnapshotMapper.dotOf(null))
    }

    // -- presentation bundles --

    @Test
    fun `list presentation carries state and dot together`() {
        val presentation = WidgetSnapshotMapper.presentList(
            snapshot(connection = WidgetConnection.RECONNECTING, items = listOf(item("k"))),
            maxRows = 6,
        )

        assertEquals(WidgetState.READY, presentation.state)
        assertEquals(WidgetDot.AMBER, presentation.dot)
        assertNull(presentation.primary)
    }
}
