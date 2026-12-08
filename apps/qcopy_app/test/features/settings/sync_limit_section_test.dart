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
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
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

  Future<void> pumpSection(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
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
