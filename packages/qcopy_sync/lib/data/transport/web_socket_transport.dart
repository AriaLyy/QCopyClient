import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../codec/message_codec.dart';
import '../models/messages/message_envelope.dart';
import 'frame_guard.dart';
import 'transport.dart';

/// A minimal view over a raw duplex connection that [WebSocketTransport] uses.
///
/// In production, [_WebSocketChannelAdapter] wraps a [WebSocketChannel]. Tests
/// inject a trivial fake implementing this interface, avoiding any dependency
/// on the full [WebSocketChannel]/[StreamChannelMixin] surface (DIP / LSP).
abstract class TransportChannel {
  /// Incoming WS frames. Each element is a [String] (text frame) or
  /// [List<int>] (binary frame).
  Stream<dynamic> get stream;

  /// Writes [data] to the wire. Accepts a [String] (sent as a text frame).
  void add(Object data);

  /// Completes once the connection is established; errors if it cannot be.
  Future<void> get ready;

  /// Gracefully closes both directions of the connection.
  Future<void> close();
}

/// Factory that creates a [TransportChannel] for a given [Uri].
///
/// Production uses [_defaultChannelFactory] (wraps [WebSocketChannel.connect]);
/// tests inject a fake factory that returns a controllable channel.
typedef TransportChannelFactory = TransportChannel Function(Uri uri);

/// Concrete [Transport] backed by `web_socket_channel`. Contract §3.2 / T-F01.
///
/// Responsibilities:
/// - Open a WS connection and expose decoded [MessageEnvelope]s via [incoming].
/// - Encode outgoing [MessageEnvelope]s to JSON and enforce the 4 MB frame
///   ceiling via [FrameGuard] before writing to the sink.
/// - Track lifecycle via [TransportStatus].
///
/// This class is intentionally one-shot (connect → close). The reconnection
/// loop in T-08 creates a fresh instance per attempt.
class WebSocketTransport implements Transport {
  WebSocketTransport({
    required MessageCodec codec,
    TransportChannelFactory? channelFactory,
    FrameGuard? frameGuard,
  })  : _codec = codec,
        _channelFactory = channelFactory ?? _defaultChannelFactory,
        _frameGuard = frameGuard ?? const FrameGuard();

  final MessageCodec _codec;
  final TransportChannelFactory _channelFactory;
  final FrameGuard _frameGuard;

  TransportChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  TransportStatus _status = TransportStatus.idle;

  /// Broadcast controller so multiple upper-layer listeners (AuthHandshaker,
  /// BroadcastHandler, Heartbeat) can subscribe simultaneously.
  final StreamController<MessageEnvelope> _incomingController =
      StreamController<MessageEnvelope>.broadcast();

  // ── Transport interface ──────────────────────────────────────────────────

  @override
  TransportStatus get status => _status;

  @override
  Stream<MessageEnvelope> get incoming => _incomingController.stream;

  @override
  Future<void> connect(Uri uri) async {
    if (_status != TransportStatus.idle) {
      throw StateError(
        'Cannot connect: transport is $_status, expected idle',
      );
    }

    final channel = _channelFactory(uri);
    _channel = channel;

    // Subscribe before awaiting [ready] so frames that arrive during the
    // handshake are not lost.
    _subscription = channel.stream.listen(
      _handleIncoming,
      onError: (Object error, StackTrace stackTrace) {
        if (!_incomingController.isClosed) {
          _incomingController.addError(error, stackTrace);
        }
      },
      onDone: () {
        // Remote closed the connection (or close() finished teardown).
        if (_status == TransportStatus.closed) return;
        _status = TransportStatus.closed;
        if (!_incomingController.isClosed) {
          _incomingController.close();
        }
      },
    );

    try {
      await channel.ready;
    } catch (e) {
      // Connection could not be established — tear down and transition to
      // the terminal [closed] state. A fresh transport is needed for retry.
      await _subscription?.cancel();
      _subscription = null;
      _channel = null;
      _status = TransportStatus.closed;
      if (!_incomingController.isClosed) {
        _incomingController.close();
      }
      rethrow;
    }

    _status = TransportStatus.connected;
  }

  @override
  void send(MessageEnvelope msg) {
    if (_status != TransportStatus.connected) {
      throw StateError(
        'Cannot send: transport is $_status, expected connected',
      );
    }

    final encoded = _codec.encode(msg);

    // Client-side frame guard (contract §2.2/§5.2): reject before the bytes
    // reach the wire so the server never has to close with code 1009.
    _frameGuard.guard(encoded);

    final channel = _channel;
    if (channel == null) {
      throw StateError('Cannot send: channel is null');
    }
    channel.add(encoded);
  }

  @override
  Future<void> close() async {
    // Idempotent: no-op if already closing or closed.
    if (_status == TransportStatus.closing ||
        _status == TransportStatus.closed) {
      return;
    }

    // Close from idle — no channel to tear down.
    if (_status == TransportStatus.idle) {
      _status = TransportStatus.closed;
      if (!_incomingController.isClosed) {
        await _incomingController.close();
      }
      return;
    }

    // connected → closing → closed
    _status = TransportStatus.closing;

    await _subscription?.cancel();
    _subscription = null;

    final channel = _channel;
    if (channel != null) {
      try {
        await channel.close();
      } catch (_) {
        // Errors during close are expected during teardown — swallow.
      }
      _channel = null;
    }

    _status = TransportStatus.closed;

    if (!_incomingController.isClosed) {
      await _incomingController.close();
    }
  }

  // ── Internal helpers ────────────────────────────────────────────────────

  /// Decodes a raw WS frame into a [MessageEnvelope] and forwards it to
  /// [_incomingController]. Decode failures become stream errors.
  void _handleIncoming(dynamic data) {
    if (_incomingController.isClosed) return;

    final String raw;
    if (data is String) {
      raw = data;
    } else if (data is List<int>) {
      raw = utf8.decode(data);
    } else {
      _incomingController.addError(
        FormatException(
          'Unexpected WS frame data type: ${data.runtimeType}',
        ),
      );
      return;
    }

    try {
      final envelope = _codec.decode(raw);
      _incomingController.add(envelope);
    } catch (e, st) {
      _incomingController.addError(e, st);
    }
  }

  /// Default factory: wraps [WebSocketChannel.connect] in an adapter.
  static TransportChannel _defaultChannelFactory(Uri uri) =>
      _WebSocketChannelAdapter(WebSocketChannel.connect(uri));
}

/// Adapts a [WebSocketChannel] to the [TransportChannel] interface.
class _WebSocketChannelAdapter implements TransportChannel {
  _WebSocketChannelAdapter(this._ws);

  final WebSocketChannel _ws;

  @override
  Stream<dynamic> get stream => _ws.stream;

  @override
  void add(Object data) => _ws.sink.add(data);

  @override
  Future<void> get ready => _ws.ready;

  @override
  Future<void> close() => _ws.sink.close();
}
