import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart';

Future<void> _pump(
  WidgetTester tester,
  GlassPreset preset, {
  bool disableAnimations = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(
          body: AuroraBackground(
            preset: preset,
            brightness: Brightness.dark,
            seed: 7,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('keeps scheduling frames while breathing (AA-4)',
      (tester) async {
    await _pump(tester, GlassPreset.auroraDawn);
    // The repeating controller keeps asking for new frames.
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('holds still under reduced motion', (tester) async {
    await _pump(
      tester,
      GlassPreset.auroraDawn,
      disableAnimations: true,
    );
    await tester.pumpAndSettle();
    // Nothing animates: no further frames are scheduled.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('paints with the requested preset palette', (tester) async {
    AuroraPainter painterOf() {
      final paints = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .toList();
      for (final cp in paints.reversed) {
        final p = cp.painter;
        if (p is AuroraPainter) return p;
      }
      throw StateError('AuroraPainter not found');
    }

    await _pump(tester, GlassPreset.ink);
    final painter = painterOf();
    expect(painter.preset, GlassPreset.ink);
    expect(painter.brightness, Brightness.dark);

    // Switching presets swaps the painted palette.
    await _pump(tester, GlassPreset.tundra);
    final next = painterOf();
    expect(next.preset, GlassPreset.tundra);
    expect(next.palette.base, isNot(painter.palette.base));
  });
}
