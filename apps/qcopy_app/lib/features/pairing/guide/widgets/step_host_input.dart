// T-22 (UI §6.1 step-1): hub address + pairing ID input form.
//
// Two labelled fields with persistent helper text, blur validation on the
// address, and a paste affordance on both. Errors stay next to the field they
// belong to; the connection failure surfaces as a banner with a retry action
// instead of a raw exception line. CTAs live in the window action bar, and
// Enter submits the form.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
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
  final _idFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _hostFocus.addListener(_validateHostOnBlur);
  }

  @override
  void dispose() {
    _hostController.dispose();
    _idController.dispose();
    _hostFocus.dispose();
    _idFocus.dispose();
    super.dispose();
  }

  void _validateHostOnBlur() {
    if (!_hostFocus.hasFocus) {
      ref.read(pairingGuideNotifierProvider.notifier).validateHostPort();
    }
  }

  Future<void> _pastePairingId() async {
    final text = await _clipboardText();
    if (text == null) return;
    _idController.text = text;
    ref.read(pairingGuideNotifierProvider.notifier).setPairingId(text);
  }

  Future<void> _pasteHost() async {
    final text = await _clipboardText();
    if (text == null) return;
    final value = _extractAddress(text);
    _hostController.text = value;
    ref.read(pairingGuideNotifierProvider.notifier).setHostPort(value);
  }

  Future<String?> _clipboardText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  /// Accepts a pasted URL like `https://192.168.1.10:8443/` as well as a bare
  /// `host:port`, so a copy from the browser address bar still works.
  String _extractAddress(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.hasAuthority && uri.host.isNotEmpty) {
      final port = uri.hasPort ? ':${uri.port}' : '';
      return '${uri.host}$port';
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(pairingGuideNotifierProvider).valueOrNull ??
        const PairingGuideState();
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    // State is the source of truth: a hub picked on step 0 pre-fills the
    // address, and this page may be built before or after that happens. Only
    // assign when the strings differ, so typing never resets the caret.
    if (state.hostPort != _hostController.text) {
      _hostController.text = state.hostPort;
    }
    if (state.pairingId != _idController.text) {
      _idController.text = state.pairingId;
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
                onChanged: notifier.setHostPort,
                onSubmitted: (_) => notifier.proceedToHello(),
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.url],
                keyboardType: TextInputType.url,
                style: const TextStyle(
                  fontFamily: QCopyTypography.monoFontFamily,
                ),
                decoration: InputDecoration(
                  hintText: l10n.pairingGuideHostHint,
                  errorText: state.hostPortError != null
                      ? l10n.pairingGuideHostError
                      : null,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.content_paste, size: 18),
                    tooltip: l10n.pairingGuidePaste,
                    onPressed: _pasteHost,
                  ),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: QCopyCompactDimens.touchTargetMin,
                    minHeight: QCopyCompactDimens.touchTargetMin,
                  ),
                ),
              ),
              const SizedBox(height: QCopySpacing.space4),
              GuideFieldLabel(
                l10n.pairingGuidePairingIdLabel,
                hint: l10n.pairingGuidePairingIdHelper,
              ),
              TextField(
                controller: _idController,
                focusNode: _idFocus,
                onChanged: notifier.setPairingId,
                onSubmitted: (_) => notifier.proceedToHello(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(
                  fontFamily: QCopyTypography.monoFontFamily,
                ),
                decoration: InputDecoration(
                  hintText: l10n.pairingGuidePairingIdHint,
                  errorText: state.pairingIdError != null
                      ? l10n.pairingGuidePairingIdError
                      : null,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.content_paste, size: 18),
                    tooltip: l10n.pairingGuidePaste,
                    onPressed: _pastePairingId,
                  ),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: QCopyCompactDimens.touchTargetMin,
                    minHeight: QCopyCompactDimens.touchTargetMin,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: QCopySpacing.space4),
        if (state.helloError != null) ...[
          QCopyBanner(
            tone: QCopyTone.danger,
            icon: Icons.cloud_off,
            message: l10n.pairingGuideHelloError(_shorten(state.helloError!)),
            detail: l10n.pairingGuideFailNetwork,
            action: IconButton(
              icon: const Icon(Icons.refresh, size: QCopyIconSize.md),
              tooltip: l10n.pairingGuideNext,
              onPressed: state.isFetchingHello ? null : notifier.proceedToHello,
            ),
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
