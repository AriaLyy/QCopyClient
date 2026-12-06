package dev.qcopy.qcopy_app.widget

import org.json.JSONArray
import org.json.JSONObject

/// The widget snapshot contract, Kotlin side (widget iteration T-4).
///
/// Source of truth: docs/design/arch-client-widget-2026-12.md §3.2 — this is
/// the JSON the Dart side ([`WidgetSnapshot.encode`]) writes into the
/// home_widget SharedPreferences (key "widget_snapshot"). Both sides must
/// agree on the shape; the `schema` field lets this reader discard shapes it
/// does not know instead of guessing.
///
/// Pure layer on purpose (zero android.* imports): parsing runs on org.json,
/// which the Android runtime provides in production and the unit-test
/// classpath provides via `testImplementation("org.json:json:…")`.

/// Last-known connection state for the header status dot. Lenient by
/// design: an unknown string degrades to OFFLINE (the dot is cosmetic and
/// must never invalidate an otherwise fine snapshot).
enum class WidgetConnection {
    ONLINE,
    RECONNECTING,
    OFFLINE,
}

/// Presentation kind of one item. Unknown kinds map to OTHER so a future
/// kind added on the Dart side degrades to the generic glyph instead of
/// being dropped.
enum class WidgetItemKind {
    TEXT,
    IMAGE,
    DOCUMENT,
    ARCHIVE,
    OTHER,
}

/// One landed clip as the widget renders and copies it.
data class WidgetSnapshotItem(
    val key: String,
    val kind: WidgetItemKind,
    /** Full original text (TEXT kind only); null past the Dart-side budget. */
    val text: String?,
    /** File name (DOCUMENT/ARCHIVE/OTHER kinds only). */
    val name: String?,
    /** True when [text] was dropped for exceeding the Dart-side byte budget. */
    val truncated: Boolean,
)

data class WidgetSnapshot(
    val paired: Boolean,
    val connection: WidgetConnection,
    /** Items in final display order (already favorites-first upstream). */
    val items: List<WidgetSnapshotItem>,
)

/// Parse outcome. [Invalid] means "render the empty state" — corruption,
/// a never-written key, or an unsupported schema must never crash the
/// provider (PRD AC-6 / arch §3.8).
sealed interface WidgetSnapshotResult {
    data class Ok(val snapshot: WidgetSnapshot) : WidgetSnapshotResult

    data object Invalid : WidgetSnapshotResult
}

object WidgetSnapshotParser {
    const val SUPPORTED_SCHEMA = 1

    fun parse(raw: String?): WidgetSnapshotResult {
        if (raw.isNullOrBlank()) return WidgetSnapshotResult.Invalid
        return try {
            val root = JSONObject(raw)
            if (root.optInt("schema", -1) != SUPPORTED_SCHEMA) {
                return WidgetSnapshotResult.Invalid
            }
            val items = buildList {
                val array = root.optJSONArray("items") ?: JSONArray()
                for (i in 0 until array.length()) {
                    val entry = array.optJSONObject(i) ?: continue
                    val key = entry.optString("key", "")
                    // A keyless entry cannot be looked up on tap — skip it
                    // rather than shipping a dead row.
                    if (key.isEmpty()) continue
                    add(
                        WidgetSnapshotItem(
                            key = key,
                            kind = kindFrom(entry.optString("kind", "other")),
                            text = entry.optStringOrNull("text"),
                            name = entry.optStringOrNull("name"),
                            truncated = entry.optBoolean("truncated", false),
                        ),
                    )
                }
            }
            val connection = when (root.optString("connection", "offline")) {
                "online" -> WidgetConnection.ONLINE
                "reconnecting" -> WidgetConnection.RECONNECTING
                else -> WidgetConnection.OFFLINE
            }
            WidgetSnapshotResult.Ok(
                WidgetSnapshot(
                    paired = root.optBoolean("paired", false),
                    connection = connection,
                    items = items,
                ),
            )
        } catch (_: Exception) {
            // org.json throws JSONException on malformed input; catch-all so
            // ANY surprise in the contract stays a rendered empty state.
            WidgetSnapshotResult.Invalid
        }
    }

    private fun kindFrom(raw: String): WidgetItemKind = when (raw) {
        "text" -> WidgetItemKind.TEXT
        "image" -> WidgetItemKind.IMAGE
        "document" -> WidgetItemKind.DOCUMENT
        "archive" -> WidgetItemKind.ARCHIVE
        else -> WidgetItemKind.OTHER
    }

    private fun JSONObject.optStringOrNull(name: String): String? =
        if (has(name)) optString(name) else null
}
