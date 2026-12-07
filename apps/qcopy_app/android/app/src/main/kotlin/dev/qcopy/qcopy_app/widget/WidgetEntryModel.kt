package dev.qcopy.qcopy_app.widget

/// What one entry shows as, what tapping it does, and how many rows fit —
/// the pure rules behind the widget shell (widget iteration T-5 fix-up).
///
/// Zero android.* imports: the renderer asks these at bind time and only
/// translates the answer into resources, so the PRD's row rules (P0-3 dual
/// hot zone, P0-5 type markers, AC-9 / AC-10) are pinned by plain JUnit
/// instead of by eye on a device.

/// What a tap on an entry body does.
enum class WidgetTap {
    /** Copy the full original text to the system clipboard. */
    COPY,

    /** Open the app (non-text entries, over-budget text — PRD AS-4). */
    OPEN,
}

/// One entry as a row (or the hybrid primary zone) presents it.
data class WidgetEntryModel(
    /** Localized text to display; TextView ellipsize handles the cut. */
    val display: String,
    /** True when the leading kind glyph is shown (non-text kinds only). */
    val showsKindIcon: Boolean,
    val tap: WidgetTap,
)

/// The two localized labels the pure layer needs. The shell fills them from
/// Android resources at bind time (arch ARCH-AS-16: widget copy lives in
/// `res/values`, not the Flutter arb).
data class WidgetLabels(
    val image: String,
    val oversize: String,
)

object WidgetEntryMapper {
    fun of(item: WidgetSnapshotItem, labels: WidgetLabels): WidgetEntryModel {
        val isText = item.kind == WidgetItemKind.TEXT
        val text = item.text
        return when {
            // A blank payload copies nothing useful — treat it as "no text".
            isText && !text.isNullOrBlank() ->
                WidgetEntryModel(text, showsKindIcon = false, tap = WidgetTap.COPY)
            // Over budget (> 1 MiB): the snapshot carries no text (T-1), so a
            // tap opens the app where the full clip is (ARCH-AS-12).
            isText -> WidgetEntryModel(labels.oversize, showsKindIcon = false, tap = WidgetTap.OPEN)
            item.kind == WidgetItemKind.IMAGE ->
                WidgetEntryModel(labels.image, showsKindIcon = true, tap = WidgetTap.OPEN)
            else ->
                WidgetEntryModel(item.name.orEmpty(), showsKindIcon = true, tap = WidgetTap.OPEN)
        }
    }
}

/// Row budgets derived from the widget's reported min height (dp).
object WidgetRowBudget {
    /// W1: header 32dp + 12dp vertical padding top and bottom (UI §2).
    const val LIST_FIXED_DP = 56
    const val LIST_ROW_DP = 48

    /// W2: the W1 fixed part + primary zone 64dp + divider 1dp + its 8dp
    /// margins top and bottom (UI §4.2).
    const val HYBRID_FIXED_DP = 56 + 64 + 17
    const val HYBRID_SUB_ROW_DP = 40

    /// Sub rows shown before the launcher reports a size — the documented
    /// default lower bound ("上区 + 1~2 行", UI §4.2); options normally
    /// arrive right after placement and trigger a re-render.
    const val HYBRID_DEFAULT_SUB_ROWS = 2

    /// Rows the W1 list can show. Never below 1 (the widget then simply
    /// clips), never above [WidgetSnapshotMapper.MAX_LIST_ROWS]. An unknown
    /// height (options not delivered yet) yields the cap — the follow-up
    /// options change re-renders with the real budget.
    fun listRows(minHeightDp: Int, maxRows: Int = WidgetSnapshotMapper.MAX_LIST_ROWS): Int {
        if (minHeightDp <= 0) return maxRows
        return ((minHeightDp - LIST_FIXED_DP) / LIST_ROW_DP).coerceIn(1, maxRows)
    }

    /// Sub rows W2 can show below its primary zone; 0 when the widget is too
    /// short for any. Conservative while the height is unknown (a clipped
    /// row reads worse than an empty strip).
    fun hybridSubRows(
        minHeightDp: Int,
        maxRows: Int = WidgetSnapshotMapper.MAX_HYBRID_SUB_ROWS,
    ): Int {
        if (minHeightDp <= 0) return HYBRID_DEFAULT_SUB_ROWS.coerceAtMost(maxRows)
        return ((minHeightDp - HYBRID_FIXED_DP) / HYBRID_SUB_ROW_DP).coerceIn(0, maxRows)
    }
}
