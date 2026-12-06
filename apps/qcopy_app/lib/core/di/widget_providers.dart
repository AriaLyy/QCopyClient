/// Widget snapshot pipeline providers (widget iteration T-3 wiring).
///
/// The Android home-screen widgets are fed by one live [WidgetRefresher]:
/// the ledger streams + the kernel connection stream funnel into a debounced
/// compose→write pass (arch §3.4). Data truth stays where it already lives —
/// the loaded local store (query at flush time), the session-config slot
/// (paired flag) and the kernel connection status (header dot) — the
/// refresher only asks at the moment it composes.
///
/// Desktop hosts construct these providers harmlessly (the gateway is the
/// only Android-specific piece and the refresher never starts there), so no
/// platform branching is needed at the provider level.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/di/sync_providers.dart'
    show clipLedgerProvider, loadedLocalStoreProvider, loadedSessionConfigProvider;
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';
import 'package:qcopy_app/platform/mobile/widget_snapshot.dart';
import 'package:qcopy_app/services/widget_refresher.dart';
import 'package:qcopy_app/services/widget_snapshot_writer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The production writer over the home_widget gateway.
final widgetSnapshotWriterProvider = Provider<WidgetSnapshotWriter>((ref) {
  return WidgetSnapshotWriter(
    gateway: const HomeWidgetGateway(),
    log: logPipeline,
  );
});

/// Maps the kernel connection state onto the snapshot's status-dot field.
WidgetConnection widgetConnectionOf(ConnectionStatus? status) =>
    switch (status?.state) {
      ConnectionState.online => WidgetConnection.online,
      ConnectionState.reconnecting => WidgetConnection.reconnecting,
      _ => WidgetConnection.offline,
    };

/// The one live refresher (start() is wired by the Android arm of startup).
final widgetRefresherProvider = Provider<WidgetRefresher>((ref) {
  final refresher = WidgetRefresher(
    ledger: ref.watch(clipLedgerProvider),
    writer: ref.watch(widgetSnapshotWriterProvider),
    loadItems: () async {
      final store = ref.read(loadedLocalStoreProvider);
      // Widget order (PRD A8) mirrors the in-app list head: favorites
      // first, then the newest unpinned — each half in server_ts order.
      // getRecentWithFavorites merges by time, so re-split here; the
      // composer preserves this order verbatim. Stores without the
      // favorite capability (test fakes) degrade to an empty snapshot.
      if (store == null || store is! FavoriteStore) {
        return const <RecentItem>[];
      }
      final rows = await (store as FavoriteStore).getRecentWithFavorites(
        unpinnedLimit: WidgetSnapshot.kMaxItems,
        favoriteLimit: WidgetSnapshot.kMaxItems,
      );
      return [
        ...rows.where((row) => row.pinned),
        ...rows.where((row) => !row.pinned),
      ];
    },
    readPaired: () => ref.read(loadedSessionConfigProvider) != null,
    readConnection: () =>
        widgetConnectionOf(ref.read(liveConnectionStatusProvider).valueOrNull),
    connectionChanges: ref
        .watch(connectionStatusStreamProvider)
        .map(widgetConnectionOf),
    log: logPipeline,
  );
  ref.onDispose(refresher.dispose);
  return refresher;
});
