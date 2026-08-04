import '../models/messages/message_envelope.dart';

/// Lifecycle states for a [Transport]. Contract §3.2 / T-F01.
///
/// Valid transitions:
///   idle → connected      (via [Transport.connect])
///   connected → closing   (via [Transport.close])
///   closing → closed      (close completes)
///   idle → closed         (close before connect)
///
/// Once [closed], the transport is terminal — a fresh instance must be created
/// for a new connection.
enum TransportStatus {
  /// No connection has been established yet (initial state).
  idle,

  /// The WebSocket handshake completed; the channel is live.
  connected,

  /// [Transport.close] has been called; teardown is in progress.
  closing,

  /// The transport has been fully shut down (terminal state).
  closed,
}

/// Transport-layer abstraction that shields upper layers from the concrete
/// WebSocket implementation. Contract §3.2 / T-F01.
///
/// Design rationale (DIP/LSP):
/// - Upper layers (AuthHandshaker, CursorReplay, etc.) depend on this abstract
///   interface, never on [WebSocketTransport] directly.
/// - Tests can substitute a fake transport without touching the network (LSP).
/// - The transport is intentionally one-shot: connect once, close once. Reconnect
///   logic lives in the connection-state-machine layer (T-08), which creates a
///   fresh transport per attempt.
abstract class Transport {
  /// Opens the WebSocket connection to [uri].
  ///
  /// Completes once the WS handshake is established (channel `ready` future).
  /// Throws if the connection cannot be established.
  ///
  /// May only be called from [TransportStatus.idle].
  Future<void> connect(Uri uri);

  /// Decoded incoming messages, one [MessageEnvelope] per WS text frame.
  ///
  /// The stream is hot and available before [connect] is called, so callers
  /// can subscribe early. Decode errors (malformed JSON, proto mismatch) appear
  /// as stream errors rather than crashing the transport.
  Stream<MessageEnvelope> get incoming;

  /// Encodes [msg] to JSON and writes it to the wire.
  ///
  /// Throws [FrameTooLargeException] (contract §2.2 / §5.2 MSG_TOO_LARGE) when
  /// the encoded JSON exceeds the 4 MB single-frame ceiling — this is a
  /// client-side guard that prevents the server from closing the connection
  /// with WS close code 1009.
  ///
  /// Throws [StateError] if called when [status] is not [connected].
  void send(MessageEnvelope msg);

  /// Gracefully tears down the connection.
  ///
  /// Transitions through [TransportStatus.closing] before settling on
  /// [TransportStatus.closed]. Safe to call from any status (idempotent).
  Future<void> close();

  /// The current lifecycle state.
  TransportStatus get status;
}
