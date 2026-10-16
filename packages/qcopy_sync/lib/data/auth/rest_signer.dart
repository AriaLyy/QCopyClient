// T-07 / M-P08: REST signature header (X-QCopy-Sig).
//
// Builds the per-request canonical string, asks the injected [KeyStoreInterface]
// to ed25519-sign it, and returns the four QCopy REST auth headers:
//
//   X-QCopy-Device : <device_id>
//   X-QCopy-Ts     : <unix_ms>
//   X-QCopy-Nonce  : <16-byte hex>
//   X-QCopy-Sig    : ed25519:<base64(ed25519_sign(canonical_str, device_privkey))>
//
// Canonical string — the hub's BR-P07 form (hub/crates/api/src/auth_rest):
//
//   METHOD\nPATH\nSORTED_QUERY\nTS\nNONCE\nBODY_SHA256_HEX
//
// - method is uppercased (GET/POST/DELETE/PUT).
// - path includes the query string.
// - body_sha256_hex is supplied by the caller; for an empty body it equals
//   sha256("") (see [Sha256Hasher]).
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:convert';
import 'dart:math';

import '../../platform/keystore_interface.dart';

/// Builds the X-QCopy-Sig REST auth headers for terminal REST requests.
///
/// One instance is bound to a single [deviceId] for its lifetime; `ts` and
/// `nonce` are freshly generated per call. Signing is delegated to the
/// injected [KeyStoreInterface] (DIP), so the ed25519 private key never
/// leaves the platform secure store.
class RestSigner {
  /// Creates a signer bound to [deviceId].
  ///
  /// [deviceId] is emitted verbatim as the `X-QCopy-Device` header and is
  /// NOT part of the signed canonical string (it is authenticated by the
  /// device-id lookup on the hub side, contract §3.2).
  RestSigner({required String deviceId}) : _deviceId = deviceId;

  final String _deviceId;

  /// Cryptographically-secure RNG used for nonce generation.
  final Random _random = Random.secure();

  /// Number of random bytes in `X-QCopy-Nonce` (contract §3.2: 16 bytes hex).
  static const int _nonceByteLength = 16;

  /// Builds and signs the REST auth headers for a single request.
  ///
  /// [method] is normalized to upper case (GET/POST/DELETE/PUT).
  /// [pathWithQuery] is the request path INCLUDING the query string.
  /// [bodySha256Hex] is `hex(sha256(body))`; for an empty body the caller
  /// passes `sha256("")` (see [Sha256Hasher.hashBytes] with an empty list).
  /// [keystore] signs the canonical string with the stored ed25519 private
  /// key and returns a base64 signature.
  ///
  /// Returns a map with exactly the four QCopy headers:
  /// `X-QCopy-Device`, `X-QCopy-Ts`, `X-QCopy-Nonce`, `X-QCopy-Sig`.
  Future<Map<String, String>> sign({
    required String method,
    required String pathWithQuery,
    required String bodySha256Hex,
    required KeyStoreInterface keystore,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final nonce = _generateNonceHex();

    // Canonical string — the HUB's BR-P07 form, which the contract §3.2 text
    // predates: METHOD / PATH / SORTED_QUERY / TS / NONCE / body-hash, each
    // \n-terminated. The query line carries the raw `key=value` pairs sorted
    // by key; an empty query renders as an EMPTY LINE (the hub always emits
    // it — hub/crates/api/src/auth_rest/canonical.rs).
    final upper = method.toUpperCase();
    final q = pathWithQuery.indexOf('?');
    final path = q >= 0 ? pathWithQuery.substring(0, q) : pathWithQuery;
    final rawQuery = q >= 0 ? pathWithQuery.substring(q + 1) : '';
    final canonical =
        '$upper\n$path\n${_sortedQuery(rawQuery)}\n$ts\n$nonce\n$bodySha256Hex';

    // Delegate signing to the platform keystore (private key never leaves it).
    final signature =
        await keystore.sign(utf8.encode(canonical));

    return <String, String>{
      'X-QCopy-Device': _deviceId,
      'X-QCopy-Ts': ts,
      'X-QCopy-Nonce': nonce,
      // The hub requires the algorithm-tagged form (SIG_PREFIX "ed25519:"),
      // hub/crates/api/src/auth_rest/mod.rs — a bare base64 value fails
      // header parsing with 401 INVALID_FORMAT.
      'X-QCopy-Sig': 'ed25519:$signature',
    };
  }

  /// Renders the raw query string the way the hub's canonical builder does:
  /// raw (no percent-decoding) `key=value` pairs sorted ascending by key and
  /// joined by `&`; an empty query is an empty string.
  String _sortedQuery(String rawQuery) {
    if (rawQuery.isEmpty) return '';
    final pairs = rawQuery.split('&').where((p) => p.isNotEmpty).toList();
    pairs.sort((a, b) {
      final ak = a.split('=').first;
      final bk = b.split('=').first;
      return ak.compareTo(bk);
    });
    return pairs.join('&');
  }

  /// Generates a fresh [_nonceByteLength]-byte lowercase hex nonce.
  ///
  /// Uses [Random.secure] so the nonce is unpredictable and unique enough to
  /// satisfy the hub's 5-minute sliding-window replay protection
  /// (contract §3.2).
  String _generateNonceHex() {
    final bytes = List<int>.generate(
      _nonceByteLength,
      (_) => _random.nextInt(256),
    );
    return bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}
