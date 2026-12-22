// T-22 (UI §6.1 step-1): hub address + pairing-code input form.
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
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_banner.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Step 1: host:port + pairing code input (AC-T22-1).
class StepHostInput extends ConsumerStatefulWidget {
  /// Creates the host input step.
  const StepHostInput({super.key});

  @override
  ConsumerState<StepHostInput> createState() => _StepHostInputState();
}

class _StepHostInputState extends ConsumerState<StepHostInput> {
  static const int _kTotpCells = 6;

  final _hostController = TextEditingController();
  final _idController = TextEditingController();
  late final List<TextEditingController> _totpControllers = List.generate(
      _kTotpCells, (_) => TextEditingController());
  final _hostFocus = FocusNode();
  final _idFocus = FocusNode();
  late final List<FocusNode> _totpNodes =
      List.generate(_kTotpCells, (_) => FocusNode());

  @override
  void initState() {
    super.initState();
    _hostFocus.addListener(_validateHostOnBlur);
    // A focused cell selects its digit, so typing overwrites in place
    // (no maxLength — the full pasted/typed run reaches onChanged instead).
    for (var i = 0; i < _kTotpCells; i++) {
      _totpNodes[i].addListener(() {
        if (_totpNodes[i].hasFocus) _selectAll(i);
      });
    }
  }

  @override
  void dispose() {
    _hostController.dispose();
    _idController.dispose();
    for (final c in _totpControllers) {
      c.dispose();
    }
    _hostFocus.dispose();
    _idFocus.dispose();
    for (final n in _totpNodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _validateHostOnBlur() {
    if (!_hostFocus.hasFocus) {
      ref.read(pairingGuideNotifierProvider.notifier).validateHostPort();
    }
  }

  Future<void> _pastePairingCode() async {
    final text = await _clipboardText();
    if (text == null) return;
    _idController.text = text;
    ref.read(pairingGuideNotifierProvider.notifier).setPairingCode(text);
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

  // -- TOTP digit cells --

  String _joinedTotp() =>
      [for (final c in _totpControllers) c.text].join();

  /// State stays the source of truth (a hub prefill or a failed run resets
  /// the form); only redistribute when the joined cells differ, so typing
  /// never fights the caret.
  void _syncTotpCells(String totp) {
    if (totp == _joinedTotp()) return;
    for (var i = 0; i < _kTotpCells; i++) {
      _totpControllers[i].text = i < totp.length ? totp[i] : '';
    }
  }

  void _selectAll(int index) {
    final text = _totpControllers[index].text;
    _totpControllers[index].selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
  }

  void _pushTotp() {
    ref.read(pairingGuideNotifierProvider.notifier).setTotp(_joinedTotp());
  }

  /// Key-level handling for the cases [TextField.onChanged] cannot see:
  /// backspace on an empty cell (delete the previous digit and walk back) and
  /// arrow-key navigation between cells.
  KeyEventResult _onCellKeyEvent(int index, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace &&
        _totpControllers[index].text.isEmpty &&
        index > 0) {
      _totpControllers[index - 1].clear();
      _totpNodes[index - 1].requestFocus();
      _pushTotp();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft && index > 0) {
      _totpNodes[index - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight &&
        index < _kTotpCells - 1 &&
        _totpControllers[index].text.isNotEmpty) {
      _totpNodes[index + 1].requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onTotpCellChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 1) {
      // Paste (or a multi-digit suggestion) — spread from the edited cell.
      var at = index;
      for (final ch in digits.split('')) {
        if (at >= _kTotpCells) break;
        _totpControllers[at++].text = ch;
      }
      _totpNodes[(at - 1).clamp(0, _kTotpCells - 1)].requestFocus();
    } else if (digits.isEmpty) {
      // Cut (Ctrl+X) — backspace on an empty cell is handled at key level.
      _totpControllers[index].clear();
    } else {
      _totpControllers[index].text = digits;
      if (index < _kTotpCells - 1) _totpNodes[index + 1].requestFocus();
    }
    _pushTotp();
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
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider);
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    // State is the source of truth: a hub picked on step 0 pre-fills the
    // address, and this page may be built before or after that happens. Only
    // assign when the strings differ, so typing never resets the caret.
    if (state.hostPort != _hostController.text) {
      _hostController.text = state.hostPort;
    }
    if (state.pairingCode != _idController.text) {
      _idController.text = state.pairingCode;
    }
    _syncTotpCells(state.totp);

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
                onSubmitted: (_) => notifier.startPairing(),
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
                l10n.pairingGuidePairingCodeLabel,
                hint: l10n.pairingGuidePairingIdHelper,
              ),
              TextField(
                controller: _idController,
                focusNode: _idFocus,
                onChanged: notifier.setPairingCode,
                onSubmitted: (_) => notifier.startPairing(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(
                  fontFamily: QCopyTypography.monoFontFamily,
                ),
                decoration: InputDecoration(
                  hintText: l10n.pairingGuidePairingCodeHint,
                  errorText: state.pairingCodeError != null
                      ? l10n.pairingGuidePairingCodeError
                      : null,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.content_paste, size: 18),
                    tooltip: l10n.pairingGuidePaste,
                    onPressed: _pastePairingCode,
                  ),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: QCopyCompactDimens.touchTargetMin,
                    minHeight: QCopyCompactDimens.touchTargetMin,
                  ),
                ),
              ),
              const SizedBox(height: QCopySpacing.space4),
              GuideFieldLabel(
                l10n.pairingGuideTotpFieldLabel,
                hint: l10n.pairingGuideTotpFieldHint,
              ),
              Semantics(
                label: l10n.pairingGuideTotpFieldHint,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _kTotpCells; i++) ...[
                      if (i > 0) const SizedBox(width: QCopySpacing.space2),
                      _totpCell(context, i, hasError: state.totpError != null),
                    ],
                  ],
                ),
              ),
              if (state.totpError != null) ...[
                const SizedBox(height: QCopySpacing.space2),
                Text(
                  l10n.pairingGuideTotpFieldError,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: theme.colorScheme.error),
                ),
              ],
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
            action: IconButton(
              icon: const Icon(Icons.refresh, size: 18),
              tooltip: l10n.pairingGuideNext,
              onPressed: state.isConnecting ? null : notifier.startPairing,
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

  /// One digit box: fixed 48×56 hit area (touch-target rule), centred mono
  /// figure, auto-advance on input, backspace walks back, multi-digit paste
  /// spreads from the edited cell.
  Widget _totpCell(BuildContext context, int index, {required bool hasError}) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(QCopyRadius.sm);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );
    final errorColor = theme.colorScheme.error;

    return SizedBox(
      width: 48,
      height: 56,
      child: Focus(
        onKeyEvent: (node, event) => _onCellKeyEvent(index, event),
        child: TextField(
          controller: _totpControllers[index],
          focusNode: _totpNodes[index],
          onChanged: (value) => _onTotpCellChanged(index, value),
          onSubmitted: (_) =>
              ref.read(pairingGuideNotifierProvider.notifier).startPairing(),
          onTap: () => _selectAll(index),
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofillHints:
              index == 0 ? const [AutofillHints.oneTimeCode] : null,
          style: const TextStyle(
            fontFamily: QCopyTypography.monoFontFamily,
            fontSize: QCopyGuideDimens.codeDigitSize,
          ),
          decoration: InputDecoration(
            contentPadding: EdgeInsets.zero,
            enabledBorder: border(
              hasError ? errorColor : theme.colorScheme.outlineVariant,
              1,
            ),
            focusedBorder: border(
              hasError ? errorColor : theme.colorScheme.primary,
              2,
            ),
          ),
        ),
      ),
    );
  }

  String _shorten(String reason) {
    final flat = reason.replaceAll('\n', ' ').trim();
    return flat.length <= 90 ? flat : '${flat.substring(0, 90)}…';
  }
}
