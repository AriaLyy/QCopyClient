// SyncLimitSection — settings gate tests (2026-12 size-limit iteration,
// A2A T-6).
//
// Covers AC-6 (default 5 highlighted), AC-7 (persist + clamp + rule line),
// AC-8 (raising the limit auto-releases pending rows through the REAL
// provider→controller wiring), AC-18 (banner switch persistence + default).
//
// Persistence uses an in-memory [MemPrefs]: widget tests run inside a
// FakeAsync zone where REAL disk-IO futures never resume (the production
// singleton's save/load would hang the await). The contract under test is
// the section↔prefs↔provider-mirror flow, not the JSON file itself — that
// file format is already guarded by the T-1 store/prefs tests.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/features/settings/widgets/sync_limit_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/window_preferences.dart';

void main() {
  late MemPrefs prefs;
  late FakeSend send;

  setUp(() {
    send = FakeSend();
    prefs = MemPrefs();
  });

  // 2026-12-08: the custom-input styling gates compare rendered hint width
  // against true text metrics. The default widget-test font draws every
  // glyph ~1em wide, which would flag truncation regardless of production
  // truth — load the bundled Inter and pump under the production theme
  // (same host idiom as shell_nav_rail_test.dart).
  setUpAll(() async {
    final loader = FontLoader('MiSans');
    for (final asset in [
      'assets/fonts/MiSans-Regular.ttf',
      'assets/fonts/MiSans-Medium.ttf',
      'assets/fonts/MiSans-Demibold.ttf',
    ]) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  });

  Future<void> pumpSection(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: QCopyTheme.desktopLightTheme,
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SyncLimitSection(prefs: prefs),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(SyncLimitSection)),
      );

  testWidgets(
      'AC-T6-1 / AC-6: a fresh host shows the 5 MB preset highlighted and '
      'the rule line carries the default', (tester) async {
    await pumpSection(tester);
    final l10n = AppLocalizations.of(
        tester.element(find.byType(SyncLimitSection)))!;
    final scheme = Theme.of(
      tester.element(find.byType(SyncLimitSection)),
    ).colorScheme;

    // The 5 MB pill is the selected one (primary fill; others are not).
    Color? pillFill(Key key) => (tester
            .widget<TextButton>(
              find.byKey(key),
            )
            .style
            ?.backgroundColor)
        ?.resolve({});
    expect(pillFill(const Key('sync_limit_preset_5')), scheme.primary);
    expect(pillFill(const Key('sync_limit_preset_2')), isNot(scheme.primary));
    expect(pillFill(const Key('sync_limit_preset_20')), isNot(scheme.primary));

    // The rule line reflects the default threshold.
    expect(find.text(l10n.settingsSyncLimitRule(5)), findsOneWidget);
  });

  testWidgets(
      'AC-T6-2 / AC-7: picking a preset persists, mirrors into the provider '
      'and updates the rule line; custom 0/51 clamp to 1/50 (E7)',
      (tester) async {
    await pumpSection(tester);
    final l10n = AppLocalizations.of(
        tester.element(find.byType(SyncLimitSection)))!;

    await tester.tap(find.byKey(const Key('sync_limit_preset_10')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(prefs.values['syncSizeLimitMb'], 10);
    expect(containerOf(tester).read(syncSizeLimitMbProvider), 10);
    expect(find.text(l10n.settingsSyncLimitRule(10)), findsOneWidget);

    // Custom entry clamps on both edges.
    await tester.enterText(
        find.byKey(const Key('sync_limit_custom_input')), '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(prefs.values['syncSizeLimitMb'], 1);

    await tester.enterText(
        find.byKey(const Key('sync_limit_custom_input')), '51');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(prefs.values['syncSizeLimitMb'], 50);
  });

  testWidgets(
      'AC-T6-3 / AC-8 integration: raising the limit through the section '
      'auto-releases a fitting pending row via the provider→controller '
      'wiring', (tester) async {
    final repo = MemRepo();
    final controller = TransferQueueController(
      repository: repo,
      sendFile: send.call,
      loadLimitMb: () async => 5,
    );
    await controller.restore();
    // An 8 MB capture waits for a decision under the 5 MB default.
    controller.capture(QueuedTransfer(
      id: 'eight',
      path: 'D:/x/eight.zip',
      name: 'eight.zip',
      sizeBytes: 8 * 1024 * 1024,
      capturedAtMs: 1,
      status: QueuedTransferStatus.pending,
    ));

    await pumpSection(tester, overrides: [
      // Same wiring as the production provider: the limit mirror drives the
      // controller's auto-release.
      transferQueueControllerProvider.overrideWith((ref) {
        ref.listen<int>(
          syncSizeLimitMbProvider,
          (_, next) => controller.syncSizeLimitChanged(next),
        );
        ref.onDispose(controller.dispose);
        return controller;
      }),
    ]);

    // Production resolves the controller eagerly (the watcher provider reads
    // it); mirror that here so the provider→controller listen is live.
    containerOf(tester).read(transferQueueControllerProvider);

    await tester.tap(find.byKey(const Key('sync_limit_preset_10')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    expect(send.calls, hasLength(1), reason: 'A-5: 8MB pending auto-confirms');
  });

  testWidgets(
      'AC-T6-4 / AC-18: the banner switch defaults ON, toggling off '
      'persists and mirrors; a fresh host reads the persisted value',
      (tester) async {
    await pumpSection(tester, overrides: []);

    Switch switchWidget() => tester.widget<Switch>(
          find.descendant(
            of: find.byKey(const Key('sync_limit_banner_switch')),
            matching: find.byType(Switch),
          ),
        );
    expect(switchWidget().value, isTrue);

    await tester.tap(find.descendant(
      of: find.byKey(const Key('sync_limit_banner_switch')),
      matching: find.byType(Switch),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(switchWidget().value, isFalse);
    expect(prefs.values['captureBannerEnabled'], isFalse);
    expect(containerOf(tester).read(captureBannerEnabledProvider), isFalse);

    // A fresh section instance (fresh prefs read) restores the OFF state.
    await pumpSection(tester);
    expect(switchWidget().value, isFalse);
  });

  // 2026-12-08 装机反馈「自定义输入框样式奇怪」：裸 TextField（isDense +
  // 全局主题默认 padding/正文字号）把 72px 框里的 hint「1–50」ellipsis 成
  // 「1–…」，字段高度也和上方 28px 预设胶囊不齐。两条门控锁死：
  group('custom input styling (2026-12-08 输入框样式异常)', () {
    testWidgets('the 1–50 hint renders whole — no ellipsis inside 72px',
        (tester) async {
      await pumpSection(tester);

      final hint = find.text('1–50');
      expect(hint, findsOneWidget);

      // InputDecorator 把 hint 段落按内容区全宽（tight width）排版，渲染
      // 宽度永远等于约束宽——是否截断要看约束容不容得下完整排版宽。
      // 样式取渲染段落自身（装饰器合并后的有效样式），不从 widget 树猜。
      final paragraph = tester.renderObject<RenderParagraph>(hint);
      final painter = TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      expect(
        paragraph.constraints.maxWidth,
        greaterThanOrEqualTo(painter.width),
        reason: 'hint「1–50」的内容区容不下完整文本——会被 ellipsis 成「1–…」',
      );
    });

    testWidgets('the field is pill-height compact — matches the 28px '
        'preset pills beside it', (tester) async {
      await pumpSection(tester);

      final field =
          tester.getRect(find.byKey(const Key('sync_limit_custom_input')));
      expect(
        field.height,
        lessThanOrEqualTo(32),
        reason: '输入框比预设胶囊高出一截，样式不齐',
      );
    });
  });

  // 评审遗留 #4（PR #168 处置回执，issue #175 AC-F2）：拍平后这一块是三个
  // 裸 Padding 块 + 一个原生 SwitchListTile——与同卡内其它 SettingsTile 行
  // 不同构（没有图标列/标题，内边距与行高各自为政），裸胶囊也没有一行
  // 文字说明限制的是什么。门控锁死「行式统一」：块内只有 SettingsTile 行。
  group('AC-F2 row unification (settings redesign review leftover #4)', () {
    Finder limitRow() => find.ancestor(
          of: find.byKey(const Key('sync_limit_preset_5')),
          matching: find.byType(SettingsTile),
        );

    testWidgets('the section is built from SettingsTile rows only',
        (tester) async {
      await pumpSection(tester);

      final fragment = tester.widget<Column>(
        find
            .descendant(
              of: find.byType(SyncLimitSection),
              matching: find.byType(Column),
            )
            .first,
      );
      expect(fragment.children, isNotEmpty);
      expect(
        fragment.children,
        everyElement(isA<SettingsTile>()),
        reason: '块内仍有裸 Padding / 原生 ListTile，未与行式兄弟同构',
      );
    });

    testWidgets(
        'title, rule line, preset pills and the custom field all live in '
        'the limit row', (tester) async {
      await pumpSection(tester);
      final l10n = AppLocalizations.of(
          tester.element(find.byType(SyncLimitSection)))!;

      expect(limitRow(), findsOneWidget);

      for (final mb in const [2, 5, 10, 20]) {
        expect(
          find.descendant(
            of: limitRow(),
            matching: find.byKey(Key('sync_limit_preset_$mb')),
          ),
          findsOneWidget,
        );
      }
      for (final part in [
        find.byKey(const Key('sync_limit_custom_input')),
        find.text(l10n.settingsSyncLimitCustom),
        find.text(l10n.settingsSyncLimitRule(5)),
      ]) {
        expect(
          find.descendant(of: limitRow(), matching: part),
          findsOneWidget,
        );
      }
      // 裸胶囊没有标题行说明限制的是什么。
      expect(
        find.descendant(
          of: limitRow(),
          matching: find.text(l10n.settingsSyncLimitSection),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'the banner row is a SettingsTile with a trailing switch — no stock '
        'SwitchListTile', (tester) async {
      await pumpSection(tester);
      final l10n = AppLocalizations.of(
          tester.element(find.byType(SyncLimitSection)))!;

      expect(find.byType(SwitchListTile), findsNothing);

      final row = find.byKey(const Key('sync_limit_banner_switch'));
      expect(row, findsOneWidget);
      final tile = tester.widget<SettingsTile>(row);
      expect(tile.title, l10n.settingsSyncLimitBanner);
      expect(tile.subtitle, l10n.settingsSyncLimitBannerSubtitle);
      expect(tile.trailing, isA<Switch>());
    });

    testWidgets('both row titles share one left inset', (tester) async {
      await pumpSection(tester);
      final l10n = AppLocalizations.of(
          tester.element(find.byType(SyncLimitSection)))!;

      final limitTitle =
          tester.getRect(find.text(l10n.settingsSyncLimitSection));
      final bannerTitle =
          tester.getRect(find.text(l10n.settingsSyncLimitBanner));
      expect(
        bannerTitle.left,
        limitTitle.left,
        reason: '两行标题左缘不齐——图标列/内边距没有走同一行规格',
      );
    });

    testWidgets(
        'on the wide band the pills and the custom field share one run',
        (tester) async {
      await pumpSection(tester);

      final field =
          tester.getRect(find.byKey(const Key('sync_limit_custom_input')));
      final pill =
          tester.getRect(find.byKey(const Key('sync_limit_preset_20')));
      expect(
        field.center.dy,
        moreOrLessEquals(pill.center.dy, epsilon: 1),
        reason: '自定义输入仍独占一行，没有与预设胶囊同排',
      );
    });

    testWidgets(
        'on a narrow band the control block wraps without overflowing',
        (tester) async {
      tester.view.physicalSize = const Size(300, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await pumpSection(tester);
      // Let the section's async seed settle after the resize.
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('sync_limit_custom_input')), findsOneWidget);
      expect(find.byKey(const Key('sync_limit_preset_20')), findsOneWidget);
    });
  });
}

// ---------------------------------------------------------------------------
// Doubles
// ---------------------------------------------------------------------------

/// In-memory [WindowPreferences] double (see the library doc: FakeAsync-safe).
class MemPrefs extends WindowPreferences {
  // The resolver is never reached — every load/save is overridden below.
  MemPrefs() : super(resolveBaseDir: () async => Directory.systemTemp);

  final Map<String, Object> values = {};

  @override
  Future<int> loadSyncSizeLimitMb() async =>
      values['syncSizeLimitMb'] as int? ?? 5;

  @override
  Future<void> saveSyncSizeLimitMb(int limitMb) async {
    values['syncSizeLimitMb'] = limitMb;
  }

  @override
  Future<bool> loadCaptureBannerEnabled() async =>
      values['captureBannerEnabled'] as bool? ?? true;

  @override
  Future<void> saveCaptureBannerEnabled(bool value) async {
    values['captureBannerEnabled'] = value;
  }
}

class MemRepo implements TransferQueueRepository {
  @override
  Future<List<QueuedTransfer>> load() async => const [];

  @override
  Future<void> save(List<QueuedTransfer> rows) async {}
}

class FakeSend {
  final List<PickedFile> calls = [];

  Future<SendResult> call(PickedFile file) async {
    calls.add(file);
    return const SendResult(status: SendStatus.sent, serverTs: 1);
  }
}
