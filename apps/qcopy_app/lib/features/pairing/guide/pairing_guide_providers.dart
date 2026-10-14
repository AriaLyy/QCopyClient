// T-22 (§8 / UI §6): Riverpod providers for the pairing guide window.
//
// This file wires the pairing guide page to its dependencies:
//   [lanPairingClientProvider]     — LanPairingClient (hub LAN gateway
//                                    session AUTH), override point.
//   [pairingServiceProvider]       — kernel REST SPAKE2 pairing client.
//   [pairingGuideMdnsProvider]     — MdnsInterface (T-13), override point.
//   [pairingGuideNotifierProvider] — Notifier managing the 4-step
//                                    PageView state machine.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/pairing_seams.dart' show pairingServiceProvider;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/host_port_validator.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

export 'package:qcopy_app/core/di/pairing_seams.dart' show pairingServiceProvider;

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
/// The guide is desktop-first but the stores are platform-neutral secure
/// storage, shared with the mobile pairing flow (same keys, same bootstrap).
final guideTrustStoreProvider = Provider<SecureTrustStore>((ref) {
  return ref.watch(secureTrustStoreProvider);
});

/// Human-readable device name submitted with the pairing complete request.
final deviceNameProvider = Provider<String>((ref) {
  try {
    final name = Platform.localHostname;
    return name.isEmpty ? 'QCopy Desktop' : name;
  } catch (_) {
    return 'QCopy Desktop';
  }
});

/// Platform string submitted with the pairing complete request.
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
///   * **setHostPort / setPairingCode / setTotp** — update the inputs.
///   * **validateHostPort** — runs focus-loss validation.
///   * **startPairing** — REST SPAKE2 hello, lands on the fingerprint step.
///   * **setFingerprintConfirm** — user confirms/rejects fingerprint.
///   * **confirmAndPair** — SPAKE2 complete + gateway session AUTH, persists
///     the trust material.
///   * **retryFromHostInput / retryFromDiscovery** — failure recovery.
///
/// A plain [Notifier], not an `AsyncNotifier`: riverpod 2.6.1 silently drops
/// `state = AsyncData(...)` writes made after an `await` inside a notifier
/// method, which froze the wizard mid-handshake.
class PairingGuideNotifier extends Notifier<PairingGuideState> {
  /// Live connection held between the challenge (step 2) and the proof
  /// (step 3). Not view state — closed on every exit path.
  LanPairingChallenge? _challenge;

  /// Live REST pairing session values (v1.2.1 §3.4.1): the hello response is
  /// held between step 1 (fetchHello) and step 2→3 (completePairing).
  PairingHelloResponse? _hello;

  /// Gateway port for the post-pairing session AUTH (mDNS TXT "port", or the
  /// contract default 9443 on the manual path).
  int? _gatewayPort;

  @override
  PairingGuideState build() {
    ref.onDispose(_discardChallenge);
    return const PairingGuideState();
  }

  // -- Step 0: Discovery --

  /// Starts mDNS discovery and populates [PairingGuideState.discoveredServers].
  Future<void> startDiscovery() async {
    logPipeline('pairing.guide', 'discovery started');
    state = state.copyWith(isDiscovering: true, discoveredServers: const []);

    final mdns = ref.read(pairingGuideMdnsProvider);
    List<DiscoveredServer> results;
    try {
      results = await mdns.discover(timeout: kDiscoveryTimeout);
    } catch (e, st) {
      logPipelineError('pairing.mdns', e, st);
      results = const [];
    }

    logPipeline('pairing.guide', 'discovery done: ${results.length} hub(s)');
    state = state.copyWith(
      isDiscovering: false,
      discoveredServers: results,
    );
  }

  /// Pre-fills host:port from a discovered hub and advances to step 1.
  void selectServer(DiscoveredServer server) {
    // Pairing runs over REST (mDNS TXT api_port); the gateway port is kept
    // for the post-pairing session AUTH.
    final restPort = server.apiPort ?? server.port;
    _gatewayPort = server.port;
    final hostPort = '${server.ip}:$restPort';
    state = state.copyWith(
      step: PairingStep.hostInput,
      hostPort: hostPort,
      clearHostPortError: true,
    );
  }

  /// Jumps to step 1 without a pre-filled address.
  void enterManually() {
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

  /// Updates the TOTP input (digits only; clears any prior error).
  void setTotp(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    state = state.copyWith(totp: digits, clearTotpError: true);
  }

  /// Validates the host:port on focus loss (UI §6.2 step-1).
  void validateHostPort() {
    final value = state.hostPort;
    final isValid = value.isEmpty || isValidHostPort(value);
    state = state.copyWith(hostPortError: isValid ? null : 'invalid');
  }

  /// Step 1 → 2: dial the hub REST pairing endpoint and fetch the SPAKE2
  /// hello (contract v1.2.1 §3.4.1).
  ///
  /// Transport failures (unreachable / 5xx) surface inline as
  /// [PairingGuideState.helloError]; code rejections (not found / used /
  /// expired / blocked) route to the failure step.
  Future<void> startPairing() async {
    final current = state;

    final hostOk = isValidHostPort(current.hostPort);
    final code = current.pairingCode.trim().toUpperCase();
    final codeOk = pairingCodePattern.hasMatch(code);
    final totp = current.totp.trim();
    final totpOk = RegExp(r'^[0-9]{6}$').hasMatch(totp);

    if (!hostOk || !codeOk || !totpOk) {
      logPipeline('pairing.guide',
          'startPairing rejected: hostOk=$hostOk codeOk=$codeOk totpOk=$totpOk (code="${current.pairingCode.trim()}")');
      state = current.copyWith(
        hostPortError: hostOk ? null : 'invalid',
        pairingCodeError: codeOk ? null : 'required',
        totpError: totpOk ? null : 'required',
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
    _hello = null;
    logPipeline('pairing.guide',
        'startPairing host=${parsed.$1}:${parsed.$2} pairingId=$code');
    state = current.copyWith(isConnecting: true, clearHelloError: true);

    try {
      // v1.2.1 §3.4.1 step 1: REST hello against the hub api_port. The TOTP
      // travels as the SPAKE2 password in completePairing.
      final pairing = ref.read(pairingServiceProvider);
      pairing.setEndpoint(parsed.$1, parsed.$2);
      final hello = await pairing.fetchHello(code);
      _hello = hello;

      logPipeline('pairing.guide',
          'hello received, fingerprint=${hello.serverFingerprint}');
      state = state.copyWith(
        step: PairingStep.fingerprint,
        isConnecting: false,
        serverFingerprint: hello.serverFingerprint,
        fingerprintConfirm: FingerprintConfirm.none,
      );
    } on PairingException catch (e) {
      logPipelineError('pairing.rest', e);
      _applyRestFailure(e, connectPhase: true);
    } catch (e, st) {
      logPipelineError('pairing.rest', e, st);
      state = state.copyWith(
        isConnecting: false,
        helloError: e.toString(),
      );
    }
  }

  // -- Step 2: Fingerprint --

  /// Records the user's fingerprint confirmation choice (BR-P10).
  void setFingerprintConfirm(FingerprintConfirm choice) {
    state = state.copyWith(fingerprintConfirm: choice);
  }

  /// Step 2 → 3: fingerprint confirmed — run SPAKE2 complete, then the
  /// gateway session AUTH.
  Future<void> confirmAndPair() async {
    final current = state;
    if (current.fingerprintConfirm != FingerprintConfirm.match) return;
    final hello = _hello;
    if (hello == null) return;

    state = current.copyWith(
      step: PairingStep.handshake,
      isHandshaking: true,
    );
    logPipeline('pairing.guide',
        'fingerprint confirmed by user, running SPAKE2 complete');

    try {
      // v1.2.1 §3.4.1 step 4: SPAKE2 + AEAD proof → device registration.
      final pairing = ref.read(pairingServiceProvider);
      final paired = await pairing.completePairing(
        pairingId: current.pairingCode.trim().toUpperCase(),
        totpPassword: current.totp.trim(),
        hello: hello,
        deviceName: ref.read(deviceNameProvider),
        platform: ref.read(platformNameProvider),
      );
      _hello = null;

      logPipeline('pairing.guide',
          'complete ok deviceId=${paired.deviceId}, gateway AUTH next');
      // Session AUTH on the LAN gateway (contract v1.2 §3): the REST pairing
      // port is not the session transport; dial the gateway (mDNS TXT port,
      // default 9443) with the freshly-assigned device id.
      final parsed = _parseHostPort(current.hostPort);
      final gatewayHost = parsed?.$1 ?? current.hostPort;
      final gatewayPort = _gatewayPort ?? 9443;
      final client = ref.read(lanPairingClientProvider);
      final result = await client.authenticate(
        host: gatewayHost,
        port: gatewayPort,
        deviceId: paired.deviceId,
      );

      logPipeline('pairing.guide',
          'AUTH_OK deviceId=${result.deviceId}, persisting trust material');
      // Persist the pairing trust material (mirrors the mobile flow's W6/W7
      // producers): device id + hub gateway address + certificate for TLS
      // pinning. The kernel clients already persisted the server fingerprint.
      final trust = ref.read(guideTrustStoreProvider);
      await trust.deviceIdStore.write(result.deviceId);
      await trust.hubAddressStore.write("$gatewayHost:$gatewayPort");
      // Pairing ran against the REST endpoint (hello/complete) — file
      // upload/download needs it kept separately from the gateway address.
      // The scheme is recorded too: the pairing transport speaks plain HTTP
      // to dev hubs, and the file path must hit the same endpoint shape.
      if (parsed != null) {
        final hostText = parsed.$1.contains(':') ? '[${parsed.$1}]' : parsed.$1;
        await trust.restAddressStore.write('http://$hostText:${parsed.$2}');
      }
      await trust.serverCertStore.write(result.serverCertPem);
      logPipeline('pairing.guide',
          'trust material persisted (device id, gateway + REST address, cert)');

      state = state.copyWith(
        step: PairingStep.success,
        isHandshaking: false,
        result: result,
      );
    } on PairingException catch (e) {
      logPipelineError('pairing.rest', e);
      _applyRestFailure(e);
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
    _hello = null;
  }

  /// Routes a [LanPairingException] to the failure step, except during the
  /// connect phase where unreachable-hub errors stay inline on step 1.
  void _applyPairingFailure(LanPairingException e,
      {bool connectPhase = false}) {
    if (connectPhase && e.code == LanPairingErrorCode.network) {
      logPipeline('pairing.guide', 'connect failed (inline): ${e.reason}');
      state = state.copyWith(isConnecting: false, helloError: e.reason);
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

  /// Routes a REST [PairingException] (§5.2 codes) to the failure step,
  /// except during the connect phase where unreachable-hub errors stay
  /// inline on step 1.
  void _applyRestFailure(PairingException e, {bool connectPhase = false}) {
    if (connectPhase &&
        ((e.statusCode ?? 0) == 0 || (e.statusCode ?? 0) >= 500)) {
      logPipeline('pairing.guide', 'connect failed (inline): ${e.reason}');
      state = state.copyWith(isConnecting: false, helloError: e.reason);
      return;
    }

    logPipeline('pairing.guide',
        'pairing failure: wire=${e.code.name} reason=${e.reason}');
    state = state.copyWith(
      step: PairingStep.failure,
      isConnecting: false,
      isHandshaking: false,
      failureCode: e.code,
      failureReason: e.reason,
      blockedMinutes: e.code == PairingErrorCode.blocked ? 5 : null,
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
