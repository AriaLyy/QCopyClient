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
  /// The scan entry lives on the discovery step, so nothing has been picked
  /// yet and **the QR is the address source**: contract §7 puts the LAN
  /// gateway port in `port` (the value mDNS advertises, and what PAIR_BY_CODE
  /// dials) and the REST port in `api_port`. When discovery already answered
  /// for that host its record is preferred, so the address and the REST port
  /// stay the pair the wizard would have used anyway.
  ///
  /// A payload without a code (a hub predating the `totp=` field) parks on the
  /// input step with everything else filled, because the code cannot be
  /// derived locally — the seed deliberately never leaves the hub.
  Future<void> applyScannedPairing(QrPayload payload) async {
    final current = state;
    DiscoveredServer? hub;
    for (final server in current.discoveredServers) {
      if (server.ip == payload.host) {
        hub = server;
        break;
      }
    }
    final port = hub?.port ?? payload.port;
    final address = '${payload.host}:$port';
    // Discovery wins when it matched; otherwise the QR's own `api_port` fills
    // the REST address (pre-split payloads simply omit it, as before).
    _apiPort = hub?.apiPort ?? payload.apiPort;

    logPipeline('pairing.guide',
        'qr scanned: code=${payload.pairingId} address=$address'
        '${hub == null ? ' (qr port, no discovery match)' : ' (gateway from discovery)'} '
        'totp=${payload.totp == null ? '<absent>' : 'present'}');

    state = current.copyWith(
      step: PairingStep.hostInput,
      hostPort: address,
      clearHostPortError: true,
      pairingCode: payload.pairingId,
      clearPairingCodeError: true,
      scannedTotp: payload.totp,
      scannedFingerprint: payload.fp,
    );

    if (payload.totp == null || payload.totp!.isEmpty) {
      // Nothing to dial with: the hub still has to be told the code by hand.
      return;
    }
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
  ///
  /// Clears any previously scanned TOTP so a manually entered code always wins
  /// over an expired QR code from an earlier attempt.
  void setTotp(String value) {
    state = state.copyWith(
      totp: value.replaceAll(RegExp(r'[^0-9]'), ''),
      clearTotpError: true,
      clearScannedTotp: true,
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
      // A scanned QR carries the current code directly; the manual path uses
      // what the user typed off the dashboard. The seed never reaches here, so
      // the code cannot be re-derived at dial time — lingering past the step
      // (+ the hub's ±1 step grace) means rescanning.
      final scanned = current.scannedTotp;
      final totp = (scanned == null || scanned.isEmpty)
          ? current.totp.trim()
          : scanned.trim();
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
      // The REST address (file transfer) comes from mDNS discovery or the
      // scanned QR's `api_port`; a purely hand-typed address has neither and
      // relies on the startup self-heal to fill it via mDNS.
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
        failureCode: PairingFailureCode.unknown,
        failureReason: e.toString(),
      );
    }
  }

  // -- Failure recovery --

  /// Revoked-device recovery (2026-11-28 field repro): the hub preserves the
  /// revoked device row for a known pubkey (`device_trust.pubkey` UNIQUE +
  /// re-pair refresh keeps `revoked`), so re-pairing with the SAME identity
  /// is refused by the post-pair AUTH start (AUTH_FAIL REVOKED) forever.
  /// Regenerate the ed25519 keypair — a fresh identity gets a fresh hub
  /// device row — clear the local trust records, and return to the input
  /// step. Never leaves the identity half-reset: a failed regeneration
  /// aborts before any trust is cleared.
  Future<void> resetIdentityAndRetry() async {
    try {
      await ref.read(keystoreProvider).generateKeyPair();
      logPipeline('pairing.guide', 'identity reset: keypair regenerated');
    } catch (e, st) {
      logPipelineError('pairing.guide', e, st);
      return;
    }
    try {
      await ref.read(guideTrustStoreProvider).clearTrust();
      logPipeline('pairing.guide', 'identity reset: trust records cleared');
    } catch (e, st) {
      logPipelineError('pairing.guide', e, st);
    }
    retryFromHostInput();
  }

  /// Clears a finished run so reopening the guide starts at discovery
  /// instead of replaying the success screen.
  void reset() {
    _discardChallenge();
    state = const PairingGuideState();
  }

  /// Returns from failure (or the fingerprint step) to step 1.
  ///
  /// Drops any previously scanned TOTP (it has either expired or already
  /// failed) so retrying from the input step uses the user's fresh TOTP.
  void retryFromHostInput() {
    _discardChallenge();
    state = state.copyWith(
      step: PairingStep.hostInput,
      clearFailureCode: true,
      clearBlockedMinutes: true,
      clearScannedTotp: true,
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
  PairingFailureCode _mapErrorCode(LanPairingErrorCode code) {
    switch (code) {
      case LanPairingErrorCode.invalidCode:
        // "配对码不符" copy.
        return PairingFailureCode.invalidCode;
      case LanPairingErrorCode.used:
        return PairingFailureCode.used;
      case LanPairingErrorCode.expired:
        return PairingFailureCode.expired;
      case LanPairingErrorCode.blocked:
        return PairingFailureCode.blocked;
      case LanPairingErrorCode.revoked:
        return PairingFailureCode.revoked;
      case LanPairingErrorCode.malformed:
      case LanPairingErrorCode.protocol:
        return PairingFailureCode.unknown;
      case LanPairingErrorCode.network:
        return PairingFailureCode.unknown;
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

