// T-2 gate tests: the 背景 row in the merged 偏好 section — four preset
// segments, write-through to the glass prefs store, live mirror update, and
// the selection surviving a remount over the same store (restart, AC-T2-1).
//
// Widget tests use an IN-MEMORY repository (real file IO never resumes inside
// the FakeAsync zone — MemPrefs lesson); the real store roundtrip lives in
// window_preferences_glass_test.dart's plain tests.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/features/settings/widgets/preferences_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

class _FakeGlassRepo implements GlassPrefsRepository {
  _FakeGlassRepo([this._value = GlassPreset.auroraDawn]);

  GlassPreset _value;
  int writes = 0;

  @override
  Future<GlassPreset> read() async => _value;

  @override
  Future<void> write(GlassPreset preset) async {
    _value = preset;
    writes++;
  }
}

Future<ProviderContainer> _host(WidgetTester tester, _FakeGlassRepo repo) async {
  final container = ProviderContainer(overrides: [
    glassPrefsRepositoryProvider.overrideWithValue(repo),
  ]);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: SingleChildScrollView(child: PreferencesSection()),
        ),
      ),
    ),
  );
  await container.read(glassPrefsProvider.future);
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows the four preset segments (AA-3: 首发四套)',
      (tester) async {
    await _host(tester, _FakeGlassRepo());
    for (final name in ['晨光', '苔原', '暮色', '墨色']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
  });

  testWidgets('tapping a preset updates mirror + store and re-mounts picked',
      (tester) async {
    final repo = _FakeGlassRepo();
    final container = await _host(tester, repo);

    await tester.tap(find.text('暮色'));
    await tester.pump(const Duration(milliseconds: 100));

    // Mirror updated (the shell backdrop reads this provider)...
    expect(container.read(glassPrefsProvider).value, GlassPreset.dusk);
    // ...and the store write-through happened.
    expect(repo.writes, 1);
    expect(repo._value, GlassPreset.dusk);

    // "Reboot": a fresh container/host seeded with the persisted value keeps
    // the pick on screen.
    final container2 = await _host(tester, _FakeGlassRepo(GlassPreset.dusk));
    expect(container2.read(glassPrefsProvider).value, GlassPreset.dusk);
    final duskSeg = tester.widget<SegmentedButton<GlassPreset>>(
      find.byType(SegmentedButton<GlassPreset>),
    );
    expect(duskSeg.selected, {GlassPreset.dusk});
  });
}
