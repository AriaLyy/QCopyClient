/// Connection-status provider seam (T-19).
///
/// qcopy_sync exposes [connectionStatusStreamProvider] as the observable the
/// tray controller (and later the settings window status bar) subscribes to.
/// The connection orchestrator (a future task) overrides this provider with a
/// live stream fed by [ConnectionStateMachine] + [ReconnectBackoff].
///
/// Until the orchestrator lands, the default emits a single offline snapshot
/// so the tray shows a sensible initial state.
///
/// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';

import 'package:riverpod/riverpod.dart';

import '../states/connection_status.dart';

/// Observable stream of [ConnectionStatus] snapshots for UI/tray consumers.
///
/// Exposed as a `Provider<Stream<...>>` (not a `StreamProvider`) so consumers
/// like the tray controller manage their own subscription lifecycle.
///
/// Override this in the desktop app once the connection orchestrator is wired
/// (it bridges [ConnectionStateMachine.stateStream] + backoff timing into
/// status snapshots). The default emits a single offline snapshot.
final connectionStatusStreamProvider = Provider<Stream<ConnectionStatus>>((ref) {
  final controller = StreamController<ConnectionStatus>.broadcast();
  // Default placeholder: emit an offline snapshot, then stay open so the
  // orchestrator (future) can feed live snapshots onto the same controller.
  controller.add(const ConnectionStatus.offline());
  ref.onDispose(controller.close);
  return controller.stream;
});
