// T-36 (UI design §6): hub settings section — host:port input with live
// validation (red border on invalid input) and the test-connection action.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// How long the test-connection action stays locked after firing
/// (flutter-dev 规范: 按钮防抖; leading-edge throttle, same pattern as the
/// missed-files banner).
@visibleForTesting
const Duration kTestConnectionThrottle = Duration(milliseconds: 500);

/// The hub connection section (AC-T36-1).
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

  Future<void> _onTestConnection() async {
    final notifier = ref.read(settingsNotifierProvider.notifier);
    await notifier.testConnection();
    if (!mounted) return;
    _showResultSnackBar();
  }

  void _showResultSnackBar() {
    final result =
        ref.read(settingsNotifierProvider).valueOrNull?.testResult;
    if (result == null) return;

    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final String message;
    final Color background;
    if (result is ConnectionTestSuccess) {
      message = l10n.settingsTestSuccess(result.latencyMs);
      background = theme.brightness == Brightness.light
          ? QCopyColors.successLight
          : QCopyColors.successDark;
    } else if (result is ConnectionTestFailure) {
      message = localizeTestFailReason(l10n, result.reason);
      background = theme.brightness == Brightness.light
          ? QCopyColors.dangerLight
          : QCopyColors.dangerDark;
    } else {
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: background,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(settingsNotifierProvider).valueOrNull;

    if (state != null && !_hostInitialized) {
      _hostController.text = state.hostPort;
      _hostInitialized = true;
    }

    final testing = state?.isTestingConnection ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.settingsHostLabel, style: theme.textTheme.bodyMedium),
        SizedBox(height: QCopySpacing.space2),
        TextField(
          controller: _hostController,
          focusNode: _hostFocus,
          onChanged: (v) =>
              ref.read(settingsNotifierProvider.notifier).updateHostPort(v),
          style: const TextStyle(fontFamily: QCopyTypography.monoFontFamily),
          decoration: InputDecoration(
            hintText: l10n.settingsHostHint,
            errorText: (state?.hasHostPortError ?? false)
                ? l10n.settingsHostError
                : null,
            isDense: true,
          ),
        ),
        SizedBox(height: QCopySpacing.space3),
        // Test connection: disabled while probing, throttled against
        // double-taps (500ms window).
        SizedBox(
          height: QCopyCompactDimens.touchTargetMin,
          child: OutlinedButton.icon(
            onPressed: testing || !_actionAllowed
                ? null
                : () => _runThrottled(_onTestConnection),
            icon: testing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_find, size: 18),
            label: Text(
              testing ? l10n.settingsTesting : l10n.settingsTestConnection,
            ),
          ),
        ),
      ],
    );
  }
}
