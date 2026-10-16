// T-22 (UI §6.1 step-3): 6-cell TOTP input + 30s countdown.
//
// Digits are chunked 3+3 so the code is easy to transcribe from the dashboard,
// every cell shows its own focus/filled state, and Backspace now really clears
// a digit (state-backed, so the post-frame sync cannot restore it). The
// countdown pairs its warning colour with a timer icon and text, uses tabular
// figures, and Enter in the last cell starts the handshake. The start-pairing
// CTA lives in the window action bar.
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

/// Step 3: TOTP 6-digit input with countdown (AC-T22-3).
class StepTotpInput extends ConsumerStatefulWidget {
  /// Creates the TOTP input step.
  const StepTotpInput({super.key});

  @override
  ConsumerState<StepTotpInput> createState() => _StepTotpInputState();
}

class _StepTotpInputState extends ConsumerState<StepTotpInput> {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;

  /// Digits present as of the last build, so the rotation listener can tell
  /// "window expired" from "the user never started typing".
  bool _hadDigits = false;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(6, (_) => TextEditingController());
    _focusNodes = List.generate(6, (_) => FocusNode());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _onChanged(int index, String value) {
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    // Bulk paste into a cell.
    if (value.length > 1) {
      notifier.pasteTotp(value);
      _syncControllers();
      final filled =
          ref.read(pairingGuideNotifierProvider).valueOrNull?.totp.length ?? 0;
      if (filled < 6) {
        _focusNodes[filled].requestFocus();
      } else {
        _focusNodes[5].unfocus();
      }
      return;
    }

    // Backspace: clear this digit in state, then step one cell back.
    if (value.isEmpty) {
      notifier.clearTotpDigit(index);
      if (index > 0) _focusNodes[index - 1].requestFocus();
      return;
    }

    notifier.setTotpDigit(index, value);

    if (index < 5) {
      _focusNodes[index + 1].requestFocus();
    } else {
      _focusNodes[index].unfocus();
    }
  }

  void _syncControllers() {
    if (!mounted) return;
    final totp = ref.read(pairingGuideNotifierProvider).valueOrNull?.totp ?? '';
    for (var i = 0; i < 6; i++) {
      final char = i < totp.length ? totp[i] : '';
      if (_controllers[i].text != char) {
        _controllers[i].text = char;
      }
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    ref.read(pairingGuideNotifierProvider.notifier).pasteTotp(text);
    _syncControllers();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final state = ref.watch(pairingGuideNotifierProvider).valueOrNull ??
        const PairingGuideState();
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    // The rotation timer clears the code from state; mirror it into the cells.
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncControllers());
    _hadDigits = state.totp.isNotEmpty;

    // Say so when a rotation wipes typed digits — otherwise the cells appear to
    // clear themselves for no reason (BR-P02).
    ref.listen(
      pairingGuideNotifierProvider
          .select((s) => s.valueOrNull?.totpRemainingSeconds ?? 0),
      (previous, next) {
        final rotated = (previous ?? 0) <= 1 && next == kTotpStepSeconds;
        if (!rotated || !_hadDigits || !mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l10n.pairingGuideTotpRefreshed),
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
            ),
          );
      },
    );

    final remaining = state.totpRemainingSeconds;
    final progress = (remaining / kTotpStepSeconds).clamp(0.0, 1.0);
    final isExpiringSoon = remaining <= 5;
    final accent = isExpiringSoon
        ? (isLight ? QCopyColors.warningLight : QCopyColors.warningDark)
        : theme.colorScheme.primary;

    return GuideStepBody(
      title: l10n.pairingGuideEnterTotp,
      lead: l10n.pairingGuideLeadCode,
      trailing: TextButton.icon(
        onPressed: _paste,
        icon: const Icon(Icons.content_paste, size: QCopyIconSize.sm),
        label: Text(l10n.pairingGuidePaste),
      ),
      children: [
        GuidePanel(
          tone: QCopyTone.brand,
          leading: Icon(Icons.pin,
              size: QCopyIconSize.md, color: theme.colorScheme.primary),
          title: l10n.pairingGuideStepCode,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Six fixed cells plus the 3+3 gap do not fit a narrow window,
              // so the cell width follows the space available.
              LayoutBuilder(
                builder: (context, constraints) {
                  final gaps = QCopySpacing.space2 * 4 + QCopySpacing.space4;
                  final cellWidth = ((constraints.maxWidth - gaps) / 6).clamp(
                    28.0,
                    QCopyGuideDimens.totpCellWidth,
                  );
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 6; i++) ...[
                        if (i == 3)
                          const SizedBox(width: QCopySpacing.space4)
                        else if (i > 0)
                          const SizedBox(width: QCopySpacing.space2),
                        _TotpCell(
                          index: i,
                          width: cellWidth,
                          controller: _controllers[i],
                          focusNode: _focusNodes[i],
                          filled: i < state.totp.length,
                          label: '${i + 1}',
                          onSubmit: state.isTotpComplete
                              ? notifier.startHandshake
                              : null,
                          onChanged: _onChanged,
                        ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: QCopySpacing.space4),
              Row(
                children: [
                  Icon(
                    isExpiringSoon ? Icons.timer_outlined : Icons.schedule,
                    size: QCopyIconSize.sm,
                    color: accent,
                  ),
                  const SizedBox(width: QCopySpacing.space2),
                  Expanded(
                    child: Text(
                      isExpiringSoon
                          ? l10n.pairingGuideTotpExpiringSoon
                          : l10n.pairingGuideTotpRefreshIn(remaining),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: QCopySpacing.space2),
              SizedBox(
                height: 4,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: isLight
                              ? QCopyColors.borderSubtleLight
                              : QCopyColors.borderSubtleDark,
                          borderRadius: BorderRadius.circular(QCopyRadius.pill),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: QCopyMotion.fast,
                        curve: QCopyMotion.easeOut,
                        widthFactor: progress,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius:
                                BorderRadius.circular(QCopyRadius.pill),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: QCopySpacing.space4),
        QCopyBanner(
          tone: QCopyTone.info,
          icon: Icons.autorenew,
          message: l10n.pairingGuideTotpWhy,
        ),
      ],
    );
  }
}

/// One digit cell with a visible focus ring and filled state.
class _TotpCell extends StatelessWidget {
  const _TotpCell({
    required this.index,
    required this.width,
    required this.controller,
    required this.focusNode,
    required this.filled,
    required this.label,
    required this.onSubmit,
    required this.onChanged,
  });

  final int index;
  final double width;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool filled;
  final String label;
  final VoidCallback? onSubmit;
  final void Function(int index, String value) onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;

    return SizedBox(
      width: width,
      height: QCopyGuideDimens.totpCellHeight,
      child: Semantics(
        textField: true,
        label: label,
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 1,
          textInputAction:
              index == 5 ? TextInputAction.done : TextInputAction.next,
          autofillHints: const [AutofillHints.oneTimeCode],
          style: theme.textTheme.titleLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (v) => onChanged(index, v),
          onSubmitted: (_) => onSubmit?.call(),
          decoration: InputDecoration(
            counterText: '',
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              vertical: QCopySpacing.space3,
            ),
            filled: true,
            fillColor: filled
                ? (isLight
                    ? QCopyColors.brandContainerLight
                    : QCopyColors.brandContainerDark)
                : (isLight
                    ? QCopyColors.bgWindowLight
                    : QCopyColors.bgWindowDark),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(QCopyRadius.md),
              borderSide: BorderSide(
                color: isLight
                    ? QCopyColors.borderStrongLight
                    : QCopyColors.borderStrongDark,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(QCopyRadius.md),
              borderSide:
                  BorderSide(color: theme.colorScheme.primary, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}
