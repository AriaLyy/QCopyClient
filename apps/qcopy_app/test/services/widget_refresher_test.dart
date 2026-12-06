import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';
import 'package:qcopy_app/services/clip_ledger.dart' show ClipLanded, ClipLedger;
import 'package:qcopy_app/platform/mobile/widget_snapshot.dart';
import 'package:qcopy_app/services/widget_refresher.dart';
import 'package:qcopy_app/services/widget_snapshot_writer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Gated tests for the live-period widget refresher (T-3, issue #113).
///
/// Contract (arch §3.4 / PRD P0-4, AC-5/14/15): the ledger streams (landed /
/// favorites / removals), connection changes and start-up all funnel into
/// ONE 300 ms debounced compose→write pass; dispose cancels pending work;
/// start() is idempotent. A missing store degrades to an empty snapshot —
/// the widget then renders its own empty/unpaired state.

/// Local gateway double (records every save for assertions).
class _RecordingGateway implements WidgetGateway {
  final saves = <String>[];
  var refreshCount = 0;

  @override
  Future<bool> save(String snapshotJson) async {
    saves.add(snapshotJson);
    return true;
  }

  @override
  Future<bool> refresh() async {
    refreshCount += 1;
    return true;
  }
}

RecentItem _textItem(String key, {bool pinned = false}) => RecentItem(
      dedupHash: key,
      type: ClipItemType.text,
      serverTs: 1,
      clientTs: 1,
      payload: 'content',
      pinned: pinned,
    );

ClipLedger _ledger() => ClipLedger();

WidgetRefresher _refresher(
  ClipLedger ledger, {
  required _RecordingGateway gateway,
  List<RecentItem> Function()? items,
  bool paired = true,
  WidgetConnection connection = WidgetConnection.offline,
  Stream<WidgetConnection>? connectionChanges,
}) => WidgetRefresher(
      ledger: ledger,
      writer: WidgetSnapshotWriter(gateway: gateway),
      loadItems: () async => items?.call() ?? const <RecentItem>[],
      readPaired: () => paired,
      readConnection: () => connection,
      connectionChanges: connectionChanges,
    );

void main() {
  test('start-up and a landed clip produce exactly one debounced write (AC-5)',
      () {
    fakeAsync((async) {
      final ledger = _ledger();
      final gateway = _RecordingGateway();
      // A mutable stand-in for the local store the loadItems query reads.
      final store = <RecentItem>[_textItem('${'a' * 64}')];
      final refresher = _refresher(
        ledger,
        gateway: gateway,
        items: () => List.of(store),
      );

      refresher.start();
      async.elapse(const Duration(milliseconds: 300));
      expect(gateway.saves, hasLength(1), reason: 'start-up writes once');

      unawaited(
        ledger.record(_textItem('${'b' * 64}')).then(
              ( _) => store.add(_textItem('${'b' * 64}')),
            ),
      );
      async.elapse(const Duration(milliseconds: 300));
      expect(gateway.saves, hasLength(2));
      expect(gateway.saves.last, contains('${'b' * 64}'));

      refresher.dispose();
    });
  });

  test('bursts across all three ledger streams coalesce into one write', () {
    fakeAsync((async) {
      final ledger = _ledger();
      final gateway = _RecordingGateway();
      final refresher = _refresher(ledger, gateway: gateway);

      refresher.start();
      async.elapse(const Duration(milliseconds: 300));
      final baseline = gateway.saves.length;

      unawaited(ledger.record(_textItem('${'c' * 64}')));
      ledger.emitFavorite(_textItem('${'d' * 64}', pinned: true));
      ledger.emitRemoval('${'e' * 64}');

      // Halfway through the window a second trigger lands — still coalesced.
      async.elapse(const Duration(milliseconds: 150));
      unawaited(ledger.record(_textItem('${'f' * 64}')));
      async.elapse(const Duration(milliseconds: 300));

      expect(gateway.saves.length, baseline + 1,
          reason: 'a burst is one compose→write pass');

      refresher.dispose();
    });
  });

  test('a favorite change and a removal each trigger a refresh (AC-14/15)',
      () {
    fakeAsync((async) {
      final ledger = _ledger();
      final gateway = _RecordingGateway();
      final refresher = _refresher(ledger, gateway: gateway);

      refresher.start();
      async.elapse(const Duration(milliseconds: 300));
      final baseline = gateway.saves.length;

      ledger.emitFavorite(_textItem('${'1' * 64}', pinned: true));
      async.elapse(const Duration(milliseconds: 300));
      expect(gateway.saves.length, baseline + 1);

      ledger.emitRemoval('${'2' * 64}');
      async.elapse(const Duration(milliseconds: 300));
      expect(gateway.saves.length, baseline + 2);

      refresher.dispose();
    });
  });

  test('connection changes re-write with the new state (AC-17 source)', () {
    fakeAsync((async) {
      final ledger = _ledger();
      final gateway = _RecordingGateway();
      final changes = StreamController<WidgetConnection>.broadcast();
      var connection = WidgetConnection.offline;
      final refresher = WidgetRefresher(
        ledger: ledger,
        writer: WidgetSnapshotWriter(gateway: gateway),
        loadItems: () async => [_textItem('${'9' * 64}')],
        readPaired: () => true,
        readConnection: () => connection,
        connectionChanges: changes.stream,
      );

      refresher.start();
      async.elapse(const Duration(milliseconds: 300));

      connection = WidgetConnection.reconnecting;

      changes.add(WidgetConnection.reconnecting);
      async.elapse(const Duration(milliseconds: 300));

      expect(gateway.saves.last, contains('"connection":"reconnecting"'));

      refresher.dispose();
      unawaited(changes.close());
    });
  });

  test('dispose cancels pending work; double start stays single-shot', () {
    fakeAsync((async) {
      final ledger = _ledger();
      final gateway = _RecordingGateway();
      final refresher = _refresher(ledger, gateway: gateway);

      refresher.start();
      refresher.start();
      async.elapse(const Duration(milliseconds: 300));
      expect(gateway.saves, hasLength(1),
          reason: 'double start must not double-subscribe');

      unawaited(ledger.record(_textItem('${'7' * 64}')));
      refresher.dispose();
      async.elapse(const Duration(milliseconds: 300));
      expect(gateway.saves, hasLength(1),
          reason: 'a disposed refresher never writes');
    });
  });

  test('a missing store degrades to an empty snapshot with the paired flag',
      () {
    fakeAsync((async) {
      final ledger = _ledger();
      final gateway = _RecordingGateway();
      final refresher = _refresher(ledger, gateway: gateway, paired: false);

      refresher.start();
      async.elapse(const Duration(milliseconds: 300));

      expect(gateway.saves, hasLength(1));
      expect(gateway.saves.single, contains('"paired":false'));
      expect(gateway.saves.single, contains('"items":[]'));

      refresher.dispose();
    });
  });
}
