/// Widget gating tests for the glass widgets (T-1 / AC-T1-3).
///
/// Droplet placement, scroll-fade mask presence, window-button specs and
/// the aurora breathing gate (runs by default, static under
/// `disableAnimations`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_preset.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_effects.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_window_buttons.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
      theme: QCopyTheme.desktopLightTheme,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(body: child),
      ),
    );

void main() {
  group('GlassDroplet', () {
    testWidgets('renders at the target rect', (tester) async {
      await tester.pumpWidget(_host(
        Stack(
          children: const [
            GlassDroplet(target: Rect.fromLTWH(12, 40, 100, 36)),
          ],
        ),
      ));
      await tester.pump(const Duration(seconds: 1));
      final box = tester.getTopLeft(find.byKey(const Key('glass_droplet')));
      expect(box, const Offset(12, 40));
      final size = tester.getSize(find.byKey(const Key('glass_droplet')));
      expect(size, const Size(100, 36));
    });

    testWidgets('hides without a target (pairing/revoked clear the rail)',
        (tester) async {
      await tester.pumpWidget(_host(
        Stack(
          children: const [GlassDroplet(target: null)],
        ),
      ));
      expect(find.byKey(const Key('glass_droplet')), findsNothing);
    });
  });

  group('GlassScrollFade', () {
    testWidgets('wraps the child (mask present, child visible)',
        (tester) async {
      await tester.pumpWidget(_host(
        const GlassScrollFade.both(
          child: SizedBox(width: 100, height: 400, child: Text('content')),
        ),
      ));
      expect(find.text('content'), findsOneWidget);
      expect(find.byType(ShaderMask), findsOneWidget);
    });
  });

  group('window buttons', () {
    testWidgets('round trio renders the three controls', (tester) async {
      await tester.pumpWidget(_host(const Row(children: [
        GlassTitleWindowButtons(),
      ])));
      expect(find.byKey(const Key('win_btn_minimize')), findsOneWidget);
      expect(find.byKey(const Key('win_btn_maximize')), findsOneWidget);
      expect(find.byKey(const Key('win_btn_close')), findsOneWidget);
    });

    testWidgets('win32 trio renders 46×48 controls', (tester) async {
      await tester.pumpWidget(_host(const Row(children: [
        GlassWin32WindowButtons(),
      ])));
      final close = find.byKey(const Key('win32_btn_close'));
      expect(close, findsOneWidget);
      expect(
        tester.getSize(close),
        const Size(QCopyGlassDimens.win32ButtonWidth,
            QCopyGlassDimens.win32ButtonHeight),
      );
    });

    testWidgets('tapping a control does not throw headless', (tester) async {
      await tester.pumpWidget(_host(const Row(children: [
        GlassTitleWindowButtons(),
      ])));
      await tester.tap(find.byKey(const Key('win_btn_minimize')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('win_btn_close')));
      await tester.pump();
    });
  });

  group('AuroraBackground', () {
    testWidgets('mounts and paints (first frame base, image lands later)',
        (tester) async {
      await tester.pumpWidget(_host(
        const AuroraBackground(
          preset: GlassPreset.auroraDawn,
          brightness: Brightness.light,
        ),
      ));
      await tester.pump();
      expect(find.byType(AuroraBackground), findsOneWidget);
      // Let the async image render + a few breath ticks run without error.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('breath controller stays static under disableAnimations',
        (tester) async {
      await tester.pumpWidget(_host(
        const AuroraBackground(
          preset: GlassPreset.auroraDawn,
          brightness: Brightness.light,
        ),
        disableAnimations: true,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // reduced-motion: the aurora must not keep scheduling frames — at rest
      // nothing is queued.
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.hasScheduledFrame, isFalse,
          reason: 'disableAnimations: the breath loop is parked');
    });
  });
}
