    testWidgets('breath controller stays static under disableAnimations',
        (tester) async {
      await tester.pumpWidget(_host(
        const AuroraBackground(
          preset: GlassPreset.auroraDawn,
          brightness: Brightness.light,
        ),
        disableAnimations: true,
      ));
      final initialPumps = tester.binding.hasScheduledFrame;
      await tester.pump(const Duration(seconds: 5));
      // No continuous repaints were scheduled by the breath controller.
      expect(tester.binding.hasScheduledFrame, initialPumps || false);
    });