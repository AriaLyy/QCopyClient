package dev.qcopy.qcopy_app.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/// Gated tests for the W2「混合」render plan (T-6, issue #116).
///
/// The plan is the whole presentation decision for one W2 render pass: the
/// latest item is the primary zone, up to the height budget of sub rows
/// follow (PRD P0-2 / AC-2), and a widget that is not READY plans NO
/// content at all (AC-6/7/8 — an unpaired widget never renders clips).

private fun items(n: Int) = (0 until n).map {
    WidgetSnapshotItem(key = "k$it", kind = WidgetItemKind.TEXT, text = "content-$it", name = null, truncated = false)
}

private fun snapshot(items: List<WidgetSnapshotItem>, paired: Boolean = true) =
    WidgetSnapshot(paired = paired, connection = WidgetConnection.ONLINE, items = items)

class WidgetHybridPlannerTest {

    @Test
    fun `the first item is the primary and sub rows follow the height budget`() {
        // 4x3 ≈ 180dp → room for one 40dp sub row.
        val plan = WidgetHybridPlanner.plan(snapshot(items(7)), minHeightDp = 180)

        assertEquals(WidgetState.READY, plan.state)
        assertEquals("k0", plan.primary?.key)
        assertEquals(listOf("k1"), plan.subRows.map { it.key })
    }

    @Test
    fun `a taller widget shows more sub rows, capped at 4`() {
        assertEquals(listOf("k1", "k2"), WidgetHybridPlanner.plan(snapshot(items(7)), 250).subRows.map { it.key })
        assertEquals(4, WidgetHybridPlanner.plan(snapshot(items(12)), 390).subRows.size)
    }

    @Test
    fun `a single item leaves no sub rows`() {
        val plan = WidgetHybridPlanner.plan(snapshot(items(1)), 390)

        assertEquals("k0", plan.primary?.key)
        assertTrue(plan.subRows.isEmpty())
    }

    @Test
    fun `an unknown height is conservative`() {
        assertEquals(2, WidgetHybridPlanner.plan(snapshot(items(7)), 0).subRows.size)
    }

    @Test
    fun `an unpaired widget plans no content even when the snapshot carries items`() {
        val plan = WidgetHybridPlanner.plan(snapshot(items(3), paired = false), 390)

        assertEquals(WidgetState.UNPAIRED, plan.state)
        assertNull(plan.primary)
        assertTrue(plan.subRows.isEmpty())
    }

    @Test
    fun `an empty or missing snapshot plans the empty state`() {
        val empty = WidgetHybridPlanner.plan(snapshot(emptyList()), 390)
        assertEquals(WidgetState.EMPTY, empty.state)
        assertNull(empty.primary)

        val missing = WidgetHybridPlanner.plan(null, 390)
        assertEquals(WidgetState.EMPTY, missing.state)
        assertNull(missing.primary)
        assertTrue(missing.subRows.isEmpty())
    }

    @Test
    fun `the status dot rides along`() {
        val reconnecting = WidgetSnapshot(paired = true, connection = WidgetConnection.RECONNECTING, items = items(2))

        assertEquals(WidgetDot.AMBER, WidgetHybridPlanner.plan(reconnecting, 180).dot)
    }
}
