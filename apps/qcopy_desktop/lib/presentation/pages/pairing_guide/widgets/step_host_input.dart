// T-22 (UI §6.1 step-1): host:port + pairing ID input form.
//
// Validates host:port on focus loss (reusing the settings validator), shows
// the pairing ID field, and calls proceedToHello on submit.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_providers.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_state.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// Step 1: host:port + pairing ID input (AC-T22-1).
class StepHostInput extends ConsumerStatefulWidget {
  /// Creates the host input step.
  const StepHostInput({super.key});

  @override
  ConsumerState<StepHostInput> createState() => _StepHostInputState();
}

class _StepHostInputState extends ConsumerState<StepHostInput> {
  final _hostController = TextEditingController();
  final _idController = TextEditingController();
  final _hostFocus = FocusNode();
  bool _hostInit = false;

  @override
  void dispose() {
    _hostController.dispose();
    _idController.dispose();
    _hostFocus.dispose();
    super.dispose();
  }

  void _onHostFocusChange() {
    if (!_hostFocus.hasFocus) {
      ref.read(pairingGuideNotifierProvider.notifier).validateHostPort();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider).valueOrNull ??
        const PairingGuideState();

    // Sync controller with state once (on first build or when step changes).
    if (!_hostInit) {
      _hostController.text = state.hostPort;
      _idController.text = state.pairingId;
      _hostInit = true;
      _hostFocus.addListener(_onHostFocusChange);
    }

    return Padding(
      padding: const EdgeInsets.all(QCopySpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.pairingGuideEnterAddress,
              style: theme.textTheme.titleMedium),
          const SizedBox(height: QCopySpacing.space4),
          TextField(
            controller: _hostController,
            focusNode: _hostFocus,
            onChanged: ref.read(pairingGuideNotifierProvider.notifier).setHostPort,
            style: TextStyle(fontFamily: QCopyTypography.monoFontFamily),
            decoration: InputDecoration(
              hintText: l10n.pairingGuideHostHint,
              errorText: state.hostPortError != null
                  ? l10n.pairingGuideHostError
                  : null,
            ),
          ),
          const SizedBox(height: QCopySpacing.space3),
          TextField(
            controller: _idController,
            onChanged: ref.read(pairingGuideNotifierProvider.notifier).setPairingId,
            decoration: InputDecoration(
              labelText: l10n.pairingGuidePairingIdLabel,
              hintText: l10n.pairingGuidePairingIdHint,
              errorText: state.pairingIdError != null
                  ? l10n.pairingGuidePairingIdError
                  : null,
            ),
          ),
          const SizedBox(height: QCopySpacing.space3),
          Text(
            l10n.pairingGuideEnsureInvite,
            style: theme.textTheme.labelSmall,
          ),
          const Spacer(),
          if (state.helloError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: QCopySpacing.space2),
              child: Text(
                l10n.pairingGuideHelloError(state.helloError!),
                style: TextStyle(
                  color: theme.brightness == Brightness.light
                      ? QCopyColors.dangerLight
                      : QCopyColors.dangerDark,
                  fontSize: QCopyTypography.bodySm,
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => ref
                    .read(pairingGuideNotifierProvider.notifier)
                    .retryFromDiscovery(),
                child: Text(l10n.pairingGuideBack),
              ),
              FilledButton(
                onPressed: state.isFetchingHello
                    ? null
                    : () => ref
                        .read(pairingGuideNotifierProvider.notifier)
                        .proceedToHello(),
                child: state.isFetchingHello
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.pairingGuideNext),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
