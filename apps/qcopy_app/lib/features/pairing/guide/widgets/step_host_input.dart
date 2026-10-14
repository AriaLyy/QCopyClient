// T-22 (UI §6.1 step-1): host:port + pairing-code + TOTP input form.
//
// Validates host:port on focus loss (reusing the settings validator), shows
// the one-time pairing code and 6-digit TOTP (contract v1.2.1 §3.4.1), and
// calls startPairing on submit.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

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
  final _totpController = TextEditingController();
  final _hostFocus = FocusNode();
  bool _hostInit = false;

  @override
  void dispose() {
    _hostController.dispose();
    _idController.dispose();
    _totpController.dispose();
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
    final state = ref.watch(pairingGuideNotifierProvider);

    // Sync controller with state once (on first build or when step changes).
    if (!_hostInit) {
      _hostController.text = state.hostPort;
      _idController.text = state.pairingCode;
      _totpController.text = state.totp;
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
            onChanged:
                ref.read(pairingGuideNotifierProvider.notifier).setPairingCode,
            style: TextStyle(fontFamily: QCopyTypography.monoFontFamily),
            decoration: InputDecoration(
              labelText: l10n.pairingGuidePairingCodeLabel,
              hintText: l10n.pairingGuidePairingCodeHint,
              errorText: state.pairingCodeError != null
                  ? l10n.pairingGuidePairingCodeError
                  : null,
            ),
          ),
          const SizedBox(height: QCopySpacing.space3),
          TextField(
            controller: _totpController,
            onChanged: ref.read(pairingGuideNotifierProvider.notifier).setTotp,
            keyboardType: TextInputType.number,
            maxLength: 6,
            style: TextStyle(fontFamily: QCopyTypography.monoFontFamily),
            decoration: InputDecoration(
              labelText: l10n.pairingGuideTotpLabel,
              hintText: l10n.pairingGuideTotpHint,
              errorText: state.totpError != null
                  ? l10n.pairingGuideTotpError
                  : null,
              counterText: '',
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
                onPressed: state.isConnecting
                    ? null
                    : () => ref
                        .read(pairingGuideNotifierProvider.notifier)
                        .startPairing(),
                child: state.isConnecting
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
