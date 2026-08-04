// T-08 / T-F08: PING/PONG heartbeat engine.
//
// Sends a PING every [interval] (default 30s per contract §2.3). Each PING
// with no PONG before the next tick counts as one miss; after [maxMissed]
// (default 3 → 90s) consecutive unanswered PINGs the [onTimeout] callback
// fires once and the engine stops (contract assumption A9).
//
// The engine owns only timing + missed-count bookkeeping (SRP). It hands a
// constructed PING [MessageEnvelope] to the injected [sendPing] callback so
// the caller decides how it reaches the wire (DIP). Receiving a PONG is
// signalled via [onPong], which resets the miss counter.
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';
import 'dart:math';

import '../../data/models/messages/control_payloads.dart';
import '../../data/models/messages/message_envelope.dart';
import '../../data/models/messages/message_type.dart';

/// PING/PONG heartbeat. Contract §2.3 / assumption A9 / T-08.
class Heartbeat {
  /// Creates a heartbeat with the contract defaults (30s interval, 3 misses).
  Heartbeat({
    Duration interval = const Duration(seconds: 30),
    int maxMissed = 3,
  })  : assert(!interval.isNegative, 'interval must be non-negative'),
        assert(maxMissed >= 1, 'maxMissed must be >= 1'),
        _interval = interval,
        _maxMissed = maxMissed;

  final Duration _interval;
  final int _maxMissed;
  final Random _random = Random();

  Timer? _timer;
  void Function(MessageEnvelope)? _sendPing;
  void Function()? _onTimeout;
  int _missed = 0;
  bool _running = false;

  /// Starts the periodic PING cycle.
  ///
  /// [sendPing] receives each constructed PING envelope; [onTimeout] fires
  /// exactly once when [maxMissed] consecutive PINGs go unanswered, after
  /// which the engine is stopped.
  ///
  /// Calling [start] while already running is a no-op (idempotent), so a
  /// double-wire never doubles the PING rate.
  void start({
    required void Function(MessageEnvelope ping) sendPing,
    required void Function() onTimeout,
  }) {
    if (_running) return;
    _running = true;
    _sendPing = sendPing;
    _onTimeout = onTimeout;
    _missed = 0;
    _timer = Timer.periodic(_interval, (_) => _tick());
  }

  /// Records a received PONG — resets the missed counter.
  ///
  /// Safe to call before the first PING (no-op effect on the counter).
  void onPong() {
    _missed = 0;
  }

  /// Stops the cycle and releases the periodic timer.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _running = false;
  }

  /// One periodic tick: emit a PING, count it as unanswered, and trip the
  /// timeout once the miss budget is exhausted.
  void _tick() {
    if (!_running) return;
    _missed++;
    _sendPing?.call(_buildPing());
    if (_missed >= _maxMissed) {
      final cb = _onTimeout;
      stop();
      cb?.call();
    }
  }

  /// Builds a fresh PING envelope (proto v1, unique msg_id, empty payload).
  MessageEnvelope _buildPing() {
    return MessageEnvelope(
      proto: 'v1',
      type: MessageType.ping,
      msgId: _generateMsgId(),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: const PingPongPayload(),
    );
  }

  /// Generates a v4-style UUID for the PING `msg_id`.
  String _generateMsgId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}
