/// Persists a [WidgetSnapshot] and pokes the widgets (widget iteration T-2).
///
/// Failure contract (arch §3.3 / PRD P1-3, P1-1):
///   - a save failure (throw or false) leaves the PREVIOUS snapshot in place
///     and never reaches the caller as an exception;
///   - a refresh failure is swallowed — the snapshot is already persisted and
///     the system-driven onUpdate renders it eventually;
///   - every failure logs one `widget.snapshot` pipeline line; log lines
///     NEVER contain clip content (same discipline as the favorites P1-3).
library;

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';
import 'package:qcopy_app/platform/mobile/widget_snapshot.dart';

/// What happened to one [WidgetSnapshotWriter.write] call.
class WidgetWriteOutcome {
  /// The snapshot JSON reached SharedPreferences and was reported visible.
  final bool saved;

  /// Both widget providers were notified to re-render now.
  final bool refreshed;

  const WidgetWriteOutcome({required this.saved, required this.refreshed});
}

/// The only writer for the widget snapshot — callers (the refresher, T-3)
/// may fire it as often as triggers arrive; each call is independent and
/// idempotent in effect.
class WidgetSnapshotWriter {
  /// Creates the writer. [log] is injectable so tests can observe the
  /// pipeline lines; production defaults to the app's [logPipeline].
  WidgetSnapshotWriter({
    required WidgetGateway gateway,
    void Function(String site, String message)? log,
  }) : _gateway = gateway,
       _log = log ?? _pipelineLog;

  final WidgetGateway _gateway;
  final void Function(String site, String message) _log;

  static void _pipelineLog(String site, String message) =>
      logPipeline(site, message);

  /// Encodes and persists [snapshot], then pokes the widgets. Never throws.
  Future<WidgetWriteOutcome> write(WidgetSnapshot snapshot) async {
    final bool saved;
    try {
      saved = await _gateway.save(snapshot.encode());
    } on Object catch (error) {
      _log('widget.snapshot', 'save failed; previous snapshot kept: $error');
      return const WidgetWriteOutcome(saved: false, refreshed: false);
    }
    if (!saved) {
      _log('widget.snapshot', 'save not confirmed by platform; previous '
          'snapshot kept');
      return const WidgetWriteOutcome(saved: false, refreshed: false);
    }

    try {
      final refreshed = await _gateway.refresh();
      if (!refreshed) {
        _log('widget.snapshot', 'providers not notified; system onUpdate '
            'will catch up');
      }
      return WidgetWriteOutcome(saved: true, refreshed: refreshed);
    } on Object catch (error) {
      _log('widget.snapshot', 'update poke failed: $error');
      return const WidgetWriteOutcome(saved: true, refreshed: false);
    }
  }
}
