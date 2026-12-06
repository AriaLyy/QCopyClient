package dev.qcopy.qcopy_app.widget

import androidx.annotation.ColorRes
import dev.qcopy.qcopy_app.R

/// Semantic tokens → Android resources (T-5).
///
/// The ONLY class that knows resource ids. The mapper speaks in
/// [WidgetItemKind]/[WidgetDot] semantics; this object translates so the
/// provider stays a thin shell (arch §3.1, SOLID LoD).
object WidgetGlyphs {

    fun kindIcon(kind: WidgetItemKind): Int = when (kind) {
        WidgetItemKind.IMAGE -> R.drawable.widget_ic_image
        WidgetItemKind.DOCUMENT -> R.drawable.widget_ic_document
        WidgetItemKind.ARCHIVE -> R.drawable.widget_ic_archive
        WidgetItemKind.OTHER -> R.drawable.widget_ic_other
        // Text rows carry no leading icon (UI §5) — the provider hides it.
        WidgetItemKind.TEXT -> R.drawable.widget_ic_other
    }

    fun kindColorRes(kind: WidgetItemKind): Int = when (kind) {
        WidgetItemKind.IMAGE -> R.color.widget_kind_image
        WidgetItemKind.DOCUMENT -> R.color.widget_kind_document
        WidgetItemKind.ARCHIVE -> R.color.widget_kind_archive
        else -> R.color.widget_text_tertiary
    }

    @ColorRes
    fun dotColor(dot: WidgetDot): Int = when (dot) {
        WidgetDot.GREEN -> R.color.widget_dot_online
        WidgetDot.AMBER -> R.color.widget_dot_reconnecting
        WidgetDot.RED -> R.color.widget_dot_offline
    }

    /// Read-screen label for the row body — kind-level only, NEVER the clip
    /// content (旁泄 risk; same discipline as the pipeline log, UI §7).
    fun kindCopyLabel(kind: WidgetItemKind, context: android.content.Context): String =
        when (kind) {
            WidgetItemKind.TEXT -> context.getString(R.string.widget_a11y_copy_text)
            WidgetItemKind.IMAGE -> context.getString(R.string.widget_a11y_copy_image)
            else -> context.getString(R.string.widget_a11y_copy_file)
        }
}
