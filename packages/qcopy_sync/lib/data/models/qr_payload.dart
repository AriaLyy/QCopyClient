/// Parsed `qcopy://pair` QR payload (protocol contract §7 / BR-P01).
///
/// Field semantics (contract §7):
/// * [host] — IPv4/IPv6/hostname (incl. Tailscale hostnames).
/// * [port] — REST/WS port.
/// * [pairingId] — pairing session UUID v4.
/// * [totpSecret] — base32 (RFC 4648) TOTP seed. Carried ONLY on the same-LAN
///   QR path; `null` on the cross-network path where the seed never leaves the
///   hub (the user reads the current 6-digit TOTP from the dashboard instead).
/// * [fp] — server fingerprint, 16 hex chars = `hex(sha256(server_pubkey))[:16]`
///   (contract A8).
/// * [ttl] — invitation validity in seconds (default 300).
/// * [proto] — protocol version; always `v1` for this slice.
class QrPayload {
  final String host;
  final int port;
  final String pairingId;
  final String? totpSecret;
  final String fp;
  final int ttl;
  final String proto;

  const QrPayload({
    required this.host,
    required this.port,
    required this.pairingId,
    required this.totpSecret,
    required this.fp,
    required this.ttl,
    required this.proto,
  });

  @override
  String toString() => 'QrPayload(host: $host, port: $port, pairingId: '
      '$pairingId, totpSecret: ${totpSecret == null ? '<absent>' : '***'}, '
      'fp: $fp, ttl: $ttl, proto: $proto)';
}

/// Raised by [QrPayloadParser.parse] for any malformed `qcopy://pair` URI:
/// wrong scheme/path, missing required field, bad port/ttl/fp format, or a
/// protocol version other than `v1` (mirrors the contract's PROTO_MISMATCH
/// rule, §1.2/§5.2).
class QrPayloadParseException implements Exception {
  final String message;
  const QrPayloadParseException(this.message);

  @override
  String toString() => 'QrPayloadParseException: $message';
}

/// Parses the QCopy pairing QR URI scheme (protocol contract §7):
///
/// ```
/// qcopy://pair?host=<ip>&port=<port>&pairing_id=<uuid>&totp_secret=<base32>
///             &fp=<hex16>&ttl=<秒>&proto=v1
/// ```
///
/// Rules:
/// * Scheme MUST be `qcopy` and the authority MUST be `pair`.
/// * Required query fields: `host`, `port`, `pairing_id`, `fp`, `ttl`, `proto`.
/// * `totp_secret` is OPTIONAL (absent on the cross-network path).
/// * `proto` MUST equal `v1`; anything else raises [QrPayloadParseException]
///   (PROTO_MISMATCH, AC-T13-3).
/// * `port` is an integer in `1..65535`; `ttl` is a non-negative integer.
/// * `fp` is exactly 16 hex characters.
///
/// On any violation the parser throws [QrPayloadParseException]; it never
/// returns null.
class QrPayloadParser {
  static final RegExp _fingerprintHex = RegExp(r'^[a-fA-F0-9]{16}$');

  // Private ctor: this class is a namespace for the static [parse] entry point.
  const QrPayloadParser._();

  /// Parses [uri] into a [QrPayload], or throws [QrPayloadParseException].
  static QrPayload parse(String uri) {
    final parsed = Uri.tryParse(uri);
    if (parsed == null || parsed.scheme.isEmpty) {
      throw const QrPayloadParseException('not a valid URI');
    }
    if (parsed.scheme != 'qcopy') {
      throw QrPayloadParseException(
          "scheme must be 'qcopy', got '${parsed.scheme}'");
    }
    // `qcopy://pair?...` places 'pair' in the host/authority slot.
    if (parsed.host != 'pair') {
      throw QrPayloadParseException(
          "URI host must be 'pair', got '${parsed.host}'");
    }

    final query = parsed.queryParameters;

    String require(String key) {
      final value = query[key];
      if (value == null || value.isEmpty) {
        throw QrPayloadParseException("missing required field '$key'");
      }
      return value;
    }

    final host = require('host');
    final pairingId = require('pairing_id');
    final fpRaw = require('fp');
    final proto = require('proto');

    if (!_fingerprintHex.hasMatch(fpRaw)) {
      throw const QrPayloadParseException(
          "'fp' must be 16 hex characters (hex(sha256(server_pubkey))[:16])");
    }
    if (proto != 'v1') {
      throw QrPayloadParseException(
          "proto must be 'v1', got '$proto' (PROTO_MISMATCH)");
    }

    final portText = require('port');
    final port = int.tryParse(portText);
    if (port == null || port < 1 || port > 65535) {
      throw QrPayloadParseException(
          "'port' must be an integer in 1..65535, got '$portText'");
    }

    final ttlText = require('ttl');
    final ttl = int.tryParse(ttlText);
    if (ttl == null || ttl < 0) {
      throw QrPayloadParseException(
          "'ttl' must be a non-negative integer, got '$ttlText'");
    }

    // totp_secret is optional and absent on the cross-network path.
    final totpSecretRaw = query['totp_secret'];
    final totpSecret =
        (totpSecretRaw == null || totpSecretRaw.isEmpty) ? null : totpSecretRaw;

    return QrPayload(
      host: host,
      port: port,
      pairingId: pairingId,
      totpSecret: totpSecret,
      fp: fpRaw.toLowerCase(),
      ttl: ttl,
      proto: proto,
    );
  }
}
