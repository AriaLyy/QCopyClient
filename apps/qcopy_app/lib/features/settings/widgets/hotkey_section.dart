/// 「修改快捷键」row (desktop only, 设置 → 快捷键): shows the accelerator that
/// summons the history strip RIGHT NOW, and records a replacement — click the
/// caps, press a combo, apply. The new registration is live before the dialog
/// even closes ([PopupHotkeyController.apply] re-arms the OS hotkey), and a
/// combo another app already owns is reported, not silently adopted.
///
/// Recording constraint (mirrors what the registrar can arm): at least one
/// main modifier (⌘/Ctrl/Alt) plus a letter, digit, a punctuation key
/// (`` ` `` `-` `=` `[` `]` `\` `;` `'` `/` `,` `.`) or Space. Esc cancels,
/// ⌫ clears what was caught.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/desktop_providers.dart'
    show popupHotkeyControllerProvider;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_app/services/popup_hotkey.dart';

/// Desktop-only popup-hotkey row.
class HotkeySection extends ConsumerWidget {
  /// Creates the row. [controller] is injectable (tests use a double).
  const HotkeySection({super.key, PopupHotkeyController? controller})
      : _controller = controller;

  final PopupHotkeyController? _controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final PopupHotkeyController controller =
        _controller ?? ref.read(popupHotkeyControllerProvider);
    return SettingsGroup(
      icon: Icons.keyboard_outlined,
      title: l10n.settingsShortcutSection,
      children: [
        SettingsTile(
          title: l10n.settingsPopupHotkey,
          subtitle: l10n.settingsPopupHotkeyHint,
          icon: Icons.keyboard_command_key,
          iconTone: QCopyTone.brand,
          // The caps ARE the button: the row's tap target is the shortcut
          // itself, matching how the switch sits in the row it controls.
          trailing: ValueListenableBuilder<String>(
            valueListenable: popupHotkeySetting,
            builder: (context, accelerator, _) => _CapsButton(
              accelerator: accelerator,
              onTap: () => _record(context, controller),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _record(
    BuildContext context,
    PopupHotkeyController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    var recorded = '';
    var conflict = false;

    String hint() {
      if (conflict) return l10n.settingsHotkeyConflict;
      if (recorded.isEmpty) return '';
      return PopupHotkeyController.tryCanonicalize(recorded) == null
          ? l10n.settingsHotkeyInvalid
          : '';
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) {
          final theme = Theme.of(dialogContext);
          final canonical =
              PopupHotkeyController.tryCanonicalize(recorded);
          return AlertDialog(
            title: Text(l10n.settingsHotkeyRecordTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.settingsHotkeyRecordBody),
                const SizedBox(height: QCopySpacing.space4),
                Focus(
                  autofocus: true,
                  onKeyEvent: (node, event) {
                    if (event is! KeyDownEvent) {
                      return KeyEventResult.ignored;
                    }
                    final key = event.logicalKey;
                    if (key == LogicalKeyboardKey.escape) {
                      Navigator.of(dialogContext).pop();
                      return KeyEventResult.handled;
                    }
                    if (key == LogicalKeyboardKey.backspace) {
                      setState(() {
                        recorded = '';
                        conflict = false;
                      });
                      return KeyEventResult.handled;
                    }
                    final token = _keyToken(key);
                    if (token == null) return KeyEventResult.ignored;
                    setState(() {
                      recorded = _comboFromModifiers(token);
                      conflict = false;
                    });
                    return KeyEventResult.handled;
                  },
                  child: Container(
                    key: const Key('hotkey_recorder'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: QCopySpacing.space4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(QCopyRadius.sm),
                      border: Border.all(color: theme.colorScheme.outlineVariant),
                    ),
                    alignment: Alignment.center,
                    child: recorded.isEmpty
                        ? Text(
                            l10n.settingsHotkeyRecordWaiting,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          )
                        : QCopyKeyHint(keys: acceleratorKeyCaps(recorded)),
                  ),
                ),
                const SizedBox(height: QCopySpacing.space3),
                Text(
                  hint(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: qcopyToneColor(QCopyTone.danger, theme.brightness),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await controller.reset();
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
                child: Text(l10n.settingsHotkeyReset),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.settingsCancel),
              ),
              FilledButton(
                // Only a combo the registrar can arm is applicable.
                onPressed: canonical == null
                    ? null
                    : () async {
                        try {
                          await controller.apply(canonical);
                        } on Object {
                          // The OS kept the previous hotkey armed (the
                          // controller rolled back); say why this one failed.
                          if (dialogContext.mounted) {
                            setState(() => conflict = true);
                          }
                          return;
                        }
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      },
                child: Text(l10n.settingsHotkeyApply),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The key token the registrar vocabulary uses, or null for keys it cannot
  /// arm (arrows, F-keys, tab, …). Punctuation keys resolve through the
  /// shared vocabulary ([kPunctuationKeyLabels]) — `` ` `` / `-` / `=` / `[`
  /// `]` / `\` / `;` / `'` / `/` record just like `,` and `.` do.
  static String? _keyToken(LogicalKeyboardKey key) {
    final label = key.keyLabel;
    if (label.length == 1) {
      final lower = label.toLowerCase();
      final code = lower.codeUnitAt(0);
      final isLetter = code >= 'a'.codeUnitAt(0) && code <= 'z'.codeUnitAt(0);
      final isDigit = code >= '0'.codeUnitAt(0) && code <= '9'.codeUnitAt(0);
      if (isLetter || isDigit) return lower;
      return kPunctuationTokensByLabel[label];
    }
    if (key == LogicalKeyboardKey.space) return 'space';
    return null;
  }

  /// Reads the modifiers held at this instant from the hardware keyboard —
  /// the only source of truth while a KeyDownEvent is being handled.
  static String _comboFromModifiers(String keyToken) {
    final held = HardwareKeyboard.instance;
    final mods = <String>[
      if (held.isMetaPressed) 'cmd',
      if (held.isControlPressed) 'ctrl',
      if (held.isAltPressed) 'alt',
      if (held.isShiftPressed) 'shift',
    ];
    return [...mods, keyToken].join('+');
  }
}

/// The tappable caps of the current accelerator.
class _CapsButton extends StatelessWidget {
  const _CapsButton({required this.accelerator, required this.onTap});

  final String accelerator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('hotkey_caps'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(QCopyRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space2,
          vertical: QCopySpacing.space1,
        ),
        child: QCopyKeyHint(keys: acceleratorKeyCaps(accelerator)),
      ),
    );
  }
}
