// T-36 (UI design §6): hub settings group — the host:port field with live
// validation and the connection probe, as two rows of one card.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/settings_state.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// How long the test-connection action stays locked after firing
/// (flutter-dev 规范: 按钮防抖; leading-edge throttle, same pattern as the
/// missed-files banner).
@visibleForTesting
const Duration kTestConnectionThrottle = Duration(milliseconds: 500);

/// The hub connection group (AC-T36-1).
class HubSection extends ConsumerStatefulWidget {
  /// Constructs the section.
  const HubSection({super.key});

  @override
  ConsumerState<HubSection> createState() => _HubSectionState();
}

class _HubSectionState extends ConsumerState<HubSection> {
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

  /// Focus-loss re-validation (UI §6 失焦校验) + immediate persistence
  /// (PRD §2 配置中枢地址 / §8, AC-T36-1): a valid, changed address is
  /// committed to the hub gateway record — no save button, the page is
  /// immediate-effect by design. The RUNNING session keeps its current
  /// endpoint until reconnect (see [SettingsNotifier.commitHostPort]).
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
    setState(() {});
  }

  void _runProbe() => _runThrottled(_onTestConnection);

  Future<void> _onTestConnection() async {
    await ref.read(settingsNotifierProvider.notifier).testConnection();
    if (!mounted) return;
    _showResultSnackBar();
  }

  void _showResultSnackBar() {
    final result = ref.read(settingsNotifierProvider).valueOrNull?.testResult;
    if (result == null) return;

    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final String message;
    final QCopyTone tone;
    if (result is ConnectionTestSuccess) {
      message = l10n.settingsTestSuccess(result.latencyMs);
      tone = QCopyTone.success;
    } else if (result is ConnectionTestFailure) {
      message = localizeTestFailReason(l10n, result.reason);
      tone = QCopyTone.danger;
    } else {
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: qcopyToneColor(tone, theme.brightness),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Recap of the previous probe, so the result outlives the SnackBar.
  String? _lastResultLine(SettingsState? state, AppLocalizations l10n) {
    final result = state?.testResult;
    if (result is ConnectionTestSuccess) {
      return l10n.settingsLastProbe(l10n.settingsTestSuccess(result.latencyMs));
    }
    if (result is ConnectionTestFailure) {
      return l10n
          .settingsLastProbe(localizeTestFailReason(l10n, result.reason));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(settingsNotifierProvider).valueOrNull;
    final testing = state?.isTestingConnection ?? false;
    // testConnection returns silently for an unparsable draft, so the row is
    // disabled instead of looking like it did nothing.
    final probeBlocked = testing ||
        !_actionAllowed ||
        (state?.hasHostPortError ?? false) ||
        (state?.hostPort.trim().isEmpty ?? true);

    if (state != null && !_hostInitialized) {
      _hostController.text = state.hostPort;
      _hostInitialized = true;
    }

    return SettingsGroup(
      icon: Icons.dns,
      title: l10n.settingsHubSection,
      footer: l10n.settingsInstantApply,
      children: [
        SettingsTile(
          title: l10n.settingsHostLabel,
          subtitle: l10n.settingsHostHint,
          icon: Icons.link,
          iconTone: QCopyTone.brand,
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
        SettingsTile(
          title: l10n.settingsTestConnection,
          subtitle: _lastResultLine(state, l10n),
          icon: Icons.wifi_find,
          iconTone: QCopyTone.brand,
          // Tapping anywhere on the row runs the probe; blocked while it is
          // already in flight or inside the debounce window.
          onTap: probeBlocked ? null : _runProbe,
          trailing: testing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
        ),
      ],
    );
  }
}
