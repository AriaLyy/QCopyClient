// T-22 (UI §6): Pairing guide page — 4-step wizard frame over the LAN
// PAIR_BY_CODE state machine.
//
// Layout: title bar → progress rail → step content → action bar. The action
// bar is owned by the page, not by the individual steps, so the primary CTA
// sits in the same place on every step and Back always resolves to the real
// predecessor step through [PairingGuideNotifier].
//
// The PageView stays programmatic (swipe disabled) to enforce the state
// machine, but each transition slides so forward/back keep a spatial direction;
// under reduce-motion the slide collapses to a jump. Escape closes the wizard.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show hostIsDesktopArm;
import 'package:qcopy_app/features/pairing/guide/widgets/qr_scan_page.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_discovery.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_fingerprint.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_handshake.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_host_input.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_indicator.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';

/// The pairing guide page (T-22).
///
/// Displays a 4-step wizard guiding the user from mDNS discovery through the
/// LAN PAIR_BY_CODE handshake. State transitions are driven by
/// [PairingGuideNotifier]; the PageView controller is synced to
/// [PairingGuideState.step] on each build.
class PairingGuidePage extends ConsumerStatefulWidget {
  /// Creates the pairing guide page.
  const PairingGuidePage({
    super.key,
    this.onDone,
  });

  /// Called when the user taps "Done" on the success screen.
  final VoidCallback? onDone;

  @override
  ConsumerState<PairingGuidePage> createState() => _PairingGuidePageState();
}

class _PairingGuidePageState extends ConsumerState<PairingGuidePage> {
  late final PageController _pageController;
  int _shownPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    // The notifier outlives the route; a completed run must not be replayed
    // when the tray reopens the guide.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(pairingGuideNotifierProvider).step == PairingStep.success) {
        ref.read(pairingGuideNotifierProvider.notifier).reset();
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// Maps a pairing step to its PageView index (0–3).
  int _pageForStep(PairingStep step) {
    switch (step) {
      case PairingStep.discovery:
        return 0;
      case PairingStep.hostInput:
        return 1;
      case PairingStep.fingerprint:
        return 2;
      case PairingStep.handshake:
      case PairingStep.success:
      case PairingStep.failure:
        return 3;
    }
  }

  void _close() {
    // Leaving the SUCCESS screen must complete the pairing handoff (session
    // activation / re-arm) exactly like the Done button — a bare pop would
    // strand the fresh trust material with a dead session (2026-11-28).
    if (ref.read(pairingGuideNotifierProvider).step == PairingStep.success) {
      unawaited(finishPairingRun(context, ref));
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _syncPage(int target, {required bool animated}) {
    if (!_pageController.hasClients) {
      _shownPage = target;
      return;
    }
    if (_shownPage == target) return;
    _shownPage = target;
    if (animated) {
      _pageController.animateToPage(
        target,
        duration: QCopyMotion.normal,
        curve: QCopyMotion.easeOut,
      );
    } else {
      _pageController.jumpToPage(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider);
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    final targetPage = _pageForStep(state.step);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncPage(targetPage, animated: !reduceMotion);
    });

    // 液态玻璃 B (B-final focus shell): on the shell bands the wizard is a
    // glass card inside the focus sheet — the page itself is transparent so
    // the aurora + focus glass show through. The phone band keeps the
    // legacy opaque window (zero regression).
    final inShellBand = QCopyShellScope.modeOf(context) != QCopyShellMode.none;

    return QCopyStyleScope.macos(
      child: Scaffold(
        backgroundColor: inShellBand
            ? Colors.transparent
            : (theme.brightness == Brightness.light
                ? QCopyColors.bgWindowLight
                : QCopyColors.bgWindowDark),
        // The keyboard height is handled explicitly below (viewInsets padding):
        // OEM builds (HyperOS among them) have been seen reporting insets
        // unreliably through the resize path, and owning the number makes the
        // wizard behave identically everywhere. Desktop hosts report 0, so
        // this is a no-op there.
        resizeToAvoidBottomInset: false,
        body: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): _close,
          },
          child: Focus(
            autofocus: true,
            child: SafeArea(
              child: Center(
                child: Padding(
                  // Lifts the whole wizard above the IME; the step's scroll
                  // view then reveals the focused field inside what's left.
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.of(context).viewInsets.bottom,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: QCopyGuideDimens.maxContentWidth +
                          QCopySpacing.space5 * 2,
                    ),
                    child: inShellBand
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: QCopySpacing.space6,
                              vertical: QCopySpacing.space6,
                            ),
                            child: GlassPanel(
                              radius: QCopyGlassDimens.focusCardRadius,
                              child: Column(
                                children: [
                                  _GuideTitleBar(title: l10n.pairingGuideTitle),
                                  PairingStepIndicator(
                                    currentStep: state.step,
                                    isFailure:
                                        state.step == PairingStep.failure,
                                  ),
                                  Expanded(
                                    child: PageView(
                                      controller: _pageController,
                                      // Swipe is disabled — all transitions go
                                      // through the notifier, so a half-typed
                                      // form can't be scrolled away.
                                      physics: const
                                          NeverScrollableScrollPhysics(),
                                      children: [
                                        const StepDiscovery(),
                                        const StepHostInput(),
                                        const StepFingerprint(),
                                        StepHandshakeResult(
                                          key: ValueKey(
                                            'handshake-${state.step.name}',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _GuideActions(
                                    state: state,
                                    notifier: notifier,
                                    onDone: () =>
                                        finishPairingRun(context, ref),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              _GuideTitleBar(title: l10n.pairingGuideTitle),
                              PairingStepIndicator(
                                currentStep: state.step,
                                isFailure: state.step == PairingStep.failure,
                              ),
                              Expanded(
                                child: PageView(
                                  controller: _pageController,
                                  // Swipe is disabled — all transitions go through the
                                  // notifier, so a half-typed form can't be scrolled
                                  // away.
                                  physics: const NeverScrollableScrollPhysics(),
                                  children: [
                                    const StepDiscovery(),
                                    const StepHostInput(),
                                    const StepFingerprint(),
                                    StepHandshakeResult(
                                      key:
                                          ValueKey('handshake-${state.step.name}'),
                                    ),
                                  ],
                                ),
                              ),
                              _GuideActions(
                                state: state,
                                notifier: notifier,
                                onDone: () => finishPairingRun(context, ref),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Window title row: brand mark + wizard name. Replaces the generic AppBar so
/// the guide reads as a task window. Closing is the host window's own
/// chrome (and Escape), so the row carries no dismiss control.
class _GuideTitleBar extends StatelessWidget {
  const _GuideTitleBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space5,
        QCopySpacing.space4,
        QCopySpacing.space5,
        QCopySpacing.space1,
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: brand.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
            ),
            child: Icon(Icons.content_paste, size: 16, color: brand),
          ),
          const SizedBox(width: QCopySpacing.space3),
          Expanded(
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ],
      ),
    );
  }
}

/// The single bottom action bar, derived from the active step.
class _GuideActions extends StatelessWidget {
  const _GuideActions({
    required this.state,
    required this.notifier,
    required this.onDone,
  });

  final PairingGuideState state;
  final PairingGuideNotifier notifier;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    Widget? leading;
    final actions = <Widget>[];

    switch (state.step) {
      case PairingStep.discovery:
        leading = TextButton(
          // mDNS scans take 5s; a second tap would run a concurrent scan.
          onPressed: state.isDiscovering ? null : notifier.startDiscovery,
          child: Text(l10n.pairingGuideRefresh),
        );
        if (hostIsDesktopArm) {
          actions.add(
            FilledButton(
              onPressed: notifier.enterManually,
              child: Text(l10n.pairingGuideManualInput),
            ),
          );
        } else {
          // Mobile pairs two ways: read the dashboard's pairing QR, or type
          // it. The QR is self-contained (contract §7: host, gateway port and
          // REST port all ride in the payload), so scanning never waits for
          // the mDNS window — applyScannedPairing falls back to the QR's own
          // address when discovery hasn't answered yet.
          actions.add(
            FilledButton(
              onPressed: () async {
                final payload = await showQrScanPage(context);
                if (payload == null) return;
                await notifier.applyScannedPairing(payload);
              },
              child: Text(l10n.pairingGuideScanQr),
            ),
          );
          actions.add(
            OutlinedButton(
              onPressed: notifier.enterManually,
              child: Text(l10n.pairingGuideManualInput),
            ),
          );
        }
      case PairingStep.hostInput:
        leading = _BackButton(onPressed: notifier.retryFromDiscovery);
        actions.add(
          FilledButton(
            onPressed: state.isConnecting ? null : notifier.startPairing,
            child: state.isConnecting
                ? _BusyLabel(label: l10n.pairingGuideNext)
                : Text(l10n.pairingGuideNext),
          ),
        );
      case PairingStep.fingerprint:
        leading = _BackButton(onPressed: notifier.retryFromHostInput);
        actions.add(
          TextButton(
            onPressed: () {
              notifier.setFingerprintConfirm(FingerprintConfirm.mismatch);
              showFingerprintMismatchDialog(context, l10n, notifier);
            },
            style: TextButton.styleFrom(
              foregroundColor: theme.brightness == Brightness.light
                  ? QCopyColors.dangerLight
                  : QCopyColors.dangerDark,
            ),
            child: Text(l10n.pairingGuideFingerprintMismatch),
          ),
        );
        actions.add(
          FilledButton(
            // The match press is the confirmation (BR-P10) — AUTH_PROOF only
            // goes out after it.
            onPressed: () {
              notifier.setFingerprintConfirm(FingerprintConfirm.match);
              notifier.confirmAndPair();
            },
            child: Text(l10n.pairingGuideConfirmContinue),
          ),
        );
      case PairingStep.handshake:
        actions.add(
          FilledButton(
            onPressed: null,
            child: _BusyLabel(label: l10n.pairingGuideHandshaking),
          ),
        );
      case PairingStep.success:
        actions.add(
          FilledButton(onPressed: onDone, child: Text(l10n.pairingGuideDone)),
        );
      case PairingStep.failure:
        if (state.failureCode == PairingFailureCode.revoked) {
          // The hub preserves the revoked row for this pubkey — a plain
          // retry would fail identically forever. The only way back is a
          // fresh identity (new keypair → new hub device row).
          actions.add(
            FilledButton(
              onPressed: notifier.resetIdentityAndRetry,
              child: Text(l10n.pairingGuideResetIdentity),
            ),
          );
        }
        actions.add(
          TextButton(
            onPressed: notifier.retryFromHostInput,
            child: Text(l10n.pairingGuideRetryInput),
          ),
        );
        actions.add(
          FilledButton(
            onPressed: notifier.retryFromDiscovery,
            child: Text(l10n.pairingGuideRediscover),
          ),
        );
    }

    return GuideActionBar(
      leading: leading,
      actions: actions,
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isLight = Theme.of(context).brightness == Brightness.light;
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(
        Icons.arrow_back,
        size: 16,
        color: isLight
            ? QCopyColors.fgSecondaryLight
            : QCopyColors.fgSecondaryDark,
      ),
      label: Text(l10n.pairingGuideBack),
      style: TextButton.styleFrom(
        foregroundColor:
            isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark,
      ),
    );
  }
}

/// In-button busy state: keeps the label readable while the action runs.
class _BusyLabel extends StatelessWidget {
  const _BusyLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final foreground = DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onPrimary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
        ),
        const SizedBox(width: QCopySpacing.space2),
        Text(label),
      ],
    );
  }
}
