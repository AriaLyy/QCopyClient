package dev.qcopy.qcopy_app.widget

/// The whole presentation decision for one W2「混合」render pass (T-6).
///
/// Pure layer (zero android.* imports): the provider reads the widget's
/// min height, asks for the plan, and only translates it into RemoteViews.
/// Everything the plan encodes is pinned by `WidgetHybridPlannerTest`:
///   - the latest item becomes the primary zone (PRD P0-2 / AC-2);
///   - up to the height budget of sub rows follow, in display order;
///   - a widget that is not READY plans NO content — an unpaired widget
///     never renders clips even if the snapshot still carries some
///     (PRD AC-6/7/8).
data class WidgetHybridPlan(
    val state: WidgetState,
    val dot: WidgetDot,
    /** The featured latest item; null unless [state] is READY. */
    val primary: WidgetSnapshotItem?,
    /** Smaller rows below the divider, in display order. */
    val subRows: List<WidgetSnapshotItem>,
)

object WidgetHybridPlanner {
    fun plan(snapshot: WidgetSnapshot?, minHeightDp: Int): WidgetHybridPlan {
        val budget = WidgetRowBudget.hybridSubRows(minHeightDp)
        val presentation = WidgetSnapshotMapper.presentHybrid(snapshot, maxSubRows = budget)
        val ready = presentation.state == WidgetState.READY
        return WidgetHybridPlan(
            state = presentation.state,
            dot = presentation.dot,
            primary = if (ready) presentation.primary else null,
            subRows = if (ready) presentation.rows else emptyList(),
        )
    }
}
