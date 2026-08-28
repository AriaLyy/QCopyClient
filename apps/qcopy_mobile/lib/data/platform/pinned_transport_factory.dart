// T-37 (AC-T37-W7): TLS trust for the self-signed hub certificate.
//
// Real-device acceptance found every network feature failing the handshake:
// the hub serves a self-signed certificate while the mobile WS/REST stacks
// ride the Android default trust chain (targetSdk 34+ distrusts user CAs,
// and dart:io does not consult the platform network security config at
// all). The fix is certificate pinning sourced from the pairing response:
// the PEM the hub handed over at `POST /api/pairing/complete`
// (`PairingResult.serverCertPem`, persisted in the trust store) becomes a
// dedicated [SecurityContext] that BOTH the WS channel factory and the
// REST HttpClient trust exclusively.
//
// Progressive degradation is the contract: a device without a stored PEM
// (unpaired, or a corrupt record) gets `null` — callers fall back to the
// default chain, so pages keep rendering and pairing stays possible.
//
// The kernel package is NOT modified: [WebSocketTransport] already accepts
// an injectable `channelFactory`, which this file provides for IO.
library;

import 'dart:convert';
import 'dart:io';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:web_socket_channel/io.dart';

/// Pinning bundle for one paired hub certificate.
///
/// Both fields are built from the same [SecurityContext]:
/// * [securityContext] feeds the REST HttpClient (dio adapter),
/// * [wsChannelFactory] feeds the kernel `WebSocketTransport`.
class TlsPinning {
  /// Creates a bundle; use [buildTlsPinning] to derive one from a PEM.
  const TlsPinning({
    required this.securityContext,
    required this.wsChannelFactory,
  });

  /// Trust anchor containing exactly the paired hub certificate.
  final SecurityContext securityContext;

  /// Channel factory dialing WS through an HttpClient bound to
  /// [securityContext].
  final TransportChannelFactory wsChannelFactory;
}

/// Builds a [TlsPinning] from the stored `server_cert_pem`.
///
/// Returns `null` when pinning is unavailable — [serverCertPem] null/blank
/// (unpaired) or unparseable (corrupt record) — so callers degrade to the
/// default trust chain instead of failing the connection outright.
TlsPinning? buildTlsPinning(String? serverCertPem) {
  final pem = serverCertPem?.trim();
  if (pem == null || pem.isEmpty) return null;

  final SecurityContext context;
  try {
    context = SecurityContext()
      ..setTrustedCertificatesBytes(utf8.encode(pem));
  } on Object {
    // Corrupt PEM: degrade rather than break every connection with a
    // TLS error the user cannot act on.
    return null;
  }

  return TlsPinning(
    securityContext: context,
    wsChannelFactory: (Uri uri) => _pinnedChannel(uri, context),
  );
}

/// Dials one pinned WebSocket through a per-connection HttpClient.
///
/// Transports are one-shot (one channel per reconnect attempt), so a fresh
/// [HttpClient] per channel keeps lifecycles aligned; it is released with
/// the channel in [TransportChannel.close].
TransportChannel _pinnedChannel(Uri uri, SecurityContext context) {
  final client = HttpClient(context: context);
  return _PinnedWebSocketChannel(
    IOWebSocketChannel.connect(uri, customClient: client),
    client,
  );
}

/// Adapts an [IOWebSocketChannel] to the kernel [TransportChannel] view
/// (mirrors the kernel's private adapter — re-implemented here because the
/// pinned dial path differs) and owns the custom HttpClient's lifetime.
class _PinnedWebSocketChannel implements TransportChannel {
  _PinnedWebSocketChannel(this._ws, this._client);

  final IOWebSocketChannel _ws;
  final HttpClient _client;

  @override
  Stream<dynamic> get stream => _ws.stream;

  @override
  void add(Object data) => _ws.sink.add(data);

  @override
  Future<void> get ready => _ws.ready;

  @override
  Future<void> close() async {
    try {
      await _ws.sink.close();
    } finally {
      try {
        _client.close();
      } on Object {
        // Teardown best-effort: an already-closed client must not mask the
        // sink-close result.
      }
    }
  }
}
