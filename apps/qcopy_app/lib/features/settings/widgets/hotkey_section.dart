/// 「快捷键」group (desktop only, 设置 → 快捷键): the two shortcuts, ONE
/// recorder (2026-12 用户: 「搜索框角标的 Ctrl K 不生效」→ 增加两个快捷键设置).
///
///   * 「唤起历史浮窗」 — the GLOBAL hotkey that summons the history strip.
///   * 「搜索剪贴板」   — the IN-APP shortcut that opens the search panel.
///
/// Each row shows the accelerator in force RIGHT NOW and records a
/// replacement — click the caps, press a combo, apply. The popup row's new
/// registration is live before the dialog even closes
/// ([PopupHotkeyController.apply] re-arms the OS hotkey); the search row
/// publishes instantly ([SearchHotkeyController.apply] — nothing is registered
/// with the OS, so nothing can be refused). A combo another application
/// already owns is reported, not silently adopted — and neither row may take
/// the other's combo: the GLOBAL registration swallows that keystroke before
/// the app sees it, so the in-app shortcut would be dead on arrival.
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
    show popupHotkeyControllerProvider, searchHotkeyControllerProvider;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_app/services/popup_hotkey.dart';
import 'package:qcopy_app/services/search_hotkey.dart';
import 'package:qcopy_app/services/shortcut_setting.dart';

/// Desktop-only shortcut group: the popup hotkey row and the search
/// shortcut row.
class HotkeySection extends ConsumerWidget {
  /// Creates the group. [controller] / [searchController] are injectable
  /// (tests use doubles).
  const HotkeySection({
    super.key,
    PopupHotkeyController? controller,
    SearchHotkeyController? searchController,
  })  : _controller = controller,
        _searchController = searchController;

  final PopupHotkeyController? _controller;
  final SearchHotkeyController? _searchController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _shortcutTile(
          context: context,
          l10n: l10n,
          shortcut:
              _controller ?? ref.read(popupHotkeyControllerProvider),
          title: l10n.settingsPopupHotkey,
          hint: l10n.settingsPopupHotkeyHint,
          icon: Icons.keyboard_command_key,
          capsKey: const Key('hotkey_caps'),
        ),
        _shortcutTile(
          context: context,
          l10n: l10n,
          shortcut:
              _searchController ?? ref.read(searchHotkeyControllerProvider),
          title: l10n.settingsSearchHotkey,
          hint: l10n.settingsSearchHotkeyHint,
          icon: Icons.search,
          capsKey: const Key('hotkey_caps_search'),
        ),
      ],
    );
  }

  /// One row. The whole row is the tap target (2026-12 优化: 点行即弹录制
  /// 弹窗，而不是只认右侧按键帽)；the caps stay as a visible affordance.
  /// They follow [ShortcutSetting.value], so what the row spells is what the
  /// keyboard does — the same notifier the hint chips read.
  Widget _shortcutTile({
    required BuildContext context,
    required AppLocalizations l10n,
    required ShortcutSetting shortcut,
    required String title,
    required String hint,
    required IconData icon,
    required Key capsKey,
  }) {
    return SettingsTile(
      title: title,
      subtitle: hint,
      icon: icon,
      iconTone: QCopyTone.brand,
      onTap: () => _record(context, shortcut),
      trailing: ValueListenableBuilder<String>(
        valueListenable: shortcut.value,
        builder: (capsContext, accelerator, _) => _CapsButton(
          key: capsKey,
          accelerator: accelerator,
          onTap: () => _record(capsContext, shortcut),
        ),
      ),
    );
  }

  /// The one recorder both rows share: [shortcut] is the whole difference
  /// between them — it says whether a combo applies ([ShortcutSetting
  /// .canonicalize]), makes it live ([ShortcutSetting.apply]) and clears it
  /// ([ShortcutSetting.reset]).
  Future<void> _record(BuildContext context, ShortcutSetting shortcut) async {
    final l10n = AppLocalizations.of(context)!;
    var recorded = '';
    var conflict = false;

    // Why the recorded combo cannot apply — empty when it can.
    String hint() {
      if (conflict) return l10n.settingsHotkeyConflict;
      if (recorded.isEmpty) return '';
      if (shortcut.canonicalize(recorded) != null) return '';
      // Not applicable. A malformed combo is a syntax problem; a well-formed
      // one that is still refused belongs to another shortcut (the other row,
      // or the global settings hotkey) — different fix, different wording.
      return canonicalizeAccelerator(recorded) == null
          ? l10n.settingsHotkeyInvalid
          : l10n.settingsHotkeyReserved;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) {
          final theme = Theme.of(dialogContext);
          final canonical = shortcut.canonicalize(recorded);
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
                    final token = acceleratorKeyToken(key);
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
                  await shortcut.reset();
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
                // Only a combo this shortcut can take is applicable.
                onPressed: canonical == null
                    ? null
                    : () async {
                        try {
                          await shortcut.apply(canonical);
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

  /// Reads the modifiers held at this instant from the hardware keyboard —
  /// the only source of truth while a KeyDownEvent is being handled — and
  /// spells the combo the way the accelerator vocabulary does.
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
  const _CapsButton({
    super.key,
    required this.accelerator,
    required this.onTap,
  });

  final String accelerator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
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
