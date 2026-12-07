package dev.qcopy.qcopy_app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import android.widget.RemoteViews
import android.widget.Toast
import androidx.annotation.LayoutRes
import dev.qcopy.qcopy_app.R

/// The shared widget shell logic (T-5; W2's provider reuses it in T-6 via
/// the public row-binding and intent helpers — T-6 never modifies this file).
///
/// Responsibilities: read the snapshot (home_widget prefs), render one
/// provider instance via the T-4 mapper, wire the dual hot zones (PRD P0-3)
/// and answer copy taps OUTSIDE the Flutter engine (PRD AC-3). Failures are
/// contained: a corrupt/missing snapshot renders the empty state; a copy
/// failure logs and never crashes (arch §3.8).
object WidgetRenderer {
    const val TAG = "qcopy_widget"

    /// The prefs file home_widget 0.10.0 owns (HomeWidgetPlugin.PREFERENCES,
    /// internal to the plugin AAR — the literal here is pinned by the
    /// Dart-side bridge contract test in feature/112).
    const val SNAPSHOT_PREFS = "HomeWidgetPreferences"

    const val ACTION_COPY = "dev.qcopy.qcopy_app.widget.ACTION_COPY"
    const val ACTION_REFRESH = "dev.qcopy.qcopy_app.widget.ACTION_REFRESH"
    const val EXTRA_KEY = "widget_key"

    /// Localized labels the pure entry model needs (resources at bind time).
    fun labels(context: Context) = WidgetLabels(
        image = context.getString(R.string.widget_kind_image),
        oversize = context.getString(R.string.widget_oversize),
    )

    // -- snapshot access ---------------------------------------------------

    fun readSnapshot(context: Context): WidgetSnapshot? {
        val prefs = context.getSharedPreferences(SNAPSHOT_PREFS, Context.MODE_PRIVATE)
        val raw = prefs.getString("widget_snapshot", null) ?: return null
        val result = WidgetSnapshotParser.parse(raw)
        return (result as? WidgetSnapshotResult.Ok)?.snapshot
    }

    // -- rendering ---------------------------------------------------------

    /// Visible row count from the widget's current min height (dp), capped by
    /// the mapper's hard limit. A resize triggers onUpdate → re-render.
    fun listRowCount(manager: AppWidgetManager, appWidgetId: Int): Int {
        val options = manager.getAppWidgetOptions(appWidgetId)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        return WidgetRowBudget.listRows(height)
    }

    fun renderListWidget(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
    ) {
        val snapshot = readSnapshot(context)
        val presentation = WidgetSnapshotMapper.presentList(
            snapshot,
            maxRows = listRowCount(manager, appWidgetId),
        )
        manager.updateAppWidget(appWidgetId, render(context, presentation, R.layout.widget_list))
    }

    /// Builds the RemoteViews for one W1 instance from a presentation.
    /// W2 (T-6) passes its own layout and binds its primary zone itself,
    /// reusing [bindRow] and the intent helpers below.
    fun render(
        context: Context,
        presentation: WidgetPresentation,
        @LayoutRes layoutRes: Int,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, layoutRes)
        val openApp = openAppPendingIntent(context)

        // Header: status dot (last-known state, UI §2) + open-app hot zone.
        // The dot is an ImageView and swaps its drawable — a bare View is
        // outside some launchers' widget view whitelist (WidgetLayoutCompatTest).
        views.setImageViewResource(
            R.id.widget_status_dot,
            when (presentation.dot) {
                WidgetDot.GREEN -> R.drawable.widget_dot_green
                WidgetDot.AMBER -> R.drawable.widget_dot_amber
                WidgetDot.RED -> R.drawable.widget_dot_red
            },
        )
        views.setOnClickPendingIntent(R.id.widget_header, openApp)
        // Refresh pill (round 6): top-right; its own PendingIntent wins
        // over the header's open-app tap.
        views.setOnClickPendingIntent(R.id.widget_refresh, refreshPendingIntent(context))

        val empty = presentation.state != WidgetState.READY
        views.setViewVisibility(R.id.widget_rows, if (empty) android.view.View.GONE else android.view.View.VISIBLE)
        views.setViewVisibility(R.id.widget_empty, if (empty) android.view.View.VISIBLE else android.view.View.GONE)
        if (empty) {
            val title = if (presentation.state == WidgetState.UNPAIRED) {
                R.string.widget_unpaired_title
            } else {
                R.string.widget_empty_title
            }
            val body = if (presentation.state == WidgetState.UNPAIRED) {
                R.string.widget_unpaired_body
            } else {
                R.string.widget_empty_body
            }
            views.setTextViewText(R.id.widget_empty_title, context.getString(title))
            views.setTextViewText(R.id.widget_empty_body, context.getString(body))
            // AC-7/AC-8: tapping anywhere on an empty/unpaired widget opens
            // the app.
            views.setOnClickPendingIntent(R.id.widget_root, openApp)
            return views
        }

        for (item in presentation.rows) {
            val row = RemoteViews(context.packageName, R.layout.view_widget_row)
            bindRow(context, row, item, openApp)
            views.addView(R.id.widget_rows, row)
        }
        return views
    }

    /// Binds one entry into [row] — any layout carrying the shared row ids
    /// (`widget_row_body` / `widget_row_icon` / `widget_row_text` /
    /// `widget_row_copy`): the W1 48dp row and W2's 40dp sub row.
    ///
    /// Tap rules (device feedback 2026-12-07, round 5 — user decision):
    /// the 复制 button is the ONLY copy control; tapping the item CONTENT
    /// opens the app, on every row. TEXT rows additionally show the copy
    /// button; non-text rows have nothing to copy — the button hides and
    /// the whole row opens the app. (Supersedes PRD P0-3 content=copy /
    /// AC-4 badge=open; recorded in the acceptance doc.)
    fun bindRow(
        context: Context,
        row: RemoteViews,
        item: WidgetSnapshotItem,
        openApp: PendingIntent,
    ) {
        val model = WidgetEntryMapper.of(item, labels(context))
        row.setViewVisibility(
            R.id.widget_row_icon,
            if (model.showsKindIcon) android.view.View.VISIBLE else android.view.View.GONE,
        )
        if (model.showsKindIcon) {
            row.setImageViewResource(R.id.widget_row_icon, WidgetGlyphs.kindIcon(item.kind))
            row.setInt(
                R.id.widget_row_icon,
                "setColorFilter",
                context.getColor(WidgetGlyphs.kindColorRes(item.kind)),
            )
        }
        row.setTextViewText(R.id.widget_row_text, model.display)

        // The content zone ALWAYS opens the app (round-5 decision); a11y
        // announces the destination, never the clipboard content (UI §7).
        row.setOnClickPendingIntent(R.id.widget_row_body, openApp)
        row.setContentDescription(
            R.id.widget_row_body,
            context.getString(R.string.widget_a11y_open),
        )
        when (model.tap) {
            WidgetTap.COPY ->
                row.setOnClickPendingIntent(
                    R.id.widget_row_copy,
                    copyPendingIntent(context, item.key),
                )
            WidgetTap.OPEN -> row.setViewVisibility(R.id.widget_row_copy, android.view.View.GONE)
        }
    }

    // -- intents -----------------------------------------------------------

    fun openAppPendingIntent(context: Context): PendingIntent {
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun copyPendingIntent(context: Context, key: String): PendingIntent {
        val intent = Intent(context, QCopyListWidgetProvider::class.java).apply {
            action = ACTION_COPY
            putExtra(EXTRA_KEY, key)
            // Distinct data URIs keep the per-key PendingIntent slots apart.
            data = Uri.parse("qcopy://widget/$key")
        }
        return PendingIntent.getBroadcast(
            context,
            key.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun refreshPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, QCopyListWidgetProvider::class.java).apply {
            action = ACTION_REFRESH
            data = Uri.parse("qcopy://widget/refresh")
        }
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /// Refresh pill (device feedback round 6): re-renders EVERY instance of
    /// BOTH providers from the CURRENT snapshot. Honest scope: the prefs
    /// snapshot is the freshest data that can exist while the app is gone
    /// (PRD A5 snapshot-is-truth), and when the app is alive it live-updates
    /// the widgets on its own (T-3 debounce) — so the pill re-draws from
    /// prefs (fixing launcher-side staleness) and cannot invent newer data
    /// on its own. Round 11: toasts 「已刷新」 so the tap has visible
    /// feedback even when the content was already current (device evidence:
    /// refresh ok in logcat while the screen showed no change). Never
    /// throws to the system.
    fun refreshAll(context: Context) {
        try {
            val manager = AppWidgetManager.getInstance(context)
            var count = 0
            for (id in manager.getAppWidgetIds(ComponentName(context, QCopyListWidgetProvider::class.java))) {
                renderListWidget(context, manager, id)
                count += 1
            }
            for (id in manager.getAppWidgetIds(ComponentName(context, QCopyHybridWidgetProvider::class.java))) {
                QCopyHybridWidgetProvider.render(context, manager, id)
                count += 1
            }
            Toast.makeText(context, R.string.widget_refreshed, Toast.LENGTH_SHORT).show()
            Log.i(TAG, "refresh ok ids=$count")
        } catch (e: Exception) {
            Log.i(TAG, "refresh failed: $e")
        }
    }

    // -- tap handling ------------------------------------------------------

    /// Answers ACTION_COPY outside the Flutter engine: look the entry up by
    /// key in the CURRENT snapshot, write the full original to the system
    /// clipboard, toast, log. Falls back to opening the app when the text is
    /// gone (over-budget entry, or the snapshot moved under the tap —
    /// arch §3.8). NEVER throws to the system.
    fun handleCopy(context: Context, key: String?) {
        if (key.isNullOrEmpty()) return
        try {
            val snapshot = readSnapshot(context)
            val item = snapshot?.items?.firstOrNull { it.key == key }
            val text = item?.text
            if (text == null) {
                Log.i(TAG, "copy fallback to app (no text for key; moved or over budget)")
                openAppPendingIntent(context).send()
                return
            }
            val clipboard = context.getSystemService(ClipboardManager::class.java)
            clipboard.setPrimaryClip(ClipData.newPlainText("QCopy", text))
            Toast.makeText(context, R.string.widget_copied, Toast.LENGTH_SHORT).show()
            Log.i(TAG, "copy ok chars=${text.length}")
        } catch (e: Exception) {
            Log.i(TAG, "copy failed: $e")
        }
    }
}
