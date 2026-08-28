// T-32 (UI design §5): Riverpod wiring for the mobile pairing guide.
//
// Providers exposed:
//   [pairingServiceProvider]         — kernel PairingService (override point;
//                                       the HTTP + SPAKE2 FFI adapter lands
//                                       with the cross-stack hub wiring).
//   [pairingClockProvider]           — injectable clock (tests, countdown).
//   [mobilePairingFlowProvider]      — the shared MobilePairingFlow instance
//                                       (scan and manual pages both watch it).
//   [pairingFlowStateProvider]       — StreamProvider of the flow state.
//   [pairingScanProvider]            — camera permission tri-state.
//   [torchOnProvider]                — torch toggle.
//   [manualPairingProvider]          — manual form notifier (TOTP countdown).
//   [blockedCountdownProvider]       — BLOCKED retry-disable countdown.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScanner;
import 'package:qcopy_mobile/data/platform/qr_scanner_impl.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/domain/seams/qr_scanner.dart';
import 'package:qcopy_mobile/domain/usecases/pair_via_qr.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// DI seams
// ---------------------------------------------------------------------------

/// Provides the kernel [PairingService].
///
/// The default throws: the real transport needs the Rust hub endpoint (TLS +
/// SPAKE2 FFI byte-compatibility, cross-stack TODO — see kernel
/// spake2_pairing.dart) and is wired once that adapter exists. Tests and the
/// future hub adapter override this provider (mirroring the desktop pattern).
final pairingServiceProvider = Provider<PairingService>((ref) {
  throw UnimplementedError(
    'pairingServiceProvider must be overridden with a PairingService.',
  );
});

/// Injectable clock for ttl windows and the TOTP countdown (deterministic
/// in tests).
final pairingClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// The single [MobilePairingFlow] shared by the scan page, the manual
/// fallback page and the revoked page (both paths feed one state machine).
///
/// T-37 wiring: a successful pairing persists the hub address next to the
/// device id ([SecureHubAddressStore] over the same secure storage), so the
/// next launch's bootstrap can rebuild the session without re-pairing.
/// W7 also persists the hub certificate PEM ([SecureServerCertStore]) for
/// the WS/REST TLS pinning.
final mobilePairingFlowProvider = Provider<MobilePairingFlow>((ref) {
  final trustStore = ref.watch(secureTrustStoreProvider);
  final flow = MobilePairingFlow(
    pairing: ref.watch(pairingServiceProvider),
    totp: const TotpGenerator(),
    clock: ref.watch(pairingClockProvider),
    deviceIdStore: ref.watch(deviceIdStoreProvider),
    hubAddressStore: trustStore.hubAddressStore,
    serverCertStore: trustStore.serverCertStore,
  );
  ref.onDispose(flow.dispose);
  return flow;
});

/// Reactive view of the flow state machine.
final pairingFlowStateProvider =
    StreamProvider<PairingMobileState>((ref) {
  return ref.watch(mobilePairingFlowProvider).state;
});

// ---------------------------------------------------------------------------
// Camera access (PM decision 3)
// ---------------------------------------------------------------------------

/// Camera permission tri-state driving the scan page / guidance switch.
enum CameraAccessStatus { unknown, granted, denied }

/// Resolves [QrScannerController.requestCameraAccess] into the tri-state.
class PairingScanNotifier extends Notifier<CameraAccessStatus> {
  @override
  CameraAccessStatus build() => CameraAccessStatus.unknown;

  /// Requests camera access; denial keeps the page on the guidance state
  /// (manual fallback remains available).
  Future<void> start() async {
    final granted = await ref.read(qrScannerProvider).requestCameraAccess();
    state =
        granted ? CameraAccessStatus.granted : CameraAccessStatus.denied;
  }

  /// Toggles the torch through the scanner seam and the torch state.
  void toggleTorch() {
    final next = !ref.read(torchOnProvider);
    ref.read(torchOnProvider.notifier).state = next;
    ref.read(qrScannerProvider).toggleTorch(next);
  }
}

/// Camera permission state for the scan page.
final pairingScanProvider =
    NotifierProvider<PairingScanNotifier, CameraAccessStatus>(
        PairingScanNotifier.new);

/// Torch on/off (scan page button).
final torchOnProvider = StateProvider<bool>((ref) => false);

/// Live camera preview for the scan view, or null when the injected scanner
/// has no camera (host-VM tests use fakes) — the scan frame renders alone.
///
/// Lives here (not in the page) so the page never imports the mobile_scanner
/// plugin directly; only this composition point knows the concrete adapter.
Widget? buildScanPreview(WidgetRef ref) {
  final scanner = ref.watch(qrScannerProvider);
  if (scanner is MobileQrScanner) {
    return MobileScanner(controller: scanner.controller);
  }
  return null;
}

// ---------------------------------------------------------------------------
// Manual fallback form (AC-T32-4)
// ---------------------------------------------------------------------------

/// Manages the manual host:port + TOTP form with the 30s rolling countdown.
///
/// On window rollover the six digits are cleared and [ManualFormState
/// .justExpired] is raised for one rebuild so the page can show the
/// "code refreshed" SnackBar (UI §5.3).
class ManualPairingNotifier extends Notifier<ManualFormState> {
  Timer? _timer;

  @override
  ManualFormState build() {
    ref.onDispose(() => _timer?.cancel());
    return ManualFormState(
      remainingSeconds:
          TotpWindow.remainingSeconds(ref.watch(pairingClockProvider)()),
    );
  }

  /// Starts the 1s countdown ticker (idempotent).
  void startCountdown() {
    _timer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tick(),
    );
  }

  /// Stops the ticker while the manual page is off-screen (UI §5.7: the
  /// countdown runs only for the lifetime of the manual entry view; the
  /// draft host:port and digits survive).
  void stopCountdown() {
    _timer?.cancel();
    _timer = null;
  }

  void _tick() {
    final s = state;
    final remaining = s.remainingSeconds - 1;
    if (remaining <= 0) {
      state = s.expired(
        remainingSeconds:
            TotpWindow.remainingSeconds(ref.read(pairingClockProvider)()),
      );
    } else {
      state = s.copyWith(remainingSeconds: remaining);
    }
  }

  /// Updates the host:port text (clears the error sentinel, UI §5.3).
  void setHostPort(String value) {
    state = state.copyWith(hostPort: value, hostPortError: false);
  }

  /// Focus-loss validation of the host:port field.
  void validateHostPort() {
    state = state.copyWith(hostPortError: !validateManualHostPort(state.hostPort));
  }

  /// One digit into the TOTP cells (auto-advance handled by the field).
  void withDigit(String digit) => state = state.withDigit(digit);

  /// Backspace on the TOTP cells.
  void backspace() => state = state.backspace();

  /// Bulk paste into the TOTP cells.
  void pasteTotp(String pasted) => state = state.withPastedTotp(pasted);

  /// Consumes the one-shot [ManualFormState.justExpired] flag after the page
  /// has shown the "code refreshed" SnackBar (UI §5.3).
  void consumeExpiry() {
    if (state.justExpired) {
      state = state.copyWith(justExpired: false);
    }
  }

  /// Submits the form into the shared [MobilePairingFlow]; the flow state
  /// moves to confirmFingerprint (or keeps scanning with error sentinels).
  Future<void> submit() async {
    await ref
        .read(mobilePairingFlowProvider)
        .submitManual(state.hostPort, state.totp);
  }
}

/// The manual form state.
final manualPairingProvider =
    NotifierProvider<ManualPairingNotifier, ManualFormState>(
        ManualPairingNotifier.new);

// ---------------------------------------------------------------------------
// BLOCKED countdown (AC-T32-5)
// ---------------------------------------------------------------------------

/// Counts down the BLOCKED retry-disable window; `null` = not blocked /
/// countdown finished (button re-enabled).
class BlockedCountdownNotifier extends Notifier<int?> {
  Timer? _timer;

  @override
  int? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  /// Seeds the countdown from [PairingMobileFailure.blockedSeconds].
  void start(int seconds) {
    _timer?.cancel();
    state = seconds;
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        final value = state;
        if (value == null) {
          _timer?.cancel();
          return;
        }
        state = value - 1 <= 0 ? null : value - 1;
      },
    );
  }

  /// Cancels any running countdown (e.g. the user left the failure page).
  void reset() {
    _timer?.cancel();
    state = null;
  }
}

/// The BLOCKED retry-disable countdown (seconds left, null = enabled).
final blockedCountdownProvider =
    NotifierProvider<BlockedCountdownNotifier, int?>(
        BlockedCountdownNotifier.new);
