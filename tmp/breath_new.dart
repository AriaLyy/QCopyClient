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