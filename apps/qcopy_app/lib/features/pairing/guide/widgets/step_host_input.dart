// T-22 (UI §6.1 step-1): host:port + pairing-code input form.
//
// Validates host:port on focus loss (reusing the settings validator), shows
// the one-time pairing code (contract v1.2 §5), and the action bar calls
// startPairing on submit. Errors stay next to the field they belong to; the
// connection failure surfaces as a banner instead of a raw exception line.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_banner.dart';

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
    final state = ref.watch(pairingGuideNotifierProvider);

    // Sync controller with state once (on first build or when step changes).
    if (!_hostInit) {
      _hostController.text = state.hostPort;
      _idController.text = state.pairingCode;
      _hostInit = true;
      _hostFocus.addListener(_onHostFocusChange);
    }

    return GuideStepBody(
      title: l10n.pairingGuideEnterAddress,
      lead: l10n.pairingGuideLeadAddress,
      children: [
        GuidePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GuideFieldLabel(
                l10n.pairingGuideHubAddressLabel,
                hint: l10n.pairingGuideHubAddressHelper,
              ),
              TextField(
                controller: _hostController,
                focusNode: _hostFocus,
                onChanged:
                    ref.read(pairingGuideNotifierProvider.notifier).setHostPort,
                style: TextStyle(fontFamily: QCopyTypography.monoFontFamily),
                decoration: InputDecoration(
                  hintText: l10n.pairingGuideHostHint,
                  errorText: state.hostPortError != null
                      ? l10n.pairingGuideHostError
                      : null,
                ),
              ),
              const SizedBox(height: QCopySpacing.space4),
              TextField(
                controller: _idController,
                onChanged: ref
                    .read(pairingGuideNotifierProvider.notifier)
                    .setPairingCode,
                style: TextStyle(fontFamily: QCopyTypography.monoFontFamily),
                decoration: InputDecoration(
                  labelText: l10n.pairingGuidePairingCodeLabel,
                  hintText: l10n.pairingGuidePairingCodeHint,
                  errorText: state.pairingCodeError != null
                      ? l10n.pairingGuidePairingCodeError
                      : null,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: QCopySpacing.space4),
        if (state.connectError != null) ...[
          QCopyBanner(
            tone: QCopyTone.danger,
            icon: Icons.cloud_off,
            message: l10n.pairingGuideHelloError(_shorten(state.connectError!)),
            detail: l10n.pairingGuideFailNetwork,
          ),
          const SizedBox(height: QCopySpacing.space4),
        ],
        QCopyBanner(
          tone: QCopyTone.info,
          icon: Icons.info_outline,
          message: l10n.pairingGuideEnsureInvite,
          detail: l10n.pairingGuideInviteDetail,
        ),
      ],
    );
  }

  String _shorten(String reason) {
    final flat = reason.replaceAll('\n', ' ').trim();
    return flat.length <= 90 ? flat : '${flat.substring(0, 90)}…';
  }
}
