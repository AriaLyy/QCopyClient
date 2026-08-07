/// Immutable connection-status snapshot consumed by UI/tray layers (T-19).
///
/// Wraps the synchronous [ConnectionStateMachine] state with the transient
/// reconnection progress (attempt counter + seconds to the next retry) that
/// the tray tooltip needs (UI design §4.2/§4.3, AC-T19-3).
///
/// This file is pure Dart (zero host-framework dependency).
library;

import 'package:meta/meta.dart';

import '../../data/connection/connection_state_machine.dart';
import '../../platform/tray_interface.dart';

/// A point-in-time view of the connection lifecycle for display consumers.
@immutable
class ConnectionStatus {
  /// Creates a status snapshot.
  const ConnectionStatus({
    required this.state,
    this.reconnectAttempt = 0,
    this.secondsToNextRetry,
  });

  /// Offline snapshot (initial / default).
  const ConnectionStatus.offline()
      : state = ConnectionState.offline,
        reconnectAttempt = 0,
        secondsToNextRetry = null;

  /// Current connection lifecycle state.
  final ConnectionState state;

  /// Zero-based consecutive reconnect failures since the last reset.
  final int reconnectAttempt;

  /// Seconds remaining until the next reconnect attempt, when reconnecting.
  /// `null` outside the [ConnectionState.reconnecting] state.
  final int? secondsToNextRetry;

  /// Maps this status to the tray status dot (spec §7.7 / AC-T19-1).
  ///
  /// [ConnectionState.needsPairing] maps to [TrayState.pairing]; the tray
  /// controller additionally shows a brief red dot + toast before navigating
  /// to the pairing guide (AC-T19-4).
  TrayState toTrayState() {
    switch (state) {
      case ConnectionState.online:
        return TrayState.online;
      case ConnectionState.reconnecting:
        return TrayState.reconnecting;
      case ConnectionState.offline:
        return TrayState.offline;
      case ConnectionState.needsPairing:
        return TrayState.pairing;
    }
  }

  /// Returns a copy with the given fields replaced.
  ConnectionStatus copyWith({
    ConnectionState? state,
    int? reconnectAttempt,
    int? secondsToNextRetry,
  }) {
    return ConnectionStatus(
      state: state ?? this.state,
      reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
      secondsToNextRetry: secondsToNextRetry ?? this.secondsToNextRetry,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionStatus &&
          state == other.state &&
          reconnectAttempt == other.reconnectAttempt &&
          secondsToNextRetry == other.secondsToNextRetry;

  @override
  int get hashCode =>
      Object.hash(state, reconnectAttempt, secondsToNextRetry);

  @override
  String toString() =>
      'ConnectionStatus(state: $state, attempt: $reconnectAttempt, '
      'nextRetry: ${secondsToNextRetry}s)';
}
