package dev.qcopy.qcopy_app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import dev.qcopy.qcopy_app.R

/// W2「混合」AppWidgetProvider (T-6): the latest item big on top, smaller
/// rows below.
///
/// A thin shell like W1's: the plan comes from the pure
/// [WidgetHybridPlanner], the chrome (header, status dot, empty/unpaired
/// state) and every row binding from the shared [WidgetRenderer]. This class
/// only adds what is W2's own — the primary zone. Copy taps need no handling
/// here: the shared copy PendingIntent targets W1's provider, which answers
/// ACTION_COPY for both widgets.
class QCopyHybridWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            render(context, manager, id)
        }
    }

    /// Resize (and other option changes) re-plan with the new sub-row budget.
    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle,
    ) {
        render(context, manager, appWidgetId)
    }

    companion object {
        fun render(context: Context, manager: AppWidgetManager, appWidgetId: Int) {
            val height = manager.getAppWidgetOptions(appWidgetId)
                .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            val plan = WidgetHybridPlanner.plan(WidgetRenderer.readSnapshot(context), height)
            manager.updateAppWidget(appWidgetId, render(context, plan))
        }

        fun render(context: Context, plan: WidgetHybridPlan): RemoteViews {
            val openApp = WidgetRenderer.openAppPendingIntent(context)
            // The shared renderer owns the chrome and is handed zero rows:
            // W2's primary zone and sub rows are bound here. In the hybrid
            // layout the primary zone sits inside `widget_rows`, so the
            // shared empty-state toggle hides it along with the rows.
            val views = WidgetRenderer.render(
                context,
                WidgetPresentation(
                    state = plan.state,
                    dot = plan.dot,
                    rows = emptyList(),
                    primary = plan.primary,
                ),
                R.layout.widget_hybrid,
            )
            val primary = plan.primary ?: return views

            bindPrimary(context, views, primary, openApp)
            views.setViewVisibility(
                R.id.widget_divider,
                if (plan.subRows.isEmpty()) android.view.View.GONE else android.view.View.VISIBLE,
            )
            for (item in plan.subRows) {
                val row = RemoteViews(context.packageName, R.layout.view_widget_small_row)
                WidgetRenderer.bindRow(context, row, item, openApp)
                views.addView(R.id.widget_rows, row)
            }
            return views
        }

        /// The featured latest item (UI §4.2): text originals copy on tap,
        /// everything else opens the app — the same entry rule as the rows,
        /// read from the same pure model.
        private fun bindPrimary(
            context: Context,
            views: RemoteViews,
            item: WidgetSnapshotItem,
            openApp: PendingIntent,
        ) {
            val model = WidgetEntryMapper.of(item, WidgetRenderer.labels(context))
            views.setViewVisibility(
                R.id.widget_primary_icon,
                if (model.showsKindIcon) android.view.View.VISIBLE else android.view.View.GONE,
            )
            if (model.showsKindIcon) {
                views.setImageViewResource(R.id.widget_primary_icon, WidgetGlyphs.kindIcon(item.kind))
                views.setInt(
                    R.id.widget_primary_icon,
                    "setColorFilter",
                    context.getColor(WidgetGlyphs.kindColorRes(item.kind)),
                )
            }
            views.setTextViewText(R.id.widget_primary_text, model.display)
            // Same rule as the rows (see WidgetRenderer.bindRow): the SYSTEM
            // 复制 button and the body both copy text originals; non-text
            // rows hide the button and the body opens the app.
            when (model.tap) {
                WidgetTap.COPY -> {
                    val copy = WidgetRenderer.copyPendingIntent(context, item.key)
                    views.setViewVisibility(R.id.widget_primary_copy, android.view.View.VISIBLE)
                    views.setOnClickPendingIntent(R.id.widget_primary_copy, copy)
                    views.setOnClickPendingIntent(R.id.widget_primary_body, copy)
                    // Read-screen: kind-level label, never the clip text (UI §7).
                    views.setContentDescription(
                        R.id.widget_primary_body,
                        WidgetGlyphs.kindCopyLabel(item.kind, context),
                    )
                }
                WidgetTap.OPEN -> {
                    views.setViewVisibility(R.id.widget_primary_copy, android.view.View.GONE)
                    views.setOnClickPendingIntent(R.id.widget_primary_body, openApp)
                }
            }
        }
    }
}
