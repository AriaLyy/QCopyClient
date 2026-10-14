/// Manual host:port + TOTP pairing fallback (route `/pairing/manual`,
/// UI design §5.2 step-f1).
///
/// Cross-network or camera-unavailable path: the user reads the hub address
/// and the rotating 6-digit dashboard code. The six mono cells auto-advance,
/// support paste, and clear on the 30s window rollover with a SnackBar
/// (UI §5.3). Submitting drives the shared [MobilePairingFlow] — once the
/// flow leaves the scanning step this page pops back to the pairing guide,
/// which renders the fingerprint confirmation.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/manual/discovered_hubs_section.dart';
import 'package:qcopy_app/features/pairing/pairing_providers.dart';
import 'package:qcopy_app/features/pairing/pairing_state.dart';
import 'package:qcopy_app/features/pairing/widgets/pairing_step_indicator.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show DiscoveredServer;

/// The manual pairing fallback page.
class ManualPairingPage extends ConsumerStatefulWidget {
  /// Constructs the page.
  const ManualPairingPage({super.key});

  @override
  ConsumerState<ManualPairingPage> createState() =>
      _ManualPairingPageState();
}

class _ManualPairingPageState extends ConsumerState<ManualPairingPage> {
  static const _kCellCount = 6;

  late final TextEditingController _hostController;
  late final TextEditingController _codeController;
  late final List<TextEditingController> _cellControllers;
  late final List<FocusNode> _cellNodes;
  late final FocusNode _hostNode;

  /// Captured when the countdown starts: dispose() cannot use ref.
  ManualPairingNotifier? _manualNotifier;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController();
    _codeController = TextEditingController();
    _hostNode = FocusNode();
    _cellControllers =
        List.generate(_kCellCount, (_) => TextEditingController());
    _cellNodes = List.generate(_kCellCount, (_) => FocusNode());
    // 30s rolling countdown starts with the form (UI §5.3).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(manualPairingProvider.notifier);
      _manualNotifier = notifier;
      notifier.startCountdown();
    });
  }

  @override
  void dispose() {
    // Countdown only runs while the manual view is alive (UI §5.7).
    _manualNotifier?.stopCountdown();
    _hostController.dispose();
    _codeController.dispose();
    _hostNode.dispose();
    for (final c in _cellControllers) {
      c.dispose();
    }
    for (final n in _cellNodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _onCellChanged(int index, String value) {
    final notifier = ref.read(manualPairingProvider.notifier);
    if (value.isEmpty) {
      notifier.backspace();
      if (index > 0) _cellNodes[index - 1].requestFocus();
    } else {
      notifier.withDigit(value);
      if (index < _kCellCount - 1) _cellNodes[index + 1].requestFocus();
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    ref.read(manualPairingProvider.notifier).pasteTotp(text);
    _cellNodes[_kCellCount - 1].requestFocus();
  }

  /// Pre-fills the address input from a discovered hub (T-33, AC-T33-2).
  ///
  /// Reuses the existing [ManualPairingNotifier.setHostPort] path so the
  /// prefill lands in the shared form state (validation sentinel cleared);
  /// no validation / navigation logic is duplicated here.
  void _selectDiscovered(DiscoveredServer server) {
    // Contract v1.2.1 §6: TXT `port` is the LAN gateway; pairing REST lives on
    // `api_port`. Prefilling the gateway address sends hello to a raw-TCP port.
    final hostPort = '${server.ip}:${server.apiPort ?? server.port}';
    _hostController.text = hostPort;
    ref.read(manualPairingProvider.notifier).setHostPort(hostPort);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final form = ref.watch(manualPairingProvider);

    // Window rollover → SnackBar + consume the one-shot flag (UI §5.3);
    // controller texts mirror the flow state (paste / expiry / typing).
    ref.listen(manualPairingProvider, (previous, next) {
      if (next.justExpired) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.pairingManualExpiredToast)),
          );
        ref.read(manualPairingProvider.notifier).consumeExpiry();
      }
      _syncCells(next.totp);
    });

    // Auto-pop once the shared flow leaves scanning (submit accepted).
    ref.listen(pairingFlowStateProvider, (previous, next) {
      final step = next.valueOrNull?.step;
      if (step != null && step != PairingMobileStep.scanning && mounted) {
        Navigator.of(context).maybePop();
      }
    });

    final danger = theme.brightness == Brightness.dark
        ? QCopyColors.dangerDark
        : QCopyColors.dangerLight;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pairingManualTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(QCopySpacing.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PairingStepIndicator(
                labels: [
                  l10n.pairingStepAddress,
                  l10n.pairingStepCode,
                  l10n.pairingStepHandshake,
                ],
                currentIndex: 1,
              ),
              SizedBox(height: QCopySpacing.space6),
              // T-33: mDNS-discovered hubs at the top; collapses to nothing
              // when the scan finds no hub (manual entry stays the route).
              // The section carries its own bottom spacing so the collapsed
              // layout matches T-32 exactly.
              DiscoveredHubsSection(onSelected: _selectDiscovered),
              Text(l10n.pairingManualHostLabel,
                  style: theme.textTheme.bodySmall),
              SizedBox(height: QCopySpacing.space2),
              Focus(
                focusNode: _hostNode,
                onFocusChange: (hasFocus) {
                  // Focus-loss validation (UI §5.3).
                  if (!hasFocus) {
                    ref.read(manualPairingProvider.notifier).validateHostPort();
                  }
                },
                child: TextField(
                  key: const Key('manualHostField'),
                  controller: _hostController,
                  style: TextStyle(
                    fontFamily: QCopyTypography.monoFontFamily,
                    fontSize: QCopyTypographyCompact.monoMd,
                  ),
                  decoration: InputDecoration(
                    hintText: '192.168.1.10:8443',
                    hintStyle: TextStyle(
                      fontFamily: QCopyTypography.monoFontFamily,
                    ),
                    errorText: null,
                    enabledBorder: form.hostPortError
                        ? OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(QCopyRadius.sm),
                            borderSide: BorderSide(color: danger),
                          )
                        : null,
                    focusedBorder: form.hostPortError
                        ? OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(QCopyRadius.sm),
                            borderSide: BorderSide(color: danger, width: 2),
                          )
                        : null,
                  ),
                  keyboardType: TextInputType.url,
                  onChanged: (value) => ref
                      .read(manualPairingProvider.notifier)
                      .setHostPort(value),
                  onSubmitted: (_) => _hostNode.unfocus(),
                ),
              ),
              if (form.hostPortError)
                Padding(
                  padding: const EdgeInsets.only(top: QCopySpacing.space1),
                  child: Text(
                    l10n.pairingManualHostInvalid,
                    style:
                        theme.textTheme.bodySmall?.copyWith(color: danger),
                  ),
                ),
              SizedBox(height: QCopySpacing.space6),
              // Contract v1.2.1 §3.4.1: hello requires the 8-char pairing_id.
              Text(l10n.pairingGuidePairingCodeLabel,
                  style: theme.textTheme.bodySmall),
              SizedBox(height: QCopySpacing.space2),
              TextField(
                key: const Key('manualPairingCodeField'),
                controller: _codeController,
                style: TextStyle(
                  fontFamily: QCopyTypography.monoFontFamily,
                  fontSize: QCopyTypographyCompact.monoMd,
                ),
                decoration: InputDecoration(
                  hintText: l10n.pairingGuidePairingCodeHint,
                  errorText: null,
                  counterText: '',
                  enabledBorder: form.pairingCodeError
                      ? OutlineInputBorder(
                          borderRadius: BorderRadius.circular(QCopyRadius.sm),
                          borderSide: BorderSide(color: danger),
                        )
                      : null,
                  focusedBorder: form.pairingCodeError
                      ? OutlineInputBorder(
                          borderRadius: BorderRadius.circular(QCopyRadius.sm),
                          borderSide: BorderSide(color: danger, width: 2),
                        )
                      : null,
                ),
                inputFormatters: [
                  // The notifier Crockford-normalizes (uppercase + strips
                  // I/L/O/U), so the field only needs a length/charset guard.
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z]')),
                  LengthLimitingTextInputFormatter(8),
                ],
                onChanged: (value) => ref
                    .read(manualPairingProvider.notifier)
                    .setPairingCode(value),
              ),
              if (form.pairingCodeError)
                Padding(
                  padding: const EdgeInsets.only(top: QCopySpacing.space1),
                  child: Text(
                    l10n.pairingGuidePairingCodeError,
                    style: theme.textTheme.bodySmall?.copyWith(color: danger),
                  ),
                ),
              SizedBox(height: QCopySpacing.space6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.pairingManualTotpLabel,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    // PRD §5: explicit label for the icon-only paste action.
                    child: Semantics(
                      button: true,
                      label: l10n.pairingManualPasteTooltip,
                      child: IconButton(
                        key: const Key('pasteTotp'),
                        tooltip: l10n.pairingManualPasteTooltip,
                        onPressed: _pasteFromClipboard,
                        icon: const Icon(Icons.content_paste),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: QCopySpacing.space2),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < _kCellCount; i++)
                    SizedBox(
                      width: 40,
                      height: 48,
                      child: KeyboardListener(
                        focusNode: _cellNodes[i],
                        onKeyEvent: (event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey ==
                                  LogicalKeyboardKey.arrowLeft &&
                              i > 0) {
                            _cellNodes[i - 1].requestFocus();
                          }
                          if (event is KeyDownEvent &&
                              event.logicalKey ==
                                  LogicalKeyboardKey.arrowRight &&
                              i < _kCellCount - 1) {
                            _cellNodes[i + 1].requestFocus();
                          }
                        },
                        child: TextField(
                          key: Key('totpCell$i'),
                          controller: _cellControllers[i],
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: QCopyTypography.monoFontFamily,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(1),
                          ],
                          decoration: InputDecoration(
                            counterText: '',
                            contentPadding: EdgeInsets.zero,
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(QCopyRadius.sm),
                            ),
                          ),
                          onChanged: (value) => _onCellChanged(i, value),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: QCopySpacing.space3),
              Text(
                l10n.pairingManualCountdown(form.remainingSeconds),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: QCopySpacing.space1),
              LinearProgressIndicator(
                value: form.remainingSeconds / 30,
                minHeight: 4,
                // <5s switches to warning (UI §5.7).
                color: form.remainingSeconds < 5
                    ? (theme.brightness == Brightness.dark
                        ? QCopyColors.warningDark
                        : QCopyColors.warningLight)
                    : (theme.brightness == Brightness.dark
                        ? QCopyColors.brandDark
                        : QCopyColors.brandLight),
              ),
              SizedBox(height: QCopySpacing.space6),
              SizedBox(
                height: 48,
                child: FilledButton(
                  // Enabled only when the address is valid AND all six
                  // digits are present (UI §5.3).
                  onPressed: form.canSubmit
                      ? () async {
                          await ref
                              .read(manualPairingProvider.notifier)
                              .submit();
                        }
                      : null,
                  child: Text(l10n.pairingManualSubmit),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Mirrors the state digits into the cell controllers (paste / expiry /
  /// external mutations) without fighting direct typing.
  void _syncCells(String totp) {
    for (var i = 0; i < _kCellCount; i++) {
      final expected = i < totp.length ? totp[i] : '';
      if (_cellControllers[i].text != expected) {
        _cellControllers[i].text = expected;
      }
    }
  }
}
