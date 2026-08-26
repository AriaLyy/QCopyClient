/// T-37 (AC-T37-W5): production TCP connection probe for the settings
/// "test connection" action.
///
/// Probes the hub with a plain TCP connect (`Socket.connect`, 5s budget)
/// and classifies the outcome; raw OS error messages never leave this file —
/// the UI receives a status/token and maps it to localized copy (see
/// `localizeTestFailReason` in settings_providers.dart). The socket
/// connector is injectable so tests run without real I/O.
library;

import 'dart:async';
import 'dart:io';

import 'package:qcopy_mobile/services/app_startup.dart' show parseHubAddress;

/// Terminal classification of one probe.
enum TcpProbeStatus {
  /// The TCP connect succeeded (latency measured).
  ok,

  /// The connect budget expired.
  timeout,

  /// The host is reachable but nothing listens on the port (ECONNREFUSED).
  refused,

  /// The host/route is unreachable, or an unrecognized socket error.
  unreachable,

  /// The address could not be parsed (no socket was opened).
  invalid,
}

/// Outcome of one probe.
class TcpProbeResult {
  /// Creates a result.
  const TcpProbeResult({required this.status, this.latencyMs});

  /// Terminal classification.
  final TcpProbeStatus status;

  /// Measured connect latency (success only).
  final int? latencyMs;
}

/// Socket-connector seam — production opens and immediately closes a TCP
/// connection ([Socket.connect] + destroy; a probe never leaves sockets
/// around).
typedef HubSocketConnector =
    Future<void> Function(String host, int port, Duration timeout);

Future<void> _systemConnect(
  String host,
  int port,
  Duration timeout,
) async {
  final socket = await Socket.connect(host, port, timeout: timeout);
  socket.destroy();
}

/// Production hub prober.
class TcpConnectionTester {
  /// Creates a tester.
  ///
  /// [connect] defaults to the system TCP connect; tests inject a double.
  const TcpConnectionTester({
    HubSocketConnector connect = _systemConnect,
    Duration timeout = const Duration(seconds: 5),
  })  : _connect = connect,
        _timeout = timeout;

  final HubSocketConnector _connect;
  final Duration _timeout;

  /// Probes `hostPort` (`host:port` or `[v6]:port`).
  Future<TcpProbeResult> probe(String hostPort) async {
    final address = parseHubAddress(hostPort);
    if (address == null) {
      return const TcpProbeResult(status: TcpProbeStatus.invalid);
    }
    final stopwatch = Stopwatch()..start();
    try {
      await _connect(address.host, address.port, _timeout);
    } on Object catch (error) {
      return TcpProbeResult(status: classifySocketError(error));
    }
    stopwatch.stop();
    return TcpProbeResult(
      status: TcpProbeStatus.ok,
      latencyMs: stopwatch.elapsedMilliseconds,
    );
  }
}

/// Classifies a connector error into a probe status (pure).
///
/// ECONNREFUSED errno differs per platform — Linux 111, macOS 61, Windows
/// 10061; all three mean "reachable but not listening".
TcpProbeStatus classifySocketError(Object error) {
  if (error is TimeoutException) return TcpProbeStatus.timeout;
  if (error is SocketException) {
    final message = error.message.toLowerCase();
    if (message.contains('timed out') || message.contains('timeout')) {
      return TcpProbeStatus.timeout;
    }
    final code = error.osError?.errorCode;
    const refusedCodes = {111, 61, 10061};
    if (code != null && refusedCodes.contains(code)) {
      return TcpProbeStatus.refused;
    }
  }
  return TcpProbeStatus.unreachable;
}
