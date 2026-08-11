// T-23 (§8 / UI §5): Settings window — 560 × 520 standard window.
//
// Layout (UI design §5.1):
//   ┌───────────────────────────────────────┐
//   │ QCopy Settings                    [X] │  ← title
//   │ [● Connected · Mac-MBP]               │  ← connection status bar
//   ├───────────────────────────────────────┤
//   │ ⚠ Fingerprint changed warning bar     │  ← only when mismatch
//   ├───────────────────────────────────────┤
//   │ Hub                                   │
//   │   Host: [192.168.1.10:8443]           │  ← focus-loss validation
//   │   [Test connection]                   │
//   ├───────────────────────────────────────┤
//   │ Fingerprint & Trust                   │
//   │   a1b2c3d4 e5f6a7b8  (mono)           │  ← first 8 bytes (16 hex)
//   │   [Re-pair…]                          │  ← danger, confirm dialog
//   ├───────────────────────────────────────┤
//   │ General                               │
//   │   Launch at login    [○●]             │  ← autostart switch
//   │   Theme  ( System / Light / Dark )    │  ← radio, 200ms transition
//   └───────────────────────────────────────┘
//
// AC-T23-1..5 verified by widget tests.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_desktop/presentation/pages/settings/settings_state.dart';
import 'package:qcopy_desktop/presentation/pages/settings/widgets/connection_status_bar.dart';
import 'package:qcopy_desktop/presentation/pages/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Settings window width (UI design §5.1).
const double kSettingsWidth = 560;

/// Settings window height (UI design §5.1).
const double kSettingsHeight = 520;

/// Theme transition duration (UI design §5.4: 200ms).
const Duration kThemeTransitionDuration = Duration(milliseconds: 200);

/// The settings page (T-23).
///
/// [onRePair] is invoked when the user confirms re-pairing — the parent
/// controller opens the pairing guide window (T-22).
class SettingsPage extends ConsumerStatefulWidget {
  /// Creates the settings page.
  const SettingsPage({
    super.key,
    this.onRePair,
  });

  /// Called when the user confirms re-pairing (danger button → dialog → OK).
  final VoidCallback? onRePair;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final TextEditingController _hostController = TextEditingController();
  final FocusNode _hostFocus = FocusNode();
  bool _hostInitialized = false;

  @override
  void initState() {
    super.initState();
    _hostFocus.addListener(_onHostFocusChange);
  }

  @override
  void dispose() {
    _hostFocus.removeListener(_onHostFocusChange);
    _hostController.dispose();
    _hostFocus.dispose();
    super.dispose();
  }

  void _onHostFocusChange() {
    // Validate on focus loss (UI design §5.2: "失焦校验").
    if (!_hostFocus.hasFocus) {
      ref.read(settingsNotifierProvider.notifier).validateHostPort();
    }
  }

  Future<void> _onTestConnection() async {
    ref.read(settingsNotifierProvider.notifier).clearTestResult();
    await ref.read(settingsNotifierProvider.notifier).testConnection();
    if (!mounted) return;
    _showTestToast();
  }

  void _showTestToast() {
    final state = ref.read(settingsNotifierProvider).valueOrNull;
    if (state == null || state.testResult == null) return;

    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    String message;
    Color? bgColor;
    if (state.testResult is ConnectionTestSuccess) {
      final s = state.testResult as ConnectionTestSuccess;
      message = l10n.settingsTestSuccess(s.latencyMs);
      bgColor = QCopyColors.successLight;
    } else {
      final f = state.testResult as ConnectionTestFailure;
      message = l10n.settingsTestFail(f.reason);
      bgColor = QCopyColors.dangerLight;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: bgColor,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _confirmRePair() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(l10n.settingsRePairConfirmTitle),
          content: Text(l10n.settingsRePairConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.settingsCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).brightness ==
                        Brightness.light
                    ? QCopyColors.dangerLight
                    : QCopyColors.dangerDark,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.settingsRePairConfirmButton),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      widget.onRePair?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final asyncState = ref.watch(settingsNotifierProvider);
    final statusAsync = ref.watch(settingsConnectionStatusProvider);
    final themeMode = ref.watch(themeModeProvider);
    final mismatch = ref.watch(fingerprintMismatchProvider);

    return AnimatedTheme(
      data: theme.copyWith(
        // Force the selected brightness when not system.
        brightness: themeMode == ThemeMode.dark
            ? Brightness.dark
            : (themeMode == ThemeMode.light ? Brightness.light : theme.brightness),
      ),
      duration: kThemeTransitionDuration,
      curve: QCopyMotion.easeInOut,
      child: Container(
        width: kSettingsWidth,
        height: kSettingsHeight,
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (state) {
            // Sync the host controller on first build.
            if (!_hostInitialized) {
              _hostController.text = state.hostPort;
              _hostInitialized = true;
            }

            final status = statusAsync.valueOrNull ??
                const ConnectionStatus.offline();

            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title.
                  Text(l10n.settingsTitle,
                      style: theme.textTheme.titleLarge),
                  SizedBox(height: QCopySpacing.space3),

                  // Connection status bar.
                  ConnectionStatusBar(status: status),
                  SizedBox(height: QCopySpacing.space4),

                  // Fingerprint mismatch warning (conditional).
                  if (mismatch) ...[
                    FingerprintWarningBar(onRePair: _confirmRePair),
                    SizedBox(height: QCopySpacing.space4),
                  ],

                  // Hub section.
                  _SectionHeader(label: l10n.settingsHubSection),
                  SizedBox(height: QCopySpacing.space2),
                  _buildHubSection(state, l10n, theme),
                  SizedBox(height: QCopySpacing.space6),

                  // Fingerprint section.
                  _SectionHeader(label: l10n.settingsFingerprintSection),
                  SizedBox(height: QCopySpacing.space2),
                  _buildFingerprintSection(state, l10n, theme),
                  SizedBox(height: QCopySpacing.space6),

                  // General section.
                  _SectionHeader(label: l10n.settingsGeneralSection),
                  SizedBox(height: QCopySpacing.space2),
                  _buildGeneralSection(state, l10n, theme, themeMode),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // -- Hub section ----------------------------------------------------------

  Widget _buildHubSection(
      SettingsState state, AppLocalizations l10n, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.settingsHostLabel, style: theme.textTheme.bodyMedium),
        SizedBox(height: QCopySpacing.space1),
        TextField(
          controller: _hostController,
          focusNode: _hostFocus,
          onChanged: (v) =>
              ref.read(settingsNotifierProvider.notifier).setHostPort(v),
          style: const TextStyle(fontFamily: QCopyTypography.monoFontFamily),
          decoration: InputDecoration(
            hintText: l10n.settingsHostHint,
            errorText:
                state.hasHostPortError ? l10n.settingsHostError : null,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: QCopySpacing.space2,
            ),
          ),
        ),
        SizedBox(height: QCopySpacing.space2),
        // Test connection button.
        OutlinedButton.icon(
          onPressed: state.isTestingConnection ? null : _onTestConnection,
          icon: state.isTestingConnection
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.wifi_find, size: 18),
          label: Text(
            state.isTestingConnection
                ? l10n.settingsTesting
                : l10n.settingsTestConnection,
          ),
        ),
      ],
    );
  }

  // -- Fingerprint section --------------------------------------------------

  Widget _buildFingerprintSection(
      SettingsState state, AppLocalizations l10n, ThemeData theme) {
    final display = state.fingerprintDisplay;

    if (display == null) {
      // Not paired.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.settingsFingerprintNone,
            style: theme.textTheme.bodySmall,
          ),
          SizedBox(height: QCopySpacing.space2),
          ElevatedButton(
            onPressed: widget.onRePair,
            child: Text(l10n.settingsStartPairing),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.settingsFingerprintLabel, style: theme.textTheme.bodySmall),
        SizedBox(height: QCopySpacing.space1),
        // Mono large text — first 8 bytes (16 hex), two groups.
        SelectableText(
          display,
          style: TextStyle(
            fontFamily: QCopyTypography.monoFontFamily,
            fontSize: QCopyTypography.titleLg,
            fontWeight: FontWeight.w600,
            color: theme.textTheme.titleLarge?.color,
            letterSpacing: 1.5,
          ),
        ),
        SizedBox(height: QCopySpacing.space3),
        // Re-pair danger button.
        OutlinedButton.icon(
          onPressed: _confirmRePair,
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.brightness == Brightness.light
                ? QCopyColors.dangerLight
                : QCopyColors.dangerDark,
            side: BorderSide(
              color: theme.brightness == Brightness.light
                  ? QCopyColors.dangerLight
                  : QCopyColors.dangerDark,
            ),
          ),
          icon: const Icon(Icons.warning_amber_rounded, size: 18),
          label: Text(l10n.settingsRePair),
        ),
      ],
    );
  }

  // -- General section ------------------------------------------------------

  Widget _buildGeneralSection(
    SettingsState state,
    AppLocalizations l10n,
    ThemeData theme,
    ThemeMode currentMode,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Autostart switch.
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.settingsAutostart,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Switch(
              value: state.autostartEnabled,
              onChanged: (v) =>
                  ref.read(settingsNotifierProvider.notifier).toggleAutostart(v),
            ),
          ],
        ),
        SizedBox(height: QCopySpacing.space4),
        // Theme selection.
        Text(l10n.settingsThemeLabel, style: theme.textTheme.bodyMedium),
        SizedBox(height: QCopySpacing.space2),
        Wrap(
          spacing: QCopySpacing.space2,
          children: [
            ChoiceChip(
              label: Text(l10n.settingsThemeSystem),
              selected: currentMode == ThemeMode.system,
              onSelected: (_) =>
                  ref.read(themeModeProvider.notifier).state = ThemeMode.system,
            ),
            ChoiceChip(
              label: Text(l10n.settingsThemeLight),
              selected: currentMode == ThemeMode.light,
              onSelected: (_) =>
                  ref.read(themeModeProvider.notifier).state = ThemeMode.light,
            ),
            ChoiceChip(
              label: Text(l10n.settingsThemeDark),
              selected: currentMode == ThemeMode.dark,
              onSelected: (_) =>
                  ref.read(themeModeProvider.notifier).state = ThemeMode.dark,
            ),
          ],
        ),
      ],
    );
  }
}

/// Section header row (title-md, spec §7.1).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(label, style: theme.textTheme.titleMedium);
  }
}
