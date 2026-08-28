// T-32 (tech design §3 / UI design §5.1 / protocol contract §3.4 + §7):
// the mobile pairing flow use case — one state machine covering the scan
// main path (same-LAN QR) and the manual host:port + TOTP fallback
// (cross-network).
//
// Flow (UI design §5.1):
//   scanning → confirmFingerprint → pairing → result(success | failure*)
//
// The class orchestrates kernel parts only (DIP): QrPayloadParser,
// TotpGenerator and PairingService. The same-LAN TOTP is computed locally
// from the QR-carried `totp_secret` (US-T08 AC2 mobile path — the user never
// types it); the manual path forwards the dashboard-read TOTP as the SPAKE2
// password. The ed25519 key pair comes from the injected keystore (never
// generated here), and the server fingerprint is persisted by the kernel
// PairingService on success.
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// base32 (RFC 4648)
// ---------------------------------------------------------------------------

const String _kBase32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// Decodes an RFC 4648 base32 string (the QR `totp_secret` encoding) into
/// raw bytes. `=` padding is ignored; any other non-alphabet character
/// throws a [FormatException].
List<int> base32Decode(String input) {
  var bits = 0;
  var value = 0;
  final out = <int>[];
  for (final rawChar in input.toUpperCase().split('')) {
    if (rawChar == '=') continue;
    final index = _kBase32Alphabet.indexOf(rawChar);
    if (index < 0) {
      throw FormatException('invalid base32 character: $rawChar');
    }
    value = (value << 5) | index;
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// State machine
// ---------------------------------------------------------------------------

/// Steps of the mobile pairing state machine (UI design §5.1: main path =
/// scan / fingerprint / handshake, plus result).
enum PairingMobileStep {
  /// Reserved pre-scan state (e.g. before camera permission resolves).
  idle,

  /// Camera scan page active (also the resting state of the manual form).
  scanning,

  /// Fingerprint echo page awaiting the one-tap confirmation (PM decision 4).
  confirmFingerprint,

  /// SPAKE2 handshake in-flight.
  pairing,

  /// Terminal step: success or a routed failure.
  result,
}

/// Failure routing classes (UI design §5.6, protocol contract §5.2).
///
/// OCP: extending this enum (e.g. a future server-driven class) does not
/// change the flow — only the presentation mapping grows.
enum PairingFailureKind {
  /// PAIRING_SPAKE2_FAIL — all three TOTP candidates rejected.
  spake2Fail,

  /// PAIRING_SIG_FAIL — ed25519 signature verification failed.
  sigFail,

  /// PAIRING_USED — the invitation was already consumed.
  used,

  /// PAIRING_EXPIRED (410) or a QR whose ttl elapsed before confirming.
  expired,

  /// BLOCKED (429) — IP rate-limited; retry disabled while counting down.
  blocked,

  /// Network error / timeout / unmapped server error.
  network,

  /// The hello fingerprint disagrees with the QR anchor (possible MITM).
  mismatch,
}

/// A routed pairing failure (UI §5.6).
class PairingMobileFailure {
  const PairingMobileFailure({
    required this.kind,
    required this.reason,
    this.blockedSeconds,
  });

  final PairingFailureKind kind;
  final String reason;

  /// Seconds until the retry button re-enables (BLOCKED only). Seeded from
  /// the first ladder tier because the hub error body does not carry the
  /// remaining ban time (TODO(protocol): surface Retry-After).
  final int? blockedSeconds;
}

/// Local security event types recorded during pairing.
enum PairingSecurityEventType {
  /// The user tapped "fingerprint mismatch?" (UI A6 safety valve).
  fingerprintMismatch,
}

/// An immutable local security event (UI A6: report channel is recorded, the
/// flow aborts).
class PairingSecurityEvent {
  const PairingSecurityEvent({
    required this.type,
    required this.detail,
    required this.at,
  });

  final PairingSecurityEventType type;
  final String detail;
  final DateTime at;
}

/// Sink for local pairing security events (DIP seam).
abstract class SecurityEventSink {
  Future<void> record(PairingSecurityEvent event);
}

/// Default in-memory sink; production may swap in a persistent one.
class InMemorySecurityEventSink implements SecurityEventSink {
  final List<PairingSecurityEvent> events = [];

  @override
  Future<void> record(PairingSecurityEvent event) async {
    events.add(event);
  }
}

/// Persistence for the hub-assigned device_id (US-T08 AC5: saved on success,
/// reused by later connections and the needs-pairing gate).
abstract class DeviceIdStore {
  Future<String?> read();
  Future<void> write(String deviceId);
}

/// Persistence for the paired hub address `host:port` (T-37): saved on
/// pairing success so the startup wiring can rebuild the session config
/// across restarts without re-pairing.
abstract class HubAddressStore {
  Future<String?> read();
  Future<void> write(String hostPort);
}

/// No-op store used when the DI layer has not wired persistence yet.
class NoopHubAddressStore implements HubAddressStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String hostPort) async {}
}

/// No-op store used when the DI layer has not wired persistence yet.
class NoopDeviceIdStore implements DeviceIdStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String deviceId) async {}
}

/// Persistence for the paired hub certificate PEM (T-37 W7): saved on
/// pairing success so the TLS pinning can rebuild its SecurityContext
/// across restarts without re-pairing.
abstract class ServerCertStore {
  Future<String?> read();
  Future<void> write(String pem);
}

/// No-op store used when the DI layer has not wired persistence yet.
class NoopServerCertStore implements ServerCertStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String pem) async {}
}

/// Immutable state of [MobilePairingFlow].
class PairingMobileState {
  const PairingMobileState({
    this.step = PairingMobileStep.scanning,
    this.qr,
    this.scannedAt,
    this.manualHostPort = '',
    this.manualTotp = '',
    this.manualHostPortError = false,
    this.manualTotpError = false,

    /// CS-1 (cross_stack, hub resolution pending): reserved optional
    /// pairing id for the manual path. The UI never shows an input for it;
    /// hello omits pairing_id and the hub resolves the most recent active
    /// invitation via the multi-candidate TOTP search.
    this.pairingId,
    this.hello,
    this.isFetchingHello = false,
    this.invalidQr = false,
    this.failure,
    this.result,
    this.mismatchReported = false,
  });

  final PairingMobileStep step;

  /// Parsed QR payload (scan main path); null on the manual path.
  final QrPayload? qr;

  /// When the QR was accepted; anchors the client-side ttl window.
  final DateTime? scannedAt;

  /// Manual fallback draft (host:port + 6-digit TOTP).
  final String manualHostPort;
  final String manualTotp;
  final bool manualHostPortError;
  final bool manualTotpError;

  /// Reserved CS-1 field — always null in v1 UI.
  final String? pairingId;

  /// Hello response once available (manual path pre-fills this before the
  /// fingerprint step; the QR path fetches it during confirmation).
  final PairingHelloResponse? hello;
  final bool isFetchingHello;

  /// A scanned code was not a valid qcopy://pair payload (stays scanning).
  final bool invalidQr;

  final PairingMobileFailure? failure;
  final PairingResult? result;
  final bool mismatchReported;

  // -- Computed helpers (UI §5.2) --

  /// The fingerprint the echo page displays (QR anchor first).
  String? get displayFingerprint => qr?.fp ?? hello?.serverFingerprint;

  /// The fingerprint split into two copyable 8-hex-char groups.
  List<String> get fingerprintGroups {
    final fp = displayFingerprint;
    if (fp == null || fp.length < 16) return const [];
    return [fp.substring(0, 8), fp.substring(8, 16)];
  }

  /// The hub address the confirmation page shows.
  String get displayHostPort {
    final qr = this.qr;
    if (qr != null) return '${qr.host}:${qr.port}';
    return manualHostPort;
  }

  /// Whether the terminal result step carries a success.
  bool get isSuccessful => result != null && failure == null;

  PairingMobileState copyWith({
    PairingMobileStep? step,
    QrPayload? qr,
    DateTime? scannedAt,
    String? manualHostPort,
    String? manualTotp,
    bool? manualHostPortError,
    bool? manualTotpError,
    String? pairingId,
    PairingHelloResponse? hello,
    bool? isFetchingHello,
    bool? invalidQr,
    PairingMobileFailure? failure,
    PairingResult? result,
    bool? mismatchReported,
    bool clearQr = false,
    bool clearScannedAt = false,
    bool clearHello = false,
    bool clearFailure = false,
    bool clearResult = false,
  }) {
    return PairingMobileState(
      step: step ?? this.step,
      qr: clearQr ? null : (qr ?? this.qr),
      scannedAt: clearScannedAt ? null : (scannedAt ?? this.scannedAt),
      manualHostPort: manualHostPort ?? this.manualHostPort,
      manualTotp: manualTotp ?? this.manualTotp,
      manualHostPortError: manualHostPortError ?? this.manualHostPortError,
      manualTotpError: manualTotpError ?? this.manualTotpError,
      pairingId: pairingId ?? this.pairingId,
      hello: clearHello ? null : (hello ?? this.hello),
      isFetchingHello: isFetchingHello ?? this.isFetchingHello,
      invalidQr: invalidQr ?? this.invalidQr,
      failure: clearFailure ? null : (failure ?? this.failure),
      result: clearResult ? null : (result ?? this.result),
      mismatchReported: mismatchReported ?? this.mismatchReported,
    );
  }
}

// ---------------------------------------------------------------------------
// host:port validation (UI §5.2 step-f1)
// ---------------------------------------------------------------------------

/// Validates a `host:port` string: IPv4, bracketed IPv6 or DNS hostname,
/// with a port in 1..65535 (mono input, focus-loss validation).
bool isValidHostPort(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return false;

  // IPv6 bracketed form: [addr]:port
  if (trimmed.startsWith('[')) {
    final close = trimmed.indexOf(']');
    if (close < 0) return false;
    final host = trimmed.substring(1, close);
    final rest = trimmed.substring(close + 1);
    if (!rest.startsWith(':')) return false;
    final port = int.tryParse(rest.substring(1));
    return _isValidPort(port) && host.isNotEmpty;
  }

  // Split on the LAST colon — IPv4 / hostname hosts carry no colon.
  final colonIndex = trimmed.lastIndexOf(':');
  if (colonIndex < 0) return false;
  final host = trimmed.substring(0, colonIndex);
  final port = int.tryParse(trimmed.substring(colonIndex + 1));
  if (!_isValidPort(port)) return false;
  if (host.isEmpty) return false;
  return _isIPv4(host) || _isHostname(host);
}

bool _isValidPort(int? port) => port != null && port >= 1 && port <= 65535;

bool _isIPv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) return false;
    // Reject leading zeros ("01") to avoid octal ambiguity.
    if (part != value.toString()) return false;
  }
  return true;
}

bool _isHostname(String host) {
  if (host.isEmpty || host.length > 253) return false;
  final labels = host.split('.');
  for (final label in labels) {
    if (label.isEmpty || label.length > 63) return false;
    final valid = RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$');
    if (!valid.hasMatch(label)) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// MobilePairingFlow
// ---------------------------------------------------------------------------

/// First BLOCKED ladder tier (protocol contract §3.4.4: 5min → 15min → 1h).
const int _kDefaultBlockedSeconds = 300;

/// Orchestrates the mobile pairing state machine (task interface contract):
/// submitQr / confirmFingerprint / reportMismatch / submitManual + state.
class MobilePairingFlow {
  /// Constructs the flow over the kernel [PairingService].
  MobilePairingFlow({
    required this.pairing,
    required this.totp,
    required this.clock,
    SecurityEventSink? securityEvents,
    DeviceIdStore? deviceIdStore,
    HubAddressStore? hubAddressStore,
    ServerCertStore? serverCertStore,
    String Function()? deviceName,
    String Function()? platform,
  })  : _securityEvents = securityEvents ?? InMemorySecurityEventSink(),
        _deviceIdStore = deviceIdStore ?? NoopDeviceIdStore(),
        _hubAddressStore = hubAddressStore ?? NoopHubAddressStore(),
        _serverCertStore = serverCertStore ?? NoopServerCertStore(),
        _deviceName = deviceName ?? _defaultDeviceName,
        _platform = platform ?? _defaultPlatform;

  final PairingService pairing;
  final TotpGenerator totp;
  final DateTime Function() clock;
  final SecurityEventSink _securityEvents;
  final DeviceIdStore _deviceIdStore;
  final HubAddressStore _hubAddressStore;
  final ServerCertStore _serverCertStore;
  final String Function() _deviceName;
  final String Function() _platform;

  static String _defaultDeviceName() => 'Android';
  static String _defaultPlatform() => 'android';

  final StreamController<PairingMobileState> _controller =
      StreamController<PairingMobileState>.broadcast();

  PairingMobileState _state = const PairingMobileState();

  /// Emits every state transition.
  Stream<PairingMobileState> get state => _controller.stream;

  /// The latest state snapshot.
  PairingMobileState get currentState => _state;

  /// Releases the stream controller.
  Future<void> dispose() => _controller.close();

  // -- Scan main path (AC-T32-1) --

  /// Feeds a raw scanned code. A non-QCopy / malformed / proto-mismatching
  /// code keeps the flow on [PairingMobileStep.scanning] with
  /// [PairingMobileState.invalidQr]; a ttl=0 invitation fails expired.
  Future<void> submitQr(String uri) async {
    final QrPayload payload;
    try {
      payload = QrPayloadParser.parse(uri);
    } on QrPayloadParseException {
      _emit(_state.copyWith(invalidQr: true));
      return;
    }

    if (payload.ttl <= 0) {
      _fail(
        const PairingMobileFailure(
          kind: PairingFailureKind.expired,
          reason: 'invitation ttl is zero',
        ),
      );
      return;
    }

    _emit(PairingMobileState(
      step: PairingMobileStep.confirmFingerprint,
      qr: payload,
      scannedAt: clock(),
      // The manual draft survives so a later fallback keeps the address.
      manualHostPort: _state.manualHostPort,
      mismatchReported: _state.mismatchReported,
    ));
  }

  // -- Fingerprint confirmation (AC-T32-2 / AC-T32-3) --

  /// Runs hello + SPAKE2 handshake + complete after the one-tap confirm.
  ///
  /// Same-LAN path: the TOTP is computed locally from the QR secret
  /// (RFC 6238, 30s window) and never shown to the user. Manual path: the
  /// typed dashboard TOTP is the SPAKE2 password.
  Future<void> confirmFingerprint() async {
    final s = _state;
    if (s.step != PairingMobileStep.confirmFingerprint) return;

    final qr = s.qr;
    final String pairingId;
    if (qr != null) {
      final scannedAt = s.scannedAt;
      if (scannedAt != null &&
          clock().isAfter(scannedAt.add(Duration(seconds: qr.ttl)))) {
        _fail(const PairingMobileFailure(
          kind: PairingFailureKind.expired,
          reason: 'invitation ttl elapsed before confirmation',
        ));
        return;
      }
      pairingId = qr.pairingId;
      // A cross-network QR without a secret cannot auto-compute the TOTP;
      // the UI routes the user to the manual fallback instead.
      if (qr.totpSecret == null) return;
    } else {
      // TODO(CS-1): pairing_id omitted for hub-side resolution (most recent
      // active invitation × multi-candidate TOTP). Once the contract adds
      // this, rewire to the reserved state.pairingId.
      pairingId = '';
    }

    _emit(s.copyWith(step: PairingMobileStep.pairing, invalidQr: false));

    try {
      final hello = await pairing.fetchHello(pairingId);

      // The QR fp is the OOB trust anchor: a disagreement means the endpoint
      // is not the hub that issued the code.
      if (qr != null &&
          hello.serverFingerprint.toLowerCase() != qr.fp.toLowerCase()) {
        await _securityEvents.record(PairingSecurityEvent(
          type: PairingSecurityEventType.fingerprintMismatch,
          detail: 'hello fp ${hello.serverFingerprint} != qr fp ${qr.fp}',
          at: clock(),
        ));
        _fail(PairingMobileFailure(
          kind: PairingFailureKind.mismatch,
          reason: 'hub fingerprint does not match the QR anchor',
        ));
        return;
      }

      final String password;
      if (qr != null) {
        password = await totp.generate(
          secret: base32Decode(qr.totpSecret!),
          at: clock(),
        );
      } else {
        password = s.manualTotp;
      }

      final result = await pairing.completePairing(
        pairingId: pairingId,
        totpPassword: password,
        hello: hello,
        deviceName: _deviceName(),
        platform: _platform(),
      );

      await _deviceIdStore.write(result.deviceId);
      final hubAddress = _pairedHubAddress(s, qr);
      if (hubAddress != null) {
        await _hubAddressStore.write(hubAddress);
      }
      // T-37 W7: keep the hub certificate for the WS/REST TLS pinning —
      // without it every later connection falls back to the default
      // (user-CA-dependent) trust chain.
      await _serverCertStore.write(result.serverCertPem);

      _emit(_state.copyWith(
        step: PairingMobileStep.result,
        hello: hello,
        result: result,
        clearFailure: true,
      ));
    } on PairingException catch (e) {
      _failFromCode(e.code, e.reason);
    } on PairingHttpException catch (e) {
      _failFromCode(
        PairingErrorCode.fromWire(e.code, e.statusCode),
        e.reason,
      );
    } catch (e) {
      _fail(PairingMobileFailure(
        kind: PairingFailureKind.network,
        reason: e.toString(),
      ));
    }
  }

  /// The user tapped "fingerprint mismatch?" — abort to scanning and record
  /// a local security event (UI A6).
  Future<void> reportMismatch() async {
    final s = _state;
    if (s.step != PairingMobileStep.confirmFingerprint) return;

    await _securityEvents.record(PairingSecurityEvent(
      type: PairingSecurityEventType.fingerprintMismatch,
      detail: 'user reported mismatch for fp=${s.displayFingerprint} '
          'host=${s.displayHostPort}',
      at: clock(),
    ));
    _emit(s.copyWith(
      step: PairingMobileStep.scanning,
      mismatchReported: true,
      clearQr: true,
      clearScannedAt: true,
      clearHello: true,
    ));
  }

  // -- Manual fallback (AC-T32-4) --

  /// Validates and submits the manual host:port + 6-digit TOTP form, then
  /// fetches hello (pairing_id omitted, CS-1) and waits on the fingerprint
  /// confirmation step.
  Future<void> submitManual(String hostPort, String totpCode) async {
    final trimmedHostPort = hostPort.trim();
    final trimmedTotp = totpCode.trim();
    final hostOk = isValidHostPort(trimmedHostPort);
    final totpOk = RegExp(r'^\d{6}$').hasMatch(trimmedTotp);

    if (!hostOk || !totpOk) {
      _emit(_state.copyWith(
        manualHostPort: trimmedHostPort,
        manualTotp: trimmedTotp,
        manualHostPortError: !hostOk,
        manualTotpError: !totpOk,
      ));
      return;
    }

    _emit(_state.copyWith(
      manualHostPort: trimmedHostPort,
      manualTotp: trimmedTotp,
      manualHostPortError: false,
      manualTotpError: false,
      isFetchingHello: true,
    ));

    try {
      // TODO(CS-1): see confirmFingerprint — pairing_id omitted.
      final hello = await pairing.fetchHello('');
      _emit(_state.copyWith(
        step: PairingMobileStep.confirmFingerprint,
        hello: hello,
        isFetchingHello: false,
        clearQr: true,
      ));
    } on PairingHttpException catch (e) {
      _failFromCode(PairingErrorCode.fromWire(e.code, e.statusCode), e.reason);
    } on PairingException catch (e) {
      _failFromCode(e.code, e.reason);
    } catch (e) {
      _fail(PairingMobileFailure(
        kind: PairingFailureKind.network,
        reason: e.toString(),
      ));
    }
  }

  // -- Hub-address persistence (T-37) ----------------------------------------

  /// The `host:port` the device just paired with, or null when none is
  /// derivable (never happens on the validated paths).
  ///
  /// * QR path — the scanned host/port, IPv6 bracket-encoded so the stored
  ///   string round-trips through `isValidHostPort`/`parseHostPort`.
  /// * Manual path — the typed (already validated) draft, stored as-is.
  String? _pairedHubAddress(PairingMobileState s, QrPayload? qr) {
    if (qr != null) {
      return qr.host.contains(':')
          ? '[${qr.host}]:${qr.port}'
          : '${qr.host}:${qr.port}';
    }
    final manual = s.manualHostPort.trim();
    return manual.isEmpty ? null : manual;
  }

  // -- Recovery --

  /// Returns the flow to the scanning step keeping the manual draft
  /// (UI §5.3: leaving mid-flow preserves the typed host:port).
  void resetToScan() {
    _emit(PairingMobileState(
      step: PairingMobileStep.scanning,
      manualHostPort: _state.manualHostPort,
      mismatchReported: _state.mismatchReported,
    ));
  }

  // -- Internals --

  void _failFromCode(PairingErrorCode code, String reason) {
    switch (code) {
      case PairingErrorCode.spake2Fail:
        _fail(PairingMobileFailure(
            kind: PairingFailureKind.spake2Fail, reason: reason));
      case PairingErrorCode.sigFail:
        _fail(PairingMobileFailure(
            kind: PairingFailureKind.sigFail, reason: reason));
      case PairingErrorCode.used:
        _fail(
            PairingMobileFailure(kind: PairingFailureKind.used, reason: reason));
      case PairingErrorCode.expired:
        _fail(PairingMobileFailure(
            kind: PairingFailureKind.expired, reason: reason));
      case PairingErrorCode.blocked:
        _fail(PairingMobileFailure(
          kind: PairingFailureKind.blocked,
          reason: reason,
          blockedSeconds: _kDefaultBlockedSeconds,
        ));
      case PairingErrorCode.unknown:
        _fail(PairingMobileFailure(
            kind: PairingFailureKind.network, reason: reason));
    }
  }

  void _fail(PairingMobileFailure failure) {
    _emit(_state.copyWith(
      step: PairingMobileStep.result,
      failure: failure,
      isFetchingHello: false,
      clearResult: true,
    ));
  }

  void _emit(PairingMobileState next) {
    _state = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }
}
