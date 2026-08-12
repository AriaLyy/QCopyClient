// T-22 (UI §6): Pairing guide page — 5-step PageView state machine.
//
// Assembles the discovery, host input, fingerprint, TOTP, and handshake/result
// steps into a single window. A top [PairingStepIndicator] tracks progress.
// The PageView is controlled programmatically (swipe disabled) to enforce the
// state-machine transitions defined in [PairingGuideNotifier].
//
// The page is designed to open in a standalone desktop window (AC-T22-6).
// Success calls onDone; failure routes to the error step within the same view.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_providers.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_state.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/widgets/step_discovery.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/widgets/step_fingerprint.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/widgets/step_handshake.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/widgets/step_host_input.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/widgets/step_indicator.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/widgets/step_totp_input.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// The pairing guide page (T-22).
///
/// Displays a 5-step wizard guiding the user from mDNS discovery through
/// SPAKE2 handshake. State transitions are driven by [PairingGuideNotifier];
/// the PageView controller is synced to [PairingGuideState.step] on each build.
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
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// Maps a pairing step to its PageView index (0–4).
  int _pageForStep(PairingStep step) {
    switch (step) {
      case PairingStep.discovery:
        return 0;
      case PairingStep.hostInput:
        return 1;
      case PairingStep.fingerprint:
        return 2;
      case PairingStep.totp:
        return 3;
      case PairingStep.handshake:
      case PairingStep.success:
      case PairingStep.failure:
        return 4;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final asyncState = ref.watch(pairingGuideNotifierProvider);
    final state = asyncState.valueOrNull ?? const PairingGuideState();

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

    return Scaffold(
      backgroundColor:
          theme.brightness == Brightness.light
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
            child: PageView(
              controller: _pageController,
              // Swipe is disabled — all transitions go through the notifier.
              physics: const NeverScrollableScrollPhysics(),
              children: [
                const StepDiscovery(),
                const StepHostInput(),
                const StepFingerprint(),
                const StepTotpInput(),
                StepHandshakeResult(
                  key: ValueKey('handshake-${state.step.name}'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
