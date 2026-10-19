/// Parsed `qcopy://pair` QR payload (protocol contract §7 / BR-P01).
///
/// Field semantics (contract §7):
/// * [host] — IPv4/IPv6/hostname (incl. Tailscale hostnames).
/// * [port] — **LAN gateway** port, the same value mDNS advertises as the
///   service port. Pairing over the gateway and every follow-up session
///   connection dial this.
/// * [apiPort] — REST port for `hello`/`complete` (SPAKE2) and the file APIs,
///   mirroring the mDNS TXT `api_port`. `null` on payloads that predate the
///   port split, where the caller falls back to [port].
/// * [pairingId] — pairing session UUID v4.
/// * [totp] — the current 6-digit TOTP code, straight from the dashboard. The
///   payload deliberately carries the CODE and never the base32 seed: a
///   photographed QR then grants one 30s step instead of the rest of the
///   invitation's life. `null` only for payloads from a hub that predates this
///   scheme, where the user types the code from the dashboard instead.
/// * [fp] — server fingerprint, 16 hex chars = `hex(sha256(server_pubkey))[:16]`
///   (contract A8).
/// * [ttl] — invitation validity in seconds (default 300).
/// * [proto] — protocol version; always `v1` for this slice.
class QrPayload {
  final String host;
  final int port;
  final int? apiPort;
  final String pairingId;
  final String? totp;
  final String fp;
  final int ttl;
  final String proto;

  const QrPayload({
    required this.host,
    required this.port,
    required this.apiPort,
    required this.pairingId,
    required this.totp,
    required this.fp,
    required this.ttl,
    required this.proto,
  });

  /// Port for REST calls (hello/complete, file APIs): the dedicated
  /// `api_port`, falling back to the gateway port on pre-split payloads.
  int get restPort => apiPort ?? port;

  @override
  String toString() => 'QrPayload(host: $host, port: $port, apiPort: '
      '${apiPort ?? '<absent>'}, pairingId: $pairingId, '
      'totp: ${totp == null ? '<absent>' : '***'}, '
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
/// qcopy://pair?host=<ip>&port=<网关端口>&api_port=<REST端口>
///             &pairing_id=<uuid>&totp=<6位码>
///             &fp=<hex16>&ttl=<秒>&proto=v1
/// ```
///
/// Rules:
/// * Scheme MUST be `qcopy` and the authority MUST be `pair`.
/// * Required query fields: `host`, `port`, `pairing_id`, `fp`, `ttl`, `proto`.
/// * `api_port` (REST) and `totp` (current code) are both OPTIONAL — older
///   hubs omit them; see [QrPayload.restPort] for the fallback.
/// * `totp`, when present, MUST be exactly 6 digits. The base32 seed is no
///   longer transported at all.
/// * `proto` MUST equal `v1`; anything else raises [QrPayloadParseException]
///   (PROTO_MISMATCH, AC-T13-3).
/// * `port` / `api_port` are integers in `1..65535`; `ttl` is non-negative.
/// * `fp` is exactly 16 hex characters.
///
/// On any violation the parser throws [QrPayloadParseException]; it never
/// returns null.
class QrPayloadParser {
  static final RegExp _fingerprintHex = RegExp(r'^[a-fA-F0-9]{16}$');
  static final RegExp _totpDigits = RegExp(r'^\d{6}$');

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

    // Optional REST port; absent on payloads that predate the port split.
    final apiPortText = query['api_port'];
    final int? apiPort;
    if (apiPortText == null || apiPortText.isEmpty) {
      apiPort = null;
    } else {
      final parsed = int.tryParse(apiPortText);
      if (parsed == null || parsed < 1 || parsed > 65535) {
        throw QrPayloadParseException(
            "'api_port' must be an integer in 1..65535, got '$apiPortText'");
      }
      apiPort = parsed;
    }

    final ttlText = require('ttl');
    final ttl = int.tryParse(ttlText);
    if (ttl == null || ttl < 0) {
      throw QrPayloadParseException(
          "'ttl' must be a non-negative integer, got '$ttlText'");
    }

    // Current 6-digit code; absent on pre-code payloads, where the user types
    // it off the dashboard instead.
    final totpRaw = query['totp'];
    final totp = (totpRaw == null || totpRaw.isEmpty) ? null : totpRaw;
    if (totp != null && !_totpDigits.hasMatch(totp)) {
      throw QrPayloadParseException(
          "'totp' must be exactly 6 digits, got '$totp'");
    }

    return QrPayload(
      host: host,
      port: port,
      apiPort: apiPort,
      pairingId: pairingId,
      totp: totp,
      fp: fpRaw.toLowerCase(),
      ttl: ttl,
      proto: proto,
    );
  }
}
