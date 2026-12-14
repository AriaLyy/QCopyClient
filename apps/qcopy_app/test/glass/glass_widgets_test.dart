import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_droplet.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_scroll_fade.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surfaces.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool disableAnimations = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _pumpDroplet(WidgetTester tester, Rect target) async {
  await _pump(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        height: 44,
        child: Stack(children: [
          GlassDroplet(target: target, brightness: Brightness.dark),
        ]),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GlassPanel / GlassOverlay / GlassBar', () {
    testWidgets('panel stacks base frost, deep frost and tint layers',
        (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 400,
          height: 300,
          child: GlassPanel(
            recipe: GlassRecipe.panel,
            brightness: Brightness.dark,
            child: const SizedBox.expand(),
          ),
        ),
      );
      // Base frost + centre deep frost.
      expect(
        find.byType(BackdropFilter, skipOffstage: false),
        findsNWidgets(2),
      );
      // Gradient tint layer exists above the frost.
      expect(find.byType(DecoratedBox, skipOffstage: false), findsWidgets);
      // Panel radius follows the design token (desktop 28).
      final clip = tester.widget<ClipRRect>(
        find.byType(ClipRRect, skipOffstage: false).first,
      );
      expect(clip.borderRadius, BorderRadius.circular(28));
    });

    testWidgets('bar recipe uses the bar radius token', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 300,
          height: 56,
          child: GlassBar(
            brightness: Brightness.light,
            child: const SizedBox.expand(),
          ),
        ),
      );
      final clip = tester.widget<ClipRRect>(
        find.byType(ClipRRect, skipOffstage: false).first,
      );
      expect(clip.borderRadius, BorderRadius.circular(22));
    });

    testWidgets('overlay recipe renders with its own tint',
        (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 300,
          height: 200,
          child: GlassOverlay(
            brightness: Brightness.light,
            child: const SizedBox.expand(),
          ),
        ),
      );
      final gradients = tester
          .widgetList<DecoratedBox>(
            find.byType(DecoratedBox, skipOffstage: false),
          )
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.gradient != null)
          .toList();
      expect(gradients, isNotEmpty);
    });
  });

  group('GlassDroplet', () {
    testWidgets('animates to the new target with the spec curve/duration',
        (tester) async {
      const target = Rect.fromLTWH(0, 0, 44, 44);
      const moved = Rect.fromLTWH(88, 0, 44, 44);
      await _pumpDroplet(tester, target);
      await tester.pumpAndSettle();

      await _pumpDroplet(tester, moved);
      // Mid-flight: not at target yet.
      await tester.pump(const Duration(milliseconds: 100));
      final mid = tester.getTopLeft(find.byType(GlassDroplet));
      expect(mid.dx, greaterThan(0));
      expect(mid.dx, lessThan(88));

      // Settled exactly on target.
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(GlassDroplet)),
        const Offset(88, 0),
      );
    });

    testWidgets('respects reduced motion by jumping instantly',
        (tester) async {
      const target = Rect.fromLTWH(0, 0, 44, 44);
      const moved = Rect.fromLTWH(88, 0, 44, 44);
      await _pumpDroplet(tester, target);
      await tester.pumpAndSettle();

      await _pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 44,
            child: Stack(children: [
              GlassDroplet(target: moved, brightness: Brightness.dark),
            ]),
          ),
        ),
        disableAnimations: true,
      );
      await tester.pump();
      expect(
        tester.getTopLeft(find.byType(GlassDroplet)),
        const Offset(88, 0),
      );
    });
  });

  group('GlassScrollFade', () {
    testWidgets('wraps its child in a shader mask', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 300,
          height: 400,
          child: GlassScrollFade(
            edge: GlassFadeEdge.top,
            child: const SizedBox.expand(),
          ),
        ),
      );
      expect(
        find.byType(ShaderMask, skipOffstage: false),
        findsOneWidget,
      );
    });

    test('top fade covers the design fade band (84px far / 40px near)',
        () {
      final gradient =
          GlassScrollFade.gradientFor(GlassFadeEdge.top, extent: 400);
      // Below the near band the mask stays at the faint floor; it ramps to
      // fully visible across the near→far span, then holds.
      expect(gradient.stops, [0.0, 40 / 400, 84 / 400]);
      expect(gradient.colors.first.a, closeTo(0.2, 0.001));
      expect(gradient.colors[1].a, closeTo(0.2, 0.001));
      expect(gradient.colors.last.a, 1.0);
    });

    test('bottom fade mirrors the band', () {
      final gradient =
          GlassScrollFade.gradientFor(GlassFadeEdge.bottom, extent: 400);
      expect(gradient.stops, [1 - 84 / 400, 1 - 40 / 400, 1.0]);
      expect(gradient.colors.first.a, 1.0);
      expect(gradient.colors.last.a, closeTo(0.2, 0.001));
    });
  });
}
