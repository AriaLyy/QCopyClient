/// Full-screen pairing guide (route `/pairing`, UI design §5).
///
/// One page, one shared [MobilePairingFlow]: the step machine decides which
/// view renders — scan (camera granted / denied guidance) → fingerprint
/// echo confirm → handshake → success / failure routing (§5.6). The manual
/// fallback page pushes on top and drives the same flow.
///
/// Page entry/exit (§5.3): first launch enters full screen with a PopScope
/// intercept (toast「完成配对后才能使用」); pushed entries (settings / revoked)
/// keep normal back. Exit during the handshake asks for confirmation.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/app_startup.dart' show startupBootstrapProvider;
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/router/startup_gate.dart' show needsPairingProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/pairing_providers.dart';
import 'package:qcopy_app/features/pairing/pairing_state.dart';
import 'package:qcopy_app/features/pairing/widgets/fingerprint_echo.dart';
import 'package:qcopy_app/features/pairing/widgets/pairing_step_indicator.dart';
import 'package:qcopy_app/features/pairing/widgets/scan_frame.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show PairingResult;

/// The pairing guide page (route `/pairing`).
class PairingPage extends ConsumerStatefulWidget {
  /// Constructs the page.
  const PairingPage({super.key});

  @override
  ConsumerState<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends ConsumerState<PairingPage> {
  StreamSubscription<String>? _detections;

  /// Debounce: the same QR fires at most once every 3s (UI §5.3).
  String? _lastCode;
  DateTime _lastCodeAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Camera lifecycle (UI §5.3): request permission on entry; the denial
      // branch renders the guidance state (PM decision 3).
      ref.read(pairingScanProvider.notifier).start();
      _detections =
          ref.read(qrScannerProvider).detections.listen(_onCode);
    });
  }

  @override
  void dispose() {
    _detections?.cancel();
    super.dispose();
  }

  void _onCode(String code) {
    HapticFeedback.mediumImpact();
    final now = DateTime.now();
    if (code == _lastCode &&
        now.difference(_lastCodeAt) < const Duration(seconds: 3)) {
      return;
    }
    _lastCode = code;
    _lastCodeAt = now;
    ref.read(mobilePairingFlowProvider).submitQr(code);
  }

  void _openManual() => Navigator.of(context).pushNamed(Routes.pairingManual);

  /// Leaves the flow after a successful pair.
  ///
  /// Entered from settings/assistant this is an ordinary route → pop. On
  /// first run the startup gate *replaced* the root with this page, so there
  /// is nothing to pop: re-entering the gate is what runs the bootstrap and
  /// arms the resident session / receive / share chain with the trust
  /// material pairing just persisted (AC-T32-7). Pushing /assistant directly
  /// left the whole app silent until the next process restart.
  void _finish() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    logPipeline('pairing.page', 'done → re-entering startup gate (first-run root)');
    ref.invalidate(needsPairingProvider);
    ref.invalidate(startupBootstrapProvider);
    navigator.pushNamedAndRemoveUntil(Routes.boot, (route) => false);
  }

  void _toast(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingFlowStateProvider).valueOrNull ??
        const PairingMobileState();
    final camera = ref.watch(pairingScanProvider);
    final canLeave = ModalRoute.of(context)?.isFirst != true;

    // Seed the BLOCKED retry-disable countdown when the failure lands
    // (UI §5.6: the button stays disabled until the countdown ends).
    ref.listen(pairingFlowStateProvider, (previous, next) {
      final failure = next.valueOrNull?.failure;
      if (failure != null && failure.kind == PairingFailureKind.blocked) {
        ref
            .read(blockedCountdownProvider.notifier)
            .start(failure.blockedSeconds ?? 300);
      }
    });

    final Widget body;
    switch (state.step) {
      case PairingMobileStep.idle:
      case PairingMobileStep.scanning:
        body = camera == CameraAccessStatus.denied
            ? _DeniedGuidanceView(onManual: _openManual)
            : _buildScanView(l10n, theme, state);
      case PairingMobileStep.confirmFingerprint:
        body = _buildFingerprintView(l10n, theme, state);
      case PairingMobileStep.pairing:
        body = _HandshakeView(l10n: l10n);
      case PairingMobileStep.result:
        body = state.isSuccessful
            ? _SuccessView(l10n: l10n, result: state.result!, onDone: _finish)
            : _FailureView(
                l10n: l10n,
                failure: state.failure!,
                blockedLeft: ref.watch(blockedCountdownProvider),
                onRetryScan: () {
                  ref
                      .read(blockedCountdownProvider.notifier)
                      .reset();
                  ref.read(mobilePairingFlowProvider).resetToScan();
                },
                onRetryHandshake: () => ref
                    .read(mobilePairingFlowProvider)
                    .confirmFingerprint(),
                onManual: _openManual,
              );
    }

    return PopScope(
      canPop: canLeave,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _toast(l10n.pairingBackBlockedToast);
      },
      child: Scaffold(
        backgroundColor: state.step == PairingMobileStep.scanning ||
                state.step == PairingMobileStep.idle
            ? Colors.black
            : null,
        body: SafeArea(child: body),
      ),
    );
  }

  // -- Step m1: scan ----------------------------------------------------------

  Widget _buildScanView(
      AppLocalizations l10n, ThemeData theme, PairingMobileState state) {
    return Stack(
      children: [
        // Live preview when the injected scanner has a camera; tests render
        // the frame alone (no platform view on the host VM).
        Positioned.fill(child: buildScanPreview(ref) ?? const SizedBox()),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
            ),
          ),
        ),
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(QCopySpacing.space3),
              child: Row(
                children: [
                  Expanded(
                    child: PairingStepIndicator(
                      labels: [
                        l10n.pairingStepScan,
                        l10n.pairingStepFingerprint,
                        l10n.pairingStepHandshake,
                      ],
                      currentIndex: 0,
                    ),
                  ),
                  _CloseButton(onPressed: () => _onClosePressed(l10n)),
                ],
              ),
            ),
            const Spacer(),
            ScanFrame(invalid: state.invalidQr),
            SizedBox(height: QCopySpacing.space4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space6),
              child: Text(
                l10n.pairingScanHint,
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
            if (state.invalidQr)
              Padding(
                padding: const EdgeInsets.only(top: QCopySpacing.space2),
                child: Text(
                  l10n.pairingInvalidQr,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.brightness == Brightness.dark
                        ? QCopyColors.statusOfflineDark
                        : QCopyColors.statusOfflineLight,
                  ),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(QCopySpacing.space4),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    // PRD §5: labelled toggle — the on/off state is part of
                    // the announcement (TalkBack/VoiceOver read "已开启/已关闭").
                    child: Semantics(
                      button: true,
                      toggled: ref.watch(torchOnProvider),
                      label: l10n.pairingTorchTooltip,
                      child: IconButton(
                        tooltip: l10n.pairingTorchTooltip,
                        onPressed: () =>
                            ref.read(pairingScanProvider.notifier).toggleTorch(),
                        icon: Icon(
                          ref.watch(torchOnProvider)
                              ? Icons.flash_on
                              : Icons.flash_off,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  // PRD §5: the trailing "▸" glyph is visual only — the
                  // accessible name is the clean action label.
                  Semantics(
                    button: true,
                    label: l10n.pairingManualEntry,
                    child: TextButton(
                      onPressed: _openManual,
                      child: Text(
                        '${l10n.pairingManualEntry} ▸',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _onClosePressed(AppLocalizations l10n) async {
    final state = ref.read(pairingFlowStateProvider).valueOrNull;
    final inHandshake = state?.step == PairingMobileStep.pairing;
    final canLeave = ModalRoute.of(context)?.isFirst != true;

    if (!canLeave) {
      _toast(l10n.pairingBackBlockedToast);
      return;
    }
    if (inHandshake) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.pairingExitDialogTitle),
          content: Text(l10n.pairingExitDialogBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.actionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.pairingExitDialogExit),
            ),
          ],
        ),
      );
      if (leave == true && mounted) Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop();
  }

  // -- Step m2: fingerprint echo (PM decision 4) ------------------------------

  Widget _buildFingerprintView(
      AppLocalizations l10n, ThemeData theme, PairingMobileState state) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(QCopySpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PairingStepIndicator(
            labels: [
              l10n.pairingStepScan,
              l10n.pairingStepFingerprint,
              l10n.pairingStepHandshake,
            ],
            currentIndex: 1,
          ),
          SizedBox(height: QCopySpacing.space8),
          Text(
            l10n.pairingFingerprintTitle,
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          SizedBox(height: QCopySpacing.space2),
          Text(
            l10n.pairingFingerprintOob,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          SizedBox(height: QCopySpacing.space3),
          Card(
            color: theme.colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.all(QCopySpacing.space4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        l10n.pairingFingerprintAddressLabel,
                        style: theme.textTheme.bodySmall,
                      ),
                      const Spacer(),
                      Text(
                        state.displayHostPort,
                        style: TextStyle(
                          fontFamily: QCopyTypography.monoFontFamily,
                          fontSize: QCopyTypographyCompact.monoMd,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: QCopySpacing.space6),
                  Text(l10n.pairingFingerprintLabel,
                      style: theme.textTheme.bodySmall),
                  FingerprintEcho(groups: state.fingerprintGroups),
                ],
              ),
            ),
          ),
          SizedBox(height: QCopySpacing.space2),
          Text(
            l10n.pairingFingerprintHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          SizedBox(height: QCopySpacing.space6),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: state.isFetchingHello
                  ? null
                  : () =>
                      ref.read(mobilePairingFlowProvider).confirmFingerprint(),
              child: Text(l10n.pairingFingerprintConfirm),
            ),
          ),
          TextButton(
            onPressed: () => _confirmMismatch(l10n),
            child: Text(
              l10n.pairingFingerprintMismatchLink,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmMismatch(AppLocalizations l10n) async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.pairingMismatchDialogTitle),
        content: Text(l10n.pairingMismatchDialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.pairingMismatchDialogStop),
          ),
        ],
      ),
    );
    if (stop == true && mounted) {
      await ref.read(mobilePairingFlowProvider).reportMismatch();
    }
  }
}

// ---------------------------------------------------------------------------
// Sub views (stateless, driven by the flow state / callbacks)
// ---------------------------------------------------------------------------

/// The 48dp close affordance for the scan view.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: 48,
      height: 48,
      // PRD §5: explicit label for the icon-only close affordance.
      child: Semantics(
        button: true,
        label: l10n.pairingCloseTooltip,
        child: IconButton(
          tooltip: l10n.pairingCloseTooltip,
          onPressed: onPressed,
          icon: const Icon(Icons.close, color: Colors.white),
        ),
      ),
    );
  }
}

/// Camera-denied guidance state (PM decision 3): manual entry stays primary.
class _DeniedGuidanceView extends StatelessWidget {
  const _DeniedGuidanceView({required this.onManual});

  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.no_photography,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            SizedBox(height: QCopySpacing.space4),
            Text(l10n.pairingCameraDeniedTitle,
                style: theme.textTheme.titleMedium),
            SizedBox(height: QCopySpacing.space2),
            Text(
              l10n.pairingCameraDeniedBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: QCopySpacing.space6),
            FilledButton(onPressed: onManual, child: Text(l10n.pairingCameraDeniedAction)),
          ],
        ),
      ),
    );
  }
}

/// Step m3: handshake spinner (TOTP computed automatically from the QR secret).
class _HandshakeView extends StatelessWidget {
  const _HandshakeView({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: theme.brightness == Brightness.dark
                  ? QCopyColors.brandDark
                  : QCopyColors.brandLight,
            ),
          ),
          SizedBox(height: QCopySpacing.space6),
          Text(l10n.pairingHandshakeTitle, style: theme.textTheme.titleMedium),
          SizedBox(height: QCopySpacing.space2),
          Text(
            l10n.pairingHandshakeBody,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: QCopySpacing.space1),
          Text(
            l10n.pairingHandshakeHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Step m4: success — trust persisted, route replaces into the assistant.
class _SuccessView extends StatelessWidget {
  const _SuccessView({
    required this.l10n,
    required this.result,
    required this.onDone,
  });

  final AppLocalizations l10n;
  final PairingResult result;

  /// Exits through the page's first-run-aware handler.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle,
              size: 64,
              color: theme.brightness == Brightness.dark
                  ? QCopyColors.successDark
                  : QCopyColors.successLight,
            ),
            SizedBox(height: QCopySpacing.space4),
            Text(l10n.pairingSuccessTitle, style: theme.textTheme.headlineSmall),
            SizedBox(height: QCopySpacing.space3),
            Text(
              '${l10n.pairingSuccessDeviceIdLabel}  ${result.deviceId}',
              style: TextStyle(
                fontFamily: QCopyTypography.monoFontFamily,
                fontSize: QCopyTypographyCompact.monoMd,
                color: theme.colorScheme.onSurface,
              ),
            ),
            SizedBox(height: QCopySpacing.space2),
            Text(
              l10n.pairingSuccessBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: QCopySpacing.space6),
            FilledButton(
              onPressed: onDone,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: QCopySpacing.space4),
                child: Text(l10n.pairingSuccessDone),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Failure card with the §5.6 routed copy and actions.
class _FailureView extends StatelessWidget {
  const _FailureView({
    required this.l10n,
    required this.failure,
    required this.blockedLeft,
    required this.onRetryScan,
    required this.onRetryHandshake,
    required this.onManual,
  });

  final AppLocalizations l10n;
  final PairingMobileFailure failure;
  final int? blockedLeft;
  final VoidCallback onRetryScan;
  final VoidCallback onRetryHandshake;
  final VoidCallback onManual;

  (String, String) get _copy {
    switch (failure.kind) {
      case PairingFailureKind.spake2Fail:
        return (l10n.pairingFailSpake2Reason, l10n.pairingFailSpake2Advice);
      case PairingFailureKind.sigFail:
        return (l10n.pairingFailSigReason, l10n.pairingFailSigAdvice);
      case PairingFailureKind.used:
        return (l10n.pairingFailUsedReason, l10n.pairingFailUsedAdvice);
      case PairingFailureKind.expired:
        return (l10n.pairingFailExpiredReason, l10n.pairingFailExpiredAdvice);
      case PairingFailureKind.blocked:
        // The advice slot carries the live unban countdown (built below).
        return (l10n.pairingFailBlockedReason, l10n.pairingFailBlockedReason);
      case PairingFailureKind.network:
        return (l10n.pairingFailNetworkReason, l10n.pairingFailNetworkAdvice);
      case PairingFailureKind.mismatch:
        return (l10n.pairingFailMismatchReason, l10n.pairingFailMismatchAdvice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (reason, advice) = _copy;
    final danger = theme.brightness == Brightness.dark
        ? QCopyColors.dangerDark
        : QCopyColors.dangerLight;
    final isNetwork = failure.kind == PairingFailureKind.network;
    final isBlocked = failure.kind == PairingFailureKind.blocked;
    final primaryLabel =
        isNetwork ? l10n.pairingRetry : l10n.pairingRetryScan;
    final primaryAction = isNetwork ? onRetryHandshake : onRetryScan;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.cancel, size: 48, color: danger),
            SizedBox(height: QCopySpacing.space4),
            Text(
              l10n.pairingFailureTitle,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: QCopySpacing.space4),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(QCopySpacing.space4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.pairingFailureReasonLabel,
                        style: theme.textTheme.bodySmall),
                    Text(reason, style: theme.textTheme.bodyMedium),
                    SizedBox(height: QCopySpacing.space2),
                    Text(l10n.pairingFailureAdviceLabel,
                        style: theme.textTheme.bodySmall),
                    Text(
                      isBlocked
                          ? l10n.pairingBlockedCountdown(
                              ((blockedLeft ?? 300) + 59) ~/ 60)
                          : advice,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: QCopySpacing.space6),
            SizedBox(
              height: 48,
              child: FilledButton(
                // BLOCKED: the retry stays disabled until the unban
                // countdown finishes (UI §5.6); the countdown itself lives
                // in the advice row above.
                onPressed: isBlocked && blockedLeft != null ? null : primaryAction,
                child: Text(primaryLabel),
              ),
            ),
            TextButton(
              onPressed: onManual,
              child: Text(l10n.pairingUseManual),
            ),
          ],
        ),
      ),
    );
  }
}
