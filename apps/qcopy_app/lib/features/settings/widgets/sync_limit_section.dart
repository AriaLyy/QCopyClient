/// 「文件同步限制」settings section (2026-12 size-limit iteration, A2A T-6).
///
/// Renders as two rows inside the desktop settings card, in the same
/// SettingsTile shape as their row-style siblings (issue #175 AC-F2): the
/// limit row — title, the three-part rule line as its subtitle, and preset
/// pills (2/5/10/20 MB, selected = primary fill) with the custom entry
/// clamped to 1–50 (E7) as its control block — and the oversized-capture
/// banner switch row (A-8).
///
/// Writes flow through THREE mirrors so every consumer sees the change
/// without rebuilding the watcher (arch §3.2):
///   1. [WindowPreferences] — the persisted `window_prefs.json` keys
///      (`syncSizeLimitMb` / `captureBannerEnabled`), clamped on write;
///   2. `syncSizeLimitMbProvider` / `captureBannerEnabledProvider` — the
///     in-memory mirrors the watcher thunk, the banner and this section read;
///   3. the controller reacts to the limit mirror via the provider listen
///      wired in `transferQueueControllerProvider` (A-5 auto-release).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/desktop_providers.dart'
    show windowPreferences;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart'
    show SyncSizeLimit;
import 'package:qcopy_app/features/queue/queue_providers.dart'
    show captureBannerEnabledProvider, syncSizeLimitMbProvider;
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// The 「文件同步限制」 group ([prefs] injectable — tests use a temp dir).
class SyncLimitSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const SyncLimitSection({super.key, WindowPreferences? prefs})
      : _prefs = prefs;

  final WindowPreferences? _prefs;

  @override
  ConsumerState<SyncLimitSection> createState() => _SyncLimitSectionState();
}

class _SyncLimitSectionState extends ConsumerState<SyncLimitSection> {
  int? _limitMb;
  bool _banner = true;

  WindowPreferences get _prefs => widget._prefs ?? windowPreferences;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final limit = await _prefs.loadSyncSizeLimitMb();
    final banner = await _prefs.loadCaptureBannerEnabled();
    if (!mounted) return;
    // Seed the in-memory mirrors (the watcher thunk reads them LIVE).
    ref.read(syncSizeLimitMbProvider.notifier).state = limit;
    ref.read(captureBannerEnabledProvider.notifier).state = banner;
    setState(() {
      _limitMb = limit;
      _banner = banner;
    });
  }

  Future<void> _applyLimit(int rawMb) async {
    final clamped = SyncSizeLimit.clampMb(rawMb);
    await _prefs.saveSyncSizeLimitMb(clamped);
    if (!mounted) return;
    ref.read(syncSizeLimitMbProvider.notifier).state = clamped;
    setState(() => _limitMb = clamped);
  }

  Future<void> _applyBanner(bool value) async {
    await _prefs.saveCaptureBannerEnabled(value);
    if (!mounted) return;
    ref.read(captureBannerEnabledProvider.notifier).state = value;
    setState(() => _banner = value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final limitMb = _limitMb ?? SyncSizeLimit.defaultMb;

    Widget pill(int mb) {
      final selected = mb == limitMb;
      // TextButton (not InkWell): tappable in widget tests AND in the real
      // app; the visual is the same fluent pill.
      return TextButton(
        key: Key('sync_limit_preset_$mb'),
        onPressed: () => _applyLimit(mb),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 28),
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space2,
          ),
          backgroundColor: selected ? scheme.primary : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
            ),
          ),
        ),
        child: Text(
          '$mb MB',
          style: theme.textTheme.labelSmall?.copyWith(
            color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One row, same shape as the autostart / tray / hotkey rows beside it:
        // title + the rule line as the subtitle (the "why"), the controls as
        // the row's own block. The block is a Wrap so the custom entry flows
        // under the pills when the pane is narrow instead of overflowing.
        SettingsTile(
          title: l10n.settingsSyncLimitSection,
          subtitle: l10n.settingsSyncLimitRule(limitMb),
          icon: Icons.upload_file_outlined,
          iconTone: QCopyTone.brand,
          child: Wrap(
            spacing: QCopySpacing.space2,
            runSpacing: QCopySpacing.space2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final mb in const [2, 5, 10, 20]) pill(mb),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.settingsSyncLimitCustom,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: QCopySpacing.space2),
                  SizedBox(
                    width: 72,
                    child: TextField(
                      key: const Key('sync_limit_custom_input'),
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        // Digits only — the clamp runs on submit (E7).
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: theme.textTheme.labelMedium,
                      textAlignVertical: TextAlignVertical.center,
                      decoration: InputDecoration(
                        isDense: true,
                        // 2026-12-08 装机反馈「输入框样式奇怪」：全局主题没定
                        // contentPadding，outline 默认 16px 横向内边距把 72px
                        // 框的内容区压到 40px，hint「1–50」被 ellipsis 成
                        // 「1–…」；正文字号(48px 高)也比上方 28px 预设胶囊高
                        // 出一截。显式收紧 padding + labelMedium 字号——门控在
                        // sync_limit_section_test.dart「custom input styling」。
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: QCopySpacing.space2,
                          vertical: QCopySpacing.space1,
                        ),
                        hintText: '1–50',
                      ),
                      onSubmitted: (value) {
                        final parsed = int.tryParse(value.trim());
                        if (parsed != null) _applyLimit(parsed);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SettingsTile(
          key: const Key('sync_limit_banner_switch'),
          title: l10n.settingsSyncLimitBanner,
          subtitle: l10n.settingsSyncLimitBannerSubtitle,
          icon: Icons.notifications_active_outlined,
          iconTone: QCopyTone.brand,
          trailing: Switch(
            value: _banner,
            onChanged: _applyBanner,
          ),
        ),
      ],
    );
  }
}
