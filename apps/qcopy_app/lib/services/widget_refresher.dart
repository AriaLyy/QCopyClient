/// Live-period widget refresh pipeline (widget iteration T-3).
///
/// Everything that can change what the widgets show — a clip landing, a
/// favorite flip, a removal, a connection-state flip, start-up itself — is
/// funneled into ONE debounced compose→write pass (arch §3.4). The debounce
/// exists because sync bursts land as several ledger events within a few
/// milliseconds; the widgets only need the end state, not each step.
///
/// The refresher owns NO data: it asks [loadItems]/[readPaired]/
/// [readConnection] at flush time so the wiring (di/widget_providers.dart)
/// decides where the truth lives (the loaded store, the session config slot,
/// the kernel connection stream). A missing store degrades to an empty item
/// list — the widget then renders its empty/unpaired state.
library;

import 'dart:async';

import 'package:qcopy_app/services/clip_ledger.dart' show ClipLanded, ClipLedger;
import 'package:qcopy_app/platform/mobile/widget_snapshot.dart';
import 'package:qcopy_app/services/widget_snapshot_writer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class WidgetRefresher {
  /// Creates the refresher. [log] is injectable for tests; production uses
  /// the app pipeline logger (wired in the DI provider).
  WidgetRefresher({
    required ClipLedger ledger,
    required WidgetSnapshotWriter writer,
    required Future<List<RecentItem>> Function() loadItems,
    required bool Function() readPaired,
    required WidgetConnection Function() readConnection,
    Stream<WidgetConnection>? connectionChanges,
    this.debounce = const Duration(milliseconds: 300),
    void Function(String site, String message)? log,
  })  : _ledger = ledger,
        _writer = writer,
        _loadItems = loadItems,
        _readPaired = readPaired,
        _readConnection = readConnection,
        _connectionChanges = connectionChanges,
        _log = log;

  final ClipLedger _ledger;
  final WidgetSnapshotWriter _writer;
  final Future<List<RecentItem>> Function() _loadItems;
  final bool Function() _readPaired;
  final WidgetConnection Function() _readConnection;
  final Stream<WidgetConnection>? _connectionChanges;
  final Duration debounce;
  final void Function(String site, String message)? _log;

  StreamSubscription<ClipLanded>? _landed;
  StreamSubscription<RecentItem>? _favorites;
  StreamSubscription<String>? _removals;
  StreamSubscription<WidgetConnection>? _connection;
  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  int _pendingTriggers = 0;
  String _lastReason = '';

  /// Subscribes every trigger source and fires the initial write (the
  /// widgets must show something right after launch). Idempotent: a second
  /// start() is a no-op so re-apply paths can't double-subscribe.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    _landed = _ledger.stream.listen((_) => _schedule('clip landed'));
    _favorites = _ledger.favorites.listen((_) => _schedule('favorite changed'));
    _removals = _ledger.removals.listen((_) => _schedule('clip removed'));
    _connection =
        _connectionChanges?.listen((_) => _schedule('connection changed'));
    _schedule('startup');
  }

  void _schedule(String reason) {
    if (_disposed) return;
    _pendingTriggers += 1;
    _lastReason = reason;
    _timer?.cancel();
    _timer = Timer(debounce, _flush);
  }

  Future<void> _flush() async {
    _timer = null;
    final reason = _lastReason;
    final triggers = _pendingTriggers;
    _pendingTriggers = 0;
    try {
      final items = await _loadItems();
      final snapshot = WidgetSnapshotComposer.compose(
        items: items,
        paired: _readPaired(),
        connection: _readConnection(),
      );
      final outcome = await _writer.write(snapshot);
      _log?.call(
        'widget.refresh',
        '$reason x$triggers -> saved=${outcome.saved} '
        'refreshed=${outcome.refreshed} items=${items.length}',
      );
    } on Object catch (error) {
      // The writer never throws; this guards the load/compose seams so one
      // bad query can't kill the refresher for the rest of the run.
      _log?.call('widget.refresh', '$reason x$triggers failed: $error');
    }
  }

  /// Cancels every subscription and any pending flush. Safe to call twice;
  /// a disposed refresher never writes again.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    unawaited(_landed?.cancel());
    unawaited(_favorites?.cancel());
    unawaited(_removals?.cancel());
    unawaited(_connection?.cancel());
  }
}
