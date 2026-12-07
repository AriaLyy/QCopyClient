package dev.qcopy.qcopy_app.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle

/// W1「最近列表」AppWidgetProvider (T-5).
///
/// A thin shell: rendering goes through [WidgetRenderer] (shared with W2),
/// copy taps come back here as ACTION_COPY broadcasts. The provider is NOT
/// exported — PendingIntents created by this app carry the app's own
/// identity, so only our widget taps and the system's APPWIDGET_UPDATE
/// ever arrive here.
class QCopyListWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            WidgetRenderer.renderListWidget(context, manager, id)
        }
    }

    /// Resize (and other option changes) re-render with the new row budget.
    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        WidgetRenderer.renderListWidget(context, manager, appWidgetId)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            WidgetRenderer.ACTION_COPY -> {
                // goAsync: the prefs read + clipboard write must outlive
                // onReceive's synchronous return.
                val pending = goAsync()
                try {
                    WidgetRenderer.handleCopy(context, intent.getStringExtra(WidgetRenderer.EXTRA_KEY))
                } finally {
                    pending.finish()
                }
            }
            WidgetRenderer.ACTION_REFRESH -> {
                // Refresh pill (round 6): re-render every instance of both
                // providers from the current snapshot.
                val pending = goAsync()
                try {
                    WidgetRenderer.refreshAll(context)
                } finally {
                    pending.finish()
                }
            }
        }
    }
}
