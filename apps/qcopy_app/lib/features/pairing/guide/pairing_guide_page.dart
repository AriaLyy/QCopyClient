// T-22 (UI §6): Pairing guide page — 4-step PageView state machine.
//
// Assembles the discovery, host+code input, fingerprint, and handshake/result
// steps into a single window. A top [PairingStepIndicator] tracks progress.
// The PageView is controlled programmatically (swipe disabled) to enforce the
// state-machine transitions defined in [PairingGuideNotifier].
//
// The page is designed to open in a standalone desktop window (AC-T22-6).
// Success calls onDone; failure routes to the error step within the same view.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_discovery.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_fingerprint.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_handshake.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_host_input.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_indicator.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider);

    // Sync PageController with the state step.
    final targetPage = _pageForStep(state.step);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pageController.hasClients &&
          _pageController.page?.round() != targetPage) {
        _pageController.animateToPage(
          targetPage,
          duration: QCopyMotion.normal,
          curve: QCopyMotion.easeInOut,
        );
      }
    });

    return QCopyStyleScope.macos(
      child: Builder(
        builder: (context) {
          final style = QCopyStyleProfile.of(context);
          return Scaffold(
            backgroundColor: theme.brightness == Brightness.light
                ? QCopyColors.bgWindowLight
                : QCopyColors.bgWindowDark,
            appBar: AppBar(
              title: Text(l10n.pairingGuideTitle),
              automaticallyImplyLeading: false,
              elevation: 0,
            ),
            body: Column(
              children: [
                PairingStepIndicator(currentStep: state.step),
                const Divider(height: 1),
                Expanded(
                  // macOS assistant window: one centred, hairline-stroked card
                  // holding the current step; the measure follows the width so
                  // a phone-sized window simply fills the column.
                  child: Padding(
                    padding: EdgeInsets.all(style.gutter),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: style.contentMaxWidth,
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius:
                                BorderRadius.circular(style.cardRadius),
                            border: Border.all(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: style.cardStrokeAlpha,
                              ),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius:
                                BorderRadius.circular(style.cardRadius),
                            child: PageView(
                              controller: _pageController,
                              // Swipe is disabled — all transitions go through
                              // the notifier.
                              physics: const NeverScrollableScrollPhysics(),
                              children: [
                                const StepDiscovery(),
                                const StepHostInput(),
                                const StepFingerprint(),
                                StepHandshakeResult(
                                  key: ValueKey('handshake-${state.step.name}'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
