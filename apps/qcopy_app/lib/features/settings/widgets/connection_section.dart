// The merged 连接 section (T-3, settings redesign 2026-12).
//
// One SettingsSection carrying: the tri-tone status band (dot + status word +
// mono address + probe feedback pill + the manual-retry action), the ONE hub
// address input on the whole page (the example-address ghost subtitle is gone
// — PRD AS-3: the input hint now describes the behaviour), the device-id row,
// the queued-count row and the trust rows with both pairing policies.
//
// Semantics preserved from the retired widgets (connection_status_card /
// hub_section / fingerprint_section): live validation + blur commit, the
// 500ms probe throttle, the progressive degradation when the session seams
// are not wired yet, and the page-owned pairing policies ([onRepair] danger
// dialog vs [onStartPairing] direct entry, 2026-11-28).
//
// Tone contract: the wash carries the state, text stays onSurface (4.5:1 on
// every tone background — style guide §5).

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/settings_state.dart';
import 'package:qcopy_app/features/settings/widgets/settings_section.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// How long the test-connection action stays locked after firing
/// (flutter-dev 规范: 按钮防抖; leading-edge throttle — carried over from
/// the retired hub section).
@visibleForTesting
const Duration kTestConnectionThrottle = Duration(milliseconds: 500);

/// The merged connection section.
class ConnectionSection extends ConsumerStatefulWidget {
  /// Constructs the section.
  const ConnectionSection({
    super.key,
    required this.onRepair,
    required this.onStartPairing,
  });

  /// Invoked from the PAIRED re-pair row: the page owns the danger
  /// clear-trust dialog + /pairing navigation (AC-T36-2).
  final VoidCallback onRepair;

  /// Invoked from the UNPAIRED start-pairing row: a DIRECT entry into the
  /// pairing flow — nothing to clear, so no danger dialog gates it
  /// (2026-11-28).
  final VoidCallback onStartPairing;

  @override
  ConsumerState<ConnectionSection> createState() => _ConnectionSectionState();
}

class _ConnectionSectionState extends ConsumerState<ConnectionSection> {
  final TextEditingController _hostController = TextEditingController();
  final FocusNode _hostFocus = FocusNode();
  bool _hostInitialized = false;
  bool _actionAllowed = true;
  Timer? _throttleTimer;

  @override
  void initState() {
    super.initState();
    _hostFocus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _throttleTimer?.cancel();
    _hostFocus.removeListener(_onFocusChange);
    _hostController.dispose();
    _hostFocus.dispose();
    super.dispose();
  }

  /// Focus-loss re-validation + immediate persistence (AC-T36-1): a valid,
  /// changed address is committed to the hub gateway record — no save
  /// button, the page is immediate-effect by design.
  void _onFocusChange() {
    if (!_hostFocus.hasFocus) {
      final notifier = ref.read(settingsNotifierProvider.notifier);
      notifier.updateHostPort(_hostController.text);
      unawaited(notifier.commitHostPort());
    }
  }

  void _runThrottled(VoidCallback action) {
    if (!_actionAllowed) return;
    _actionAllowed = false;
    _throttleTimer?.cancel();
    _throttleTimer = Timer(kTestConnectionThrottle, () {
      _actionAllowed = true;
      if (mounted) setState(() {});
    });
    action();
    if (mounted) setState(() {});
  }

  Future<void> _onTestConnection() async {
    await ref.read(settingsNotifierProvider.notifier).testConnection();
    if (mounted) setState(() {});
  }

  Future<void> _copy(String raw) async {
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content:
              Text(AppLocalizations.of(context)!.settingsFingerprintCopied),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _runCopyThrottled(String raw) {
    if (!_actionAllowed) return;
    _actionAllowed = false;
    _throttleTimer?.cancel();
    _throttleTimer = Timer(kTestConnectionThrottle, () {
      _actionAllowed = true;
      if (mounted) setState(() {});
    });
    _copy(raw);
  }

  /// Probe feedback pill text — the retired SnackBar now lives beside the
  /// band as a persistent recap (UI doc §7 成功/错误就近展示).
  String? _probePill(SettingsState? state, AppLocalizations l10n) {
    final result = state?.testResult;
    if (result is ConnectionTestSuccess) {
      return l10n.settingsTestSuccess(result.latencyMs);
    }
    if (result is ConnectionTestFailure) {
      return localizeTestFailReason(l10n, result.reason);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(settingsNotifierProvider).valueOrNull;
    final testing = state?.isTestingConnection ?? false;

    // Progressive degradation (US-T11): before the session seams are wired
    // the status provider degrades by convention — render offline, don't
    // throw. connectionDetailProvider can throw when the local store is not
    // loaded yet; catch and degrade exactly like the retired status card.
    ConnectionStatus? status;
    ConnectionDetail detail;
    var unavailable = false;
    try {
      status = ref.watch(liveConnectionStatusProvider).valueOrNull;
      detail = ref.watch(connectionDetailProvider);
    } catch (_) {
      unavailable = true;
      detail = const ConnectionDetail();
    }

    final tone = _toneFor(status, unavailable);
    final accent = qcopyToneColor(tone, theme.brightness);

    // Manual retry (2026-12): offered whenever dialing can still help —
    // offline (loop parked) and reconnecting (cut the backoff wait short).
    // needsPairing must re-pair instead, and there is nothing to dial
    // before a hub address exists.
    final canRetry = !unavailable &&
        status != null &&
        detail.hubAddress != null &&
        (status.state == ConnectionState.offline ||
            status.state == ConnectionState.reconnecting);

    // Probe blocked while in flight / throttled / draft invalid.
    final probeBlocked = testing ||
        !_actionAllowed ||
        (state?.hasHostPortError ?? false) ||
        (state?.hostPort.trim().isEmpty ?? true);

    if (state != null && !_hostInitialized) {
      _hostController.text = state.hostPort;
      _hostInitialized = true;
    }

    final probePill = _probePill(state, l10n);

    return SettingsSection(
      icon: Icons.sync_outlined,
      title: l10n.settingsSectionConnection,
      subtitle: l10n.settingsConnectionSubtitle,
      children: [
        _StatusBand(
          tone: tone,
          accent: accent,
          statusWord: _statusWord(status, unavailable, l10n),
          address: detail.hubAddress,
          testing: testing,
          probeBlocked: probeBlocked,
          probePill: probePill,
          canRetry: canRetry,
          onRetry: ref.watch(connectionRetryProvider),
          onProbe: () => _runThrottled(_onTestConnection),
        ),
        SettingsTile(
          key: const ValueKey('connection-device-row'),
          title: l10n.settingsDeviceIdLabel,
          icon: Icons.badge_outlined,
          iconTone: QCopyTone.brand,
          // The value chip carries an Expanded inside — it must sit in the
          // tile's full-width child slot, never inside a trailing Row
          // (unbounded flex crash).
          trailing: detail.deviceId == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.copy, size: QCopyIconSize.md),
                  tooltip: l10n.settingsCopyFingerprint,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _runCopyThrottled(detail.deviceId!),
                ),
          child: detail.deviceId == null
              ? null
              : SettingsValueChip(value: detail.deviceId!),
        ),
        if ((detail.queuedCount ?? 0) > 0)
          SettingsTile(
            title: l10n.settingsQueuedLabel,
            icon: Icons.schedule_outlined,
            iconTone: QCopyTone.brand,
            trailing: SettingsValueChip(value: '${detail.queuedCount}'),
          ),
        SettingsTile(
          key: const ValueKey('connection-address-row'),
          title: l10n.settingsHostLabel,
          icon: Icons.link,
          iconTone: QCopyTone.brand,
          // PRD AS-3: the example-address ghost subtitle is gone — the only
          // hint left is the input's own purpose text.
          child: TextField(
            controller: _hostController,
            focusNode: _hostFocus,
            onChanged: (v) =>
                ref.read(settingsNotifierProvider.notifier).updateHostPort(v),
            textInputAction: TextInputAction.done,
            keyboardType: TextInputType.url,
            style: const TextStyle(
              fontFamily: QCopyTypography.monoFontFamily,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: l10n.settingsHostHint,
              errorText: (state?.hasHostPortError ?? false)
                  ? l10n.settingsHostError
                  : null,
              prefixIcon:
                  const Icon(Icons.dns_outlined, size: QCopyIconSize.md),
            ),
          ),
        ),
        if (state?.fingerprintDisplay != null)
          SettingsTile(
            title: l10n.settingsFingerprintLabel,
            subtitle: l10n.settingsFingerprintHint,
            icon: Icons.verified_user_outlined,
            iconTone: QCopyTone.brand,
            trailing: IconButton(
              icon: const Icon(Icons.copy, size: QCopyIconSize.md),
              tooltip: l10n.settingsCopyFingerprint,
              visualDensity: VisualDensity.compact,
              onPressed: _actionAllowed
                  ? () => _runCopyThrottled(
                      state!.fingerprint ?? state.fingerprintDisplay!)
                  : null,
            ),
            child: SettingsValueChip(value: state!.fingerprintDisplay!),
          ),
        if (state?.fingerprintDisplay != null)
          SettingsTile(
            key: const ValueKey('connection_repair_row'),
            title: l10n.settingsRePair,
            icon: Icons.warning_amber_rounded,
            iconTone: QCopyTone.danger,
            tone: QCopyTone.danger,
            onTap: widget.onRepair,
          )
        else
          SettingsTile(
            key: const ValueKey('connection_start_pairing_row'),
            title: l10n.settingsStartPairing,
            subtitle: l10n.settingsFingerprintNone,
            icon: Icons.add_link,
            iconTone: QCopyTone.brand,
            onTap: widget.onStartPairing,
          ),
      ],
    );
  }

  QCopyTone _toneFor(ConnectionStatus? status, bool unavailable) {
    if (unavailable || status == null) return QCopyTone.neutral;
    return switch (status.state) {
      ConnectionState.online => QCopyTone.success,
      ConnectionState.reconnecting => QCopyTone.warning,
      ConnectionState.offline || ConnectionState.needsPairing =>
        QCopyTone.neutral,
    };
  }

  String _statusWord(
    ConnectionStatus? status,
    bool unavailable,
    AppLocalizations l10n,
  ) {
    if (unavailable || status == null) return l10n.settingsBandOffline;
    return switch (status.state) {
      ConnectionState.online => l10n.settingsBandOnline,
      ConnectionState.reconnecting => l10n.settingsBandReconnecting,
      ConnectionState.offline => l10n.settingsBandOffline,
      ConnectionState.needsPairing => l10n.settingsBandNeedsPairing,
    };
  }
}

/// The tri-tone status band: the state wash carries the tone, the dot + word
/// + mono address carry the facts, and the action line below hosts the probe
/// feedback pill (left) beside the probe action and the manual retry (right)
/// — stacked onto separate lines only when they no longer fit side by side.
class _StatusBand extends StatelessWidget {
  const _StatusBand({
    required this.tone,
    required this.accent,
    required this.statusWord,
    required this.address,
    required this.testing,
    required this.probeBlocked,
    required this.probePill,
    required this.canRetry,
    required this.onRetry,
    required this.onProbe,
  });

  final QCopyTone tone;
  final Color accent;
  final String statusWord;
  final String? address;
  final bool testing;
  final bool probeBlocked;
  final String? probePill;
  final bool canRetry;
  final VoidCallback onRetry;
  final VoidCallback onProbe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return AnimatedContainer(
      key: const Key('connection_status_band'),
      duration: QCopyMotion.fast,
      curve: QCopyMotion.easeInOut,
      width: double.infinity,
      padding: const EdgeInsets.all(QCopySpacing.space4),
      decoration: BoxDecoration(
        color: qcopyToneContainer(tone, theme.brightness),
        borderRadius: BorderRadius.circular(QCopyRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Same contract as the action line below: dot + status word flush
          // left and the mono address flush right while they fit; past that
          // the address drops to its own line instead of squeezing the
          // status word into a mid-word stack (issue #175 AC-F3).
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: QCopySpacing.space3,
            overflowSpacing: QCopySpacing.space2,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                        color: accent, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: QCopySpacing.space3),
                  Text(
                    statusWord,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(color: theme.colorScheme.onSurface),
                  ),
                ],
              ),
              Text(
                address ?? '—',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: QCopyTypography.monoFontFamily,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: QCopySpacing.space2),
          // One line while [pill | actions] fit — pill flush left, actions
          // flush right. Past that the pill keeps its own readable line and
          // the actions wrap below; the two buttons only stack when they
          // cannot share a line (issue #175 AC-F3). spaceBetween pins a lone
          // child to the START edge, so without a pill the actions ask for
          // end-alignment to stay flush right.
          OverflowBar(
            alignment: probePill != null
                ? MainAxisAlignment.spaceBetween
                : MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: QCopySpacing.space2,
            overflowSpacing: QCopySpacing.space2,
            children: [
              if (probePill != null)
                Text(
                  probePill!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              Wrap(
                spacing: QCopySpacing.space2,
                runSpacing: QCopySpacing.space2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (testing)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    TextButton.icon(
                      key: const Key('connection_probe_button'),
                      onPressed: probeBlocked ? null : onProbe,
                      icon: const Icon(Icons.wifi_find,
                          size: QCopyIconSize.sm),
                      label: Text(l10n.settingsTestConnection),
                    ),
                  if (canRetry)
                    TextButton.icon(
                      key: const Key('connection_retry_button'),
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh,
                          size: QCopyIconSize.sm),
                      label: Text(l10n.settingsStatusRetry),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
