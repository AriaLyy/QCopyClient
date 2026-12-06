package dev.qcopy.qcopy_app.widget

/// Widget presentation state (PRD AC-7 / AC-8 / arch §3.6).
enum class WidgetState {
    /** Items to show. */
    READY,

    /** Paired but nothing landed yet — "暂无内容". */
    EMPTY,

    /** No hub paired — pairing guidance copy; whole widget opens the app. */
    UNPAIRED,
}

/// Header status dot color semantics, mirroring the app's connection dots
/// (UI design §2). RED covers offline AND unpaired.
enum class WidgetDot {
    GREEN,
    AMBER,
    RED,
}

/// The everything-a-provider-needs bundle for one render pass.
data class WidgetPresentation(
    val state: WidgetState,
    val dot: WidgetDot,
    /** Sub rows (W1: all rows; W2: the rows BELOW the primary). */
    val rows: List<WidgetSnapshotItem>,
    /** W2 only: the featured latest item. Null for W1. */
    val primary: WidgetSnapshotItem?,
)

/// Pure presentation logic for both widgets (T-4).
///
/// Zero android.* imports — the provider maps [WidgetState]/[WidgetDot]/kinds
/// onto resources ([`WidgetGlyphs`], T-5) and decides the row budgets from
/// the widget's pixel size before calling in. A missing/invalid snapshot is
/// passed as null and renders the EMPTY state, never a crash (PRD AC-6).
object WidgetSnapshotMapper {
    /** W1 never shows more than 6 rows regardless of stretch (PRD P0-1). */
    const val MAX_LIST_ROWS = 6

    /** W2 never shows more than 4 sub rows below the primary (PRD P0-2). */
    const val MAX_HYBRID_SUB_ROWS = 4

    fun stateOf(snapshot: WidgetSnapshot?): WidgetState = when {
        snapshot == null -> WidgetState.EMPTY
        !snapshot.paired -> WidgetState.UNPAIRED
        snapshot.items.isEmpty() -> WidgetState.EMPTY
        else -> WidgetState.READY
    }

    fun dotOf(snapshot: WidgetSnapshot?): WidgetDot = when {
        snapshot == null || !snapshot.paired -> WidgetDot.RED
        snapshot.connection == WidgetConnection.ONLINE -> WidgetDot.GREEN
        snapshot.connection == WidgetConnection.RECONNECTING -> WidgetDot.AMBER
        else -> WidgetDot.RED
    }

    /// W1「最近列表」: up to [maxRows] items in display order (favorites
    /// first — the ORDER arrives final from the Dart composer).
    fun presentList(snapshot: WidgetSnapshot?, maxRows: Int): WidgetPresentation =
        WidgetPresentation(
            state = stateOf(snapshot),
            dot = dotOf(snapshot),
            rows = snapshot?.items?.take(maxRows.coerceAtMost(MAX_LIST_ROWS)).orEmpty(),
            primary = null,
        )

    /// W2「混合」: the first item is the featured primary (itself a copy
    /// hot zone), up to [maxSubRows] smaller rows follow.
    fun presentHybrid(snapshot: WidgetSnapshot?, maxSubRows: Int): WidgetPresentation {
        val items = snapshot?.items.orEmpty()
        return WidgetPresentation(
            state = stateOf(snapshot),
            dot = dotOf(snapshot),
            primary = items.firstOrNull(),
            rows = items.drop(1).take(maxSubRows.coerceAtMost(MAX_HYBRID_SUB_ROWS)),
        )
    }
}
