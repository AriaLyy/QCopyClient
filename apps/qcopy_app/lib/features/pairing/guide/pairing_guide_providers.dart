// T-22 (§8 / UI §6): Riverpod providers for the pairing guide window.
//
// This file wires the pairing guide page to its dependencies:
//   [pairingServiceProvider]   — PairingService (T-14), built per hub address.
//   [pairingGuideMdnsProvider] — MdnsInterface (T-13), override point.
//   [pairingGuideNotifierProvider] — AsyncNotifier managing the 5-step
//                                    PageView state machine.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/host_port_validator.dart';
import 'package:qcopy_app/platform/spake2_ffi.dart';
import 'package:qcopy_app/services/dio_pairing_transport.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

// ---------------------------------------------------------------------------
// DI seams
// ---------------------------------------------------------------------------

/// The SPAKE2 primitive, served by the Rust shim in `native/qcopy_spake2`.
///
/// Reading this throws [Spake2ShimException] with build instructions when the
/// shim is missing, which surfaces in the pairing failure banner.
final spake2ClientProvider = Provider<Spake2Client>(
  (ref) => FfiSpake2Client(),
);

/// Provides the [PairingService] for the pairing guide, bound to the hub being
/// paired with (`host:port` — the value validated on step 1).
///
/// Keyed by address because the guide learns the hub at runtime: discovery
/// pre-fills it on step 0 and the user may overwrite it on step 1.
final pairingServiceProvider = Provider.family<PairingService, String>(
  (ref, hostPort) {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ));
    ref.onDispose(dio.close);
    return PairingService(
      transport: DioPairingTransport(hostPort: hostPort, dio: dio),
      spake2: ref.watch(spake2ClientProvider),
      keystore: ref.watch(keystoreProvider),
      fingerprintStore: ref.watch(fingerprintStoreProvider),
      random: Random.secure(),
    );
  },
);

/// Provides the [MdnsInterface] for discovery (T-13).
///
/// Defaults to the app-wide [mdnsProvider]; tests override with a fake.
final pairingGuideMdnsProvider = Provider<MdnsInterface>((ref) {
  return ref.watch(mdnsProvider);
});

/// TOTP step duration (BR-P02: 30s window).
const int kTotpStepSeconds = 30;

/// Discovery timeout (US-P01: 5s).
const Duration kDiscoveryTimeout = Duration(seconds: 5);

// ---------------------------------------------------------------------------
// PairingGuideNotifier
// ---------------------------------------------------------------------------

/// Manages the 5-step pairing guide state machine (T-22).
///
/// Responsibilities:
///   * **startDiscovery** — queries mDNS, populates the server list.
///   * **selectServer** — pre-fills host:port from a discovered hub.
///   * **enterManually** — jumps to step 1 without a pre-filled address.
///   * **setHostPort / setPairingId** — update the inputs (cleared errors).
///   * **validateHostPort** — runs focus-loss validation.
///   * **proceedToHello** — validates, calls PairingService.fetchHello.
///   * **setFingerprintConfirm** — user confirms/rejects fingerprint.
///   * **setTotpDigit** — per-cell TOTP input with auto-advance.
///   * **pasteTotp** — bulk paste (6-digit string).
///   * **startHandshake** — calls PairingService.completePairing.
///   * **retryFromTotp / retryFromDiscovery** — failure recovery.
///   * **tickTotpCountdown** — called by a periodic timer each second.
class PairingGuideNotifier extends AsyncNotifier<PairingGuideState> {
  Timer? _totpTimer;

  @override
  // Synchronous on purpose: an async build opens an AsyncLoading window in
  // which the post-frame auto-startDiscovery reads state.valueOrNull == null
  // and silently returns — the "first entry never searches" bug.
  PairingGuideState build() {
    ref.onDispose(() => _totpTimer?.cancel());
    return const PairingGuideState();
  }

  // -- Step 0: Discovery --

  /// Starts mDNS discovery and populates [PairingGuideState.discoveredServers].
  Future<void> startDiscovery() async {
    final current = state.valueOrNull;
    if (current == null) return;

    state = AsyncData(current.copyWith(
      isDiscovering: true,
      discoveredServers: const [],
    ));

    final mdns = ref.read(pairingGuideMdnsProvider);
    List<DiscoveredServer> results;
    try {
      results = await mdns.discover(timeout: kDiscoveryTimeout);
    } catch (e, st) {
      logPipelineError('pairing.mdns', e, st);
      results = const [];
    }

    final latest = state.valueOrNull;
    if (latest != null) {
      state = AsyncData(latest.copyWith(
        isDiscovering: false,
        discoveredServers: results,
      ));
    }
  }

  /// Pre-fills host:port from a discovered hub and advances to step 1.
  void selectServer(DiscoveredServer server) {
    final current = state.valueOrNull;
    if (current == null) return;
    final hostPort = hostPortOf(server.ip, server.port);
    state = AsyncData(current.copyWith(
      step: PairingStep.hostInput,
      hostPort: hostPort,
      clearHostPortError: true,
    ));
  }

  /// Jumps to step 1 without a pre-filled address.
  void enterManually() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(step: PairingStep.hostInput));
  }

  // -- Step 1: Host input --

  /// Updates the host:port input text (clears any prior error).
  void setHostPort(String value) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(hostPort: value, clearHostPortError: true),
      );
    }
  }

  /// Updates the pairing ID input (clears any prior error).
  void setPairingId(String value) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(pairingId: value, clearPairingIdError: true),
      );
    }
  }

  /// Validates the host:port on focus loss (UI §6.2 step-1).
  void validateHostPort() {
    final current = state.valueOrNull;
    if (current == null) return;
    final value = current.hostPort;
    final isValid = value.isEmpty || isValidHostPort(value);
    state = AsyncData(current.copyWith(
      hostPortError: isValid ? null : 'invalid',
    ));
  }

  /// Validates inputs and calls POST /api/pairing/hello (UI §6.2 step-1→2).
  Future<void> proceedToHello() async {
    final current = state.valueOrNull;
    if (current == null) return;
    // Enter in a text field can fire while a hello request is in flight.
    if (current.isFetchingHello) return;

    // Validate host:port.
    final hostOk = isValidHostPort(current.hostPort);
    // Validate pairing ID (non-empty).
    final idOk = current.pairingId.trim().isNotEmpty;

    if (!hostOk || !idOk) {
      state = AsyncData(current.copyWith(
        hostPortError: hostOk ? null : 'invalid',
        pairingIdError: idOk ? null : 'required',
      ));
      return;
    }

    state = AsyncData(current.copyWith(
      isFetchingHello: true,
      clearHelloError: true,
    ));

    try {
      final pairing = ref.read(pairingServiceProvider(current.hostPort));
      final hello = await pairing.fetchHello(current.pairingId.trim());

      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(latest.copyWith(
          step: PairingStep.fingerprint,
          isFetchingHello: false,
          helloResponse: hello,
          fingerprintConfirm: FingerprintConfirm.none,
        ));
      }
    } catch (e, st) {
      logPipelineError('pairing.handshake', e, st);
      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(latest.copyWith(
          isFetchingHello: false,
          helloError: e.toString(),
        ));
      }
    }
  }

  // -- Step 2: Fingerprint --

  /// Records the user's fingerprint confirmation choice (BR-P10).
  void setFingerprintConfirm(FingerprintConfirm choice) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(fingerprintConfirm: choice));
    }
  }

  /// Advances from step 2 to step 3 (TOTP) after the user confirmed match.
  /// Starts the 30s countdown timer.
  void proceedToTotp() {
    final current = state.valueOrNull;
    if (current == null) return;
    if (current.fingerprintConfirm != FingerprintConfirm.match) return;

    _startTotpTimer();
    state = AsyncData(current.copyWith(
      step: PairingStep.totp,
      totp: '',
      totpRemainingSeconds: kTotpStepSeconds,
    ));
  }

  // -- Step 3: TOTP --

  /// Sets a single TOTP digit at [index] and auto-advances focus.
  /// Only digits are accepted; the string is padded to maintain position.
  void setTotpDigit(int index, String digit) {
    final current = state.valueOrNull;
    if (current == null) return;
    if (index < 0 || index >= 6) return;

    // Only accept single digits.
    final cleaned = digit.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleaned.isEmpty) return;

    final currentTotp = current.totp;
    String newTotp;
    if (index < currentTotp.length) {
      // Replace existing digit.
      newTotp = currentTotp.substring(0, index) +
          cleaned[0] +
          currentTotp.substring(index + 1);
    } else if (index == currentTotp.length) {
      // Append (normal sequential input).
      newTotp = currentTotp + cleaned[0];
    } else {
      // Gap (e.g. user jumped to a later cell) — pad with zeros.
      newTotp = currentTotp + '0' * (index - currentTotp.length) + cleaned[0];
    }
    if (newTotp.length > 6) newTotp = newTotp.substring(0, 6);

    state = AsyncData(current.copyWith(totp: newTotp));
  }

  /// Handles bulk paste of a TOTP code (UI §6.2: paste support).
  void pasteTotp(String pasted) {
    final current = state.valueOrNull;
    if (current == null) return;
    final digits = pasted.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return;
    final truncated = digits.length > 6 ? digits.substring(0, 6) : digits;
    state = AsyncData(current.copyWith(totp: truncated));
  }

  /// Clears the TOTP at [index] (Backspace on an empty cell goes to previous).
  void clearTotpDigit(int index) {
    final current = state.valueOrNull;
    if (current == null) return;
    if (index < 0 || index >= 6) return;

    if (index >= current.totp.length) return;

    final chars = current.totp.split('');
    chars.removeAt(index);
    final newTotp = chars.join();
    state = AsyncData(current.copyWith(totp: newTotp));
  }

  /// Called by a periodic timer each second to update the countdown.
  /// When the window expires, the TOTP input is cleared and a refresh toast
  /// is surfaced (UI §6.3: "配对码已刷新").
  void tickTotpCountdown() {
    final current = state.valueOrNull;
    if (current == null) return;
    if (current.step != PairingStep.totp) return;

    final remaining = current.totpRemainingSeconds - 1;
    if (remaining <= 0) {
      // Window expired: reset input and restart countdown.
      state = AsyncData(current.copyWith(
        totp: '',
        totpRemainingSeconds: kTotpStepSeconds,
      ));
    } else {
      state = AsyncData(current.copyWith(totpRemainingSeconds: remaining));
    }
  }

  // -- Step 4: Handshake --

  /// Initiates the SPAKE2 handshake by calling completePairing (UI §6.2).
  ///
  /// Re-runs `hello` first: the hub derives the SPAKE2 password from whichever
  /// TOTP window is current at hello time and can never re-derive it later
  /// (its blinding is already published), so the hello from step 1 is bound to
  /// a stale window whenever typing the code crosses a 30s boundary.
  Future<void> startHandshake() async {
    final current = state.valueOrNull;
    if (current == null) return;
    if (!current.isTotpComplete) return;
    // A second submit would burn the one-shot pairing code.
    if (current.isHandshaking) return;
    final confirmed = current.helloResponse;
    if (confirmed == null) return;

    _totpTimer?.cancel();

    state = AsyncData(current.copyWith(
      step: PairingStep.handshake,
      isHandshaking: true,
    ));

    try {
      final pairing = ref.read(pairingServiceProvider(current.hostPort));
      final pairingId = current.pairingId.trim();
      final hello = await pairing.fetchHello(pairingId);
      if (hello.serverFingerprint != confirmed.serverFingerprint) {
        // The hub's identity moved mid-pairing — a MITM signal, not something
        // to retry through.
        throw StateError(
          'hub fingerprint changed between hello attempts '
          '(${confirmed.serverFingerprint} -> ${hello.serverFingerprint})',
        );
      }

      final result = await pairing.completePairing(
        pairingId: pairingId,
        totpPassword: current.totp,
        hello: hello,
        deviceName: _deviceName(),
        platform: _platform(),
      );

      // Pairing only counts once it survives a restart: the sync session needs
      // the hub-assigned device id, the address to dial, and the certificate
      // to pin against. (The kernel persists the fingerprint itself.)
      final trust = ref.read(secureTrustStoreProvider);
      await trust.deviceIdStore.write(result.deviceId);
      await trust.hubAddressStore.write(current.hostPort.trim());
      await trust.serverCertStore.write(result.serverCertPem);

      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(latest.copyWith(
          step: PairingStep.success,
          isHandshaking: false,
          result: result,
        ));
      }
    } on PairingException catch (e, st) {
      logPipelineError('pairing.handshake', e, st);
      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(latest.copyWith(
          step: PairingStep.failure,
          isHandshaking: false,
          failureCode: e.code,
          failureReason: e.reason,
          blockedMinutes: e.code == PairingErrorCode.blocked ? 5 : null,
        ));
      }
    } catch (e, st) {
      // Not a hub verdict — a local fault (FFI shim, keystore, encoding). It
      // still has to reach the console, or the failure page is all anyone sees.
      logPipelineError('pairing.handshake', e, st);
      final latest = state.valueOrNull;
      if (latest != null) {
        state = AsyncData(latest.copyWith(
          step: PairingStep.failure,
          isHandshaking: false,
          failureCode: PairingErrorCode.unknown,
          failureReason: e.toString(),
        ));
      }
    }
  }

  // -- Failure recovery --

  /// Returns from failure to the TOTP step (UI §6.2: "返回 TOTP 步骤").
  void retryFromTotp() {
    final current = state.valueOrNull;
    if (current == null) return;
    _startTotpTimer();
    state = AsyncData(current.copyWith(
      step: PairingStep.totp,
      totp: '',
      totpRemainingSeconds: kTotpStepSeconds,
      clearFailureCode: true,
      clearBlockedMinutes: true,
    ));
  }

  /// Returns from failure to the discovery step (UI §6.2: "重新发现").
  void retryFromDiscovery() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(
      step: PairingStep.discovery,
      clearFailureCode: true,
      clearBlockedMinutes: true,
      discoveredServers: const [],
      fingerprintConfirm: FingerprintConfirm.none,
    ));
    // Kick off discovery automatically.
    Future.microtask(() => startDiscovery());
  }

  /// One step back, keeping everything the user already entered.
  ///
  /// The wizard's Back affordance lives in the window action bar, so it must
  /// resolve the real predecessor step instead of jumping to discovery (which
  /// used to discard the hub list and the typed address).
  void goBack() {
    final current = state.valueOrNull;
    if (current == null) return;

    switch (current.step) {
      case PairingStep.discovery:
        return;
      case PairingStep.hostInput:
        state = AsyncData(current.copyWith(
          step: PairingStep.discovery,
          clearHelloError: true,
        ));
      case PairingStep.fingerprint:
        state = AsyncData(current.copyWith(
          step: PairingStep.hostInput,
          clearHelloError: true,
        ));
      case PairingStep.totp:
        _totpTimer?.cancel();
        state = AsyncData(current.copyWith(step: PairingStep.fingerprint));
      case PairingStep.handshake:
      case PairingStep.success:
      case PairingStep.failure:
        return;
    }
  }

  // -- Internal helpers --

  void _startTotpTimer() {
    _totpTimer?.cancel();
    _totpTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => tickTotpCountdown(),
    );
  }

  String _deviceName() {
    // TODO: inject device name from platform (Platform.localHostname etc).
    return 'Mac';
  }

  /// The `device_trust.platform` value the hub accepts — lowercase
  /// `android | ios | macos | windows | linux | web`
  /// (hub migrations/0002_device_trust.sql CHECK constraint). `macOS` passed
  /// the whole SPAKE2 handshake and then failed the INSERT.
  ///
  /// Unlisted platforms (the ohos fork adds `TargetPlatform.ohos`) fall back to
  /// `linux` rather than breaking the switch at compile time.
  String _platform() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => 'linux',
    };
  }
}

/// The pairing guide notifier provider consumed by [PairingGuidePage].
final pairingGuideNotifierProvider =
    AsyncNotifierProvider<PairingGuideNotifier, PairingGuideState>(
        PairingGuideNotifier.new);
