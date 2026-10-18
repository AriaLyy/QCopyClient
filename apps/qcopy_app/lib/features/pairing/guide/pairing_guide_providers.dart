// T-22 (§8 / UI §6): Riverpod providers for the pairing guide window.
//
// This file wires the pairing guide page to its dependencies:
//   [lanPairingClientProvider]     — LanPairingClient (LAN PAIR_BY_CODE
//                                    handshake), override point.
//   [pairingGuideMdnsProvider]     — MdnsInterface (T-13), override point.
//   [pairingGuideNotifierProvider] — Notifier managing the 4-step
//                                    PageView state machine.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/platform/discovery/local_network_access.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/host_port_validator.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

// ---------------------------------------------------------------------------
// DI seams
// ---------------------------------------------------------------------------

/// Provides the [LanPairingClient] for the pairing guide.
///
/// Production wires the kernel LAN pairing client with the platform keystore
/// (ed25519 identity) and the trust fingerprint store (TOFU anchor). Wire-
/// level progress is surfaced through the pipeline logger. Tests override
/// this provider with a fake client.
final lanPairingClientProvider = Provider<LanPairingClient>((ref) {
  return LanPairingClient(
    keystore: ref.watch(keystoreProvider),
    fingerprintStore: ref.watch(fingerprintStoreProvider),
    onLog: (message) => logPipeline('pairing.lan', message),
  );
});

/// Defaults to the app-wide [mdnsProvider]; tests override with a fake.
final pairingGuideMdnsProvider = Provider<MdnsInterface>((ref) {
  return ref.watch(mdnsProvider);
});

/// Hub address + device-id + certificate persistence (T-32 trust stores).
///
/// The guide runs on both hosts since the PAIR_BY_CODE unification; the
/// stores are platform-neutral secure storage (same keys, same bootstrap).
final guideTrustStoreProvider = Provider<SecureTrustStore>((ref) {
  return ref.watch(secureTrustStoreProvider);
});

/// Human-readable device name submitted with the PAIR_BY_CODE registration.
final deviceNameProvider = Provider<String>((ref) {
  try {
    final name = Platform.localHostname;
    return name.isEmpty ? 'QCopy Desktop' : name;
  } catch (_) {
    return 'QCopy Desktop';
  }
});

/// Platform string submitted with the PAIR_BY_CODE registration.
final platformNameProvider = Provider<String>((ref) {
  return Platform.operatingSystem;
});

/// Discovery timeout (US-P01: 5s).
const Duration kDiscoveryTimeout = Duration(seconds: 5);

/// Crockford Base32 alphabet of the 8-char pairing code (hub gateway
/// `CODE_ALPHABET`); I L O U excluded to avoid transcription errors.
final RegExp pairingCodePattern = RegExp(r'^[0-9A-HJKMNP-TV-Z]{8}$');

// ---------------------------------------------------------------------------
// PairingGuideNotifier
// ---------------------------------------------------------------------------

/// Manages the 4-step pairing guide state machine (T-22).
///
/// Responsibilities:
///   * **startDiscovery** — queries mDNS, populates the server list.
///   * **selectServer** — pre-fills host:port from a discovered hub.
///   * **enterManually** — jumps to step 1 without a pre-filled address.
///   * **setHostPort / setPairingCode** — update the inputs.
///   * **validateHostPort** — runs focus-loss validation.
///   * **startPairing** — dials the LAN gateway (PAIR_BY_CODE), lands on the
///     fingerprint step with the AUTH_CHALLENGE certificate fingerprint.
///   * **setFingerprintConfirm** — user confirms/rejects fingerprint.
///   * **confirmAndPair** — AUTH_PROOF → AUTH_OK, persists the trust material.
///   * **retryFromHostInput / retryFromDiscovery** — failure recovery.
///
/// A plain [Notifier], not an `AsyncNotifier`: riverpod 2.6.1 silently drops
/// `state = AsyncData(...)` writes made after an `await` inside a notifier
/// method, which froze the wizard mid-handshake.
class PairingGuideNotifier extends Notifier<PairingGuideState> {
  /// Live connection held between the challenge (step 2) and the proof
  /// (step 3). Not view state — closed on every exit path.
  LanPairingChallenge? _challenge;

  /// REST port of the discovered hub (mDNS TXT `api_port`), kept for the
  /// post-pairing REST address — file transfer cannot reach the raw-TCP
  /// gateway port. Only the discovery path knows it; the manual path leaves
  /// it unset and the startup self-heal fills the store on next launch.
  int? _apiPort;

  @override
  PairingGuideState build() {
    ref.onDispose(_discardChallenge);
    return const PairingGuideState();
  }

  // -- Step 0: Discovery --

  /// Starts mDNS discovery and populates [PairingGuideState.discoveredServers].
  Future<void> startDiscovery() async {
    logPipeline('pairing.guide', 'discovery started');
    state = state.copyWith(
        isDiscovering: true,
        discoveredServers: const [],
        clearLanAccess: true,
        clearScan: true);

    final mdns = ref.read(pairingGuideMdnsProvider);
    List<DiscoveredServer> results;
    try {
      results = await mdns.discover(timeout: kDiscoveryTimeout);
    } catch (e, st) {
      logPipelineError('pairing.mdns', e, st);
      results = const [];
    }

    logPipeline('pairing.guide', 'discovery done: ${results.length} hub(s)');
    // An empty list is ambiguous on Android: no hub, or the OS refused local
    // network access and every socket was EPERM'd. Ask the entitlement seam so
    // the UI can tell the two apart instead of blaming the hub.
    final lanAccess = results.isEmpty
        ? await ref.read(localNetworkAccessProvider).status()
        : null;
    state = state.copyWith(
      isDiscovering: false,
      discoveredServers: results,
      lanAccess: lanAccess,
      clearLanAccess: results.isNotEmpty,
    );
  }

  /// Asks the host for local network access (Android only from target SDK 37;
  /// a no-op elsewhere) and rescans when the user allows it.
  Future<void> requestLocalNetwork() async {
    final access = await ref.read(localNetworkAccessProvider).request();
    logPipeline('pairing.guide', 'local network request -> $access');
    state = state.copyWith(lanAccess: access);
    if (access.isGranted) await startDiscovery();
  }

  /// Pre-fills the gateway address from a discovered hub and advances to
  /// step 1 (PAIR_BY_CODE dials the gateway port directly).
  void selectServer(DiscoveredServer server) {
    _apiPort = server.apiPort;
    state = state.copyWith(
      step: PairingStep.hostInput,
      hostPort: '${server.ip}:${server.port}',
      clearHostPortError: true,
    );
  }

  /// Mobile QR path: applies a scanned `qcopy://pair` payload.
  ///
  /// Address policy: host:port always comes from the previous step — the hub
  /// the user selected (already in [PairingGuideState.hostPort]) or, while
  /// still on the discovery step, the single hub that answered mDNS. The QR
  /// contributes only the pairing code, the TOTP seed and the reference
  /// fingerprint, because a code printed for one network segment must not
  /// silently retarget the device to another address.
  ///
  /// With an address resolved this dials immediately, landing on the
  /// fingerprint step; without one (multi-hub or nothing discovered) the
  /// pairing material is carried to the input step for the user to pin.
  Future<void> applyScannedPairing(QrPayload payload) async {
    final current = state;
    var address = current.hostPort.trim();
    if (address.isEmpty && current.discoveredServers.length == 1) {
      final hub = current.discoveredServers.single;
      address = '${hub.ip}:${hub.port}';
      _apiPort = hub.apiPort;
    }

    logPipeline('pairing.guide',
        'qr scanned: code=${payload.pairingId} address=${address.isEmpty ? '<none>' : address} '
        'totpSecret=${payload.totpSecret == null ? '<absent>' : 'present'}');

    if (address.isEmpty) {
      state = current.copyWith(
        step: PairingStep.hostInput,
        pairingCode: payload.pairingId,
        scannedTotpSecret: payload.totpSecret,
        scannedFingerprint: payload.fp,
        hostPortError: 'required',
      );
      return;
    }

    state = current.copyWith(
      step: PairingStep.hostInput,
      hostPort: address,
      clearHostPortError: true,
      pairingCode: payload.pairingId,
      clearPairingCodeError: true,
      scannedTotpSecret: payload.totpSecret,
      scannedFingerprint: payload.fp,
    );
    await startPairing();
  }

  /// Jumps to step 1 without a pre-filled address (no mDNS api_port known).
  void enterManually() {
    _apiPort = null;
    state = state.copyWith(step: PairingStep.hostInput);
  }

  // -- Step 1: Host + pairing code input --

  /// Updates the host:port input text (clears any prior error).
  void setHostPort(String value) {
    state = state.copyWith(hostPort: value, clearHostPortError: true);
  }

  /// Updates the pairing code input (clears any prior error).
  void setPairingCode(String value) {
    state = state.copyWith(pairingCode: value, clearPairingCodeError: true);
  }

  /// Updates the dashboard's rotating 6-digit TOTP input.
  void setTotp(String value) {
    state = state.copyWith(
      totp: value.replaceAll(RegExp(r'[^0-9]'), ''),
      clearTotpError: true,
    );
  }

  /// Validates the host:port on focus loss (UI §6.2 step-1).
  void validateHostPort() {
    final value = state.hostPort;
    final isValid = value.isEmpty || isValidHostPort(value);
    state = state.copyWith(hostPortError: isValid ? null : 'invalid');
  }

  /// Step 1 → 2: dial the hub LAN gateway and run the PAIR_BY_CODE exchange
  /// (contract v1.2 §5).
  ///
  /// Transport failures (unreachable / timeouts) surface inline as
  /// [PairingGuideState.connectError]; code rejections (not found / used /
  /// expired / blocked) route to the failure step.
  Future<void> startPairing() async {
    final current = state;

    final hostOk = isValidHostPort(current.hostPort);
    final code = current.pairingCode.trim().toUpperCase();
    final codeOk = pairingCodePattern.hasMatch(code);

    if (!hostOk || !codeOk) {
      logPipeline('pairing.guide',
          'startPairing rejected: hostOk=$hostOk codeOk=$codeOk (code="${current.pairingCode.trim()}")');
      state = current.copyWith(
        hostPortError: hostOk ? null : 'invalid',
        pairingCodeError: codeOk ? null : 'required',
      );
      return;
    }

    final parsed = _parseHostPort(current.hostPort);
    if (parsed == null) {
      logPipeline('pairing.guide',
          'startPairing rejected: unparsable host:port "${current.hostPort}"');
      state = current.copyWith(hostPortError: 'invalid');
      return;
    }

    _discardChallenge();
    logPipeline('pairing.guide',
        'startPairing gateway=${parsed.$1}:${parsed.$2} pairCode=$code');
    state = current.copyWith(isConnecting: true, clearConnectError: true);

    try {
      final client = ref.read(lanPairingClientProvider);
      // A scanned QR carries the seed, so the 6-digit code is derived at dial
      // time — a wizard left open across a 30 s boundary never submits a stale
      // window. The manual path keeps typing the value off the dashboard.
      final secret = current.scannedTotpSecret;
      final totp = (secret == null || secret.isEmpty)
          ? current.totp.trim()
          : await const TotpGenerator().generate(secret: _base32Decode(secret));
      final challenge = await client.startPairing(
        host: parsed.$1,
        port: parsed.$2,
        pairCode: code,
        deviceName: ref.read(deviceNameProvider),
        platform: ref.read(platformNameProvider),
        totp: totp,
      );
      _challenge = challenge;

      final qrFp = current.scannedFingerprint;
      final qrMismatch = qrFp != null &&
          qrFp.isNotEmpty &&
          challenge.fingerprint.toLowerCase() != qrFp.toLowerCase();
      logPipeline('pairing.guide',
          'AUTH_CHALLENGE received, fingerprint=${challenge.fingerprint}'
          '${qrMismatch ? ' != qr fp=$qrFp' : ''}');
      state = state.copyWith(
        step: PairingStep.fingerprint,
        isConnecting: false,
        serverFingerprint: challenge.fingerprint,
        fingerprintConfirm: FingerprintConfirm.none,
        qrFingerprintMismatch: qrMismatch,
      );
    } on LanPairingException catch (e) {
      logPipelineError('pairing.lan', e);
      _applyPairingFailure(e, connectPhase: true);
    } catch (e, st) {
      logPipelineError('pairing.guide', e, st);
      state = state.copyWith(
        isConnecting: false,
        connectError: e.toString(),
      );
    }
  }

  // -- Step 2: Fingerprint --

  /// Records the user's fingerprint confirmation choice (BR-P10).
  void setFingerprintConfirm(FingerprintConfirm choice) {
    state = state.copyWith(fingerprintConfirm: choice);
  }

  /// Step 2 → 3: fingerprint confirmed — send AUTH_PROOF and await AUTH_OK.
  Future<void> confirmAndPair() async {
    final current = state;
    if (current.fingerprintConfirm != FingerprintConfirm.match) return;
    final challenge = _challenge;
    if (challenge == null) return;

    state = current.copyWith(
      step: PairingStep.handshake,
      isHandshaking: true,
    );
    logPipeline(
        'pairing.guide', 'fingerprint confirmed by user, sending AUTH_PROOF');

    try {
      final client = ref.read(lanPairingClientProvider);
      final result = await client.confirm(challenge);
      _challenge = null;

      logPipeline('pairing.guide',
          'AUTH_OK deviceId=${result.deviceId}, persisting trust material');
      // Persist the pairing trust material: device id + hub gateway address
      // + certificate for TLS pinning. The kernel client already persisted
      // the server fingerprint (TOFU anchor).
      final trust = ref.read(guideTrustStoreProvider);
      await trust.deviceIdStore.write(result.deviceId);
      await trust.hubAddressStore.write(current.hostPort);
      // The REST address (file transfer) is only known for discovered hubs;
      // manual entries rely on the startup self-heal to fill it via mDNS.
      final parsed = _parseHostPort(current.hostPort);
      final apiPort = _apiPort;
      if (parsed != null && apiPort != null) {
        final hostText = parsed.$1.contains(':') ? '[${parsed.$1}]' : parsed.$1;
        await trust.restAddressStore.write('http://$hostText:$apiPort');
      }
      await trust.serverCertStore.write(result.serverCertPem);
      logPipeline(
          'pairing.guide',
          'trust material persisted (device id, gateway address, cert'
              '${apiPort != null ? ', REST address' : ''})');

      state = state.copyWith(
        step: PairingStep.success,
        isHandshaking: false,
        result: result,
      );
    } on LanPairingException catch (e) {
      logPipelineError('pairing.lan', e);
      _applyPairingFailure(e);
    } catch (e, st) {
      logPipelineError('pairing.guide', e, st);
      state = state.copyWith(
        step: PairingStep.failure,
        isHandshaking: false,
        failureCode: PairingErrorCode.unknown,
        failureReason: e.toString(),
      );
    }
  }

  // -- Failure recovery --

  /// Clears a finished run so reopening the guide starts at discovery
  /// instead of replaying the success screen.
  void reset() {
    _discardChallenge();
    state = const PairingGuideState();
  }

  /// Returns from failure (or the fingerprint step) to step 1.
  void retryFromHostInput() {
    _discardChallenge();
    state = state.copyWith(
      step: PairingStep.hostInput,
      clearFailureCode: true,
      clearBlockedMinutes: true,
      serverFingerprint: null,
      fingerprintConfirm: FingerprintConfirm.none,
    );
  }

  /// Returns from failure to the discovery step (UI §6.2: "重新发现").
  void retryFromDiscovery() {
    _discardChallenge();
    state = state.copyWith(
      step: PairingStep.discovery,
      clearFailureCode: true,
      clearBlockedMinutes: true,
      discoveredServers: const [],
      serverFingerprint: null,
      fingerprintConfirm: FingerprintConfirm.none,
    );
    // Kick off discovery automatically.
    Future.microtask(() => startDiscovery());
  }

  // -- Internal helpers --

  void _discardChallenge() {
    _challenge?.close();
    _challenge = null;
  }

  /// Routes a [LanPairingException] to the failure step, except during the
  /// connect phase where unreachable-hub errors stay inline on step 1.
  void _applyPairingFailure(LanPairingException e,
      {bool connectPhase = false}) {
    if (connectPhase && e.code == LanPairingErrorCode.network) {
      logPipeline('pairing.guide', 'connect failed (inline): ${e.reason}');
      state = state.copyWith(isConnecting: false, connectError: e.reason);
      return;
    }

    final mapped = _mapErrorCode(e.code);
    logPipeline('pairing.guide',
        'pairing failure: wire=${e.code.name} → ui=${mapped.name}, reason=${e.reason}');
    state = state.copyWith(
      step: PairingStep.failure,
      isConnecting: false,
      isHandshaking: false,
      failureCode: mapped,
      failureReason: e.reason,
      blockedMinutes: e.code == LanPairingErrorCode.blocked ? 5 : null,
    );
  }

  /// Maps LAN wire errors onto the failure-view message routing (UI §6.3).
  PairingErrorCode _mapErrorCode(LanPairingErrorCode code) {
    switch (code) {
      case LanPairingErrorCode.invalidCode:
        // "配对码不符" copy.
        return PairingErrorCode.spake2Fail;
      case LanPairingErrorCode.used:
        return PairingErrorCode.used;
      case LanPairingErrorCode.expired:
        return PairingErrorCode.expired;
      case LanPairingErrorCode.blocked:
        return PairingErrorCode.blocked;
      case LanPairingErrorCode.malformed:
      case LanPairingErrorCode.protocol:
        return PairingErrorCode.unknown;
      case LanPairingErrorCode.network:
        return PairingErrorCode.unknown;
    }
  }

  /// Splits a validated `host:port` input. null = unparsable.
  (String, int)? _parseHostPort(String hostPort) {
    final idx = hostPort.lastIndexOf(":");
    if (idx <= 0 || idx == hostPort.length - 1) return null;
    final host = hostPort.substring(0, idx);
    final port = int.tryParse(hostPort.substring(idx + 1));
    if (host.isEmpty || port == null || port <= 0 || port > 65535) return null;
    return (host, port);
  }
}

/// The pairing guide notifier provider consumed by [PairingGuidePage].
final pairingGuideNotifierProvider =
    NotifierProvider<PairingGuideNotifier, PairingGuideState>(
        PairingGuideNotifier.new);

const String _kBase32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// Decodes the QR's RFC 4648 base32 `totp_secret` into raw bytes (`=` padding
/// ignored). Throws [FormatException] on any character outside the alphabet —
/// the hub emits uppercase, and [QrPayloadParser] already rejected empties.
List<int> _base32Decode(String input) {
  var bits = 0;
  var value = 0;
  final out = <int>[];
  for (final char in input.toUpperCase().split('')) {
    if (char == '=') continue;
    final index = _kBase32Alphabet.indexOf(char);
    if (index < 0) throw FormatException('invalid base32 character: $char');
    value = (value << 5) | index;
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return out;
}
