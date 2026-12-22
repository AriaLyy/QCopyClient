// T-2 gate tests: GlassBackdrop paints the aurora background for the preset
// held by glassPrefsProvider, and repaints when the preset changes.
//
// Widget tests use an IN-MEMORY repository: the real prefs store is file IO,
// which never resumes inside the FakeAsync zone of `testWidgets` (MemPrefs
// lesson, 2026-12 re-confirmed flakily). The real store is covered by the
// plain `test()`s in window_preferences_glass_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_backdrop.dart';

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

AuroraPainter? _painterOf(WidgetTester tester) {
  for (final cp in tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .toList()
      .reversed) {
    final p = cp.painter;
    if (p is AuroraPainter) return p;
  }
  return null;
}

Future<ProviderContainer> _host(
  WidgetTester tester,
  _FakeGlassRepo repo,
) async {
  final container = ProviderContainer(overrides: [
    glassPrefsRepositoryProvider.overrideWithValue(repo),
  ]);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const Scaffold(body: GlassBackdrop()),
      ),
    ),
  );
  // The notifier's async build resolves in microtasks (no real IO with the
  // fake) — but the breathing animation repeats forever, so pump fixed
  // amounts instead of pumpAndSettle.
  await container.read(glassPrefsProvider.future);
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('paints the provider-held preset and follows updates',
      (tester) async {
    final repo = _FakeGlassRepo();
    final container = await _host(tester, repo);

    final first = _painterOf(tester);
    expect(first, isNotNull);
    expect(first!.preset, GlassPreset.auroraDawn);

    await container
        .read(glassPrefsProvider.notifier)
        .updatePreset(GlassPreset.dusk);
    await tester.pump(const Duration(milliseconds: 100));

    final second = _painterOf(tester);
    expect(second, isNotNull);
    expect(second!.preset, GlassPreset.dusk);
    expect(second.palette.base, isNot(first.palette.base));
  });

  testWidgets('write-through reaches the repository', (tester) async {
    final repo = _FakeGlassRepo();
    final container = await _host(tester, repo);
    expect(repo.writes, 0);

    await container
        .read(glassPrefsProvider.notifier)
        .updatePreset(GlassPreset.ink);
    expect(repo.writes, 1);
    expect(repo._value, GlassPreset.ink);
  });
}
