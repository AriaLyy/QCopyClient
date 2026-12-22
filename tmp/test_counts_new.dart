  // -------------------------------------------------------------------------
  // 液态玻璃 B (2026-12, B-final 侧栏): the counts are BACK on the expanded
  // bands — the 文件 row carries the 全部内容 count and 已收藏 its own
  // (kit `.cnt`, live from the file list state). The collapsed icon dock
  // still hides them (64px has no room), and the queue badge keeps its own
  // tri-state contract (its group below).
  // -------------------------------------------------------------------------
  group('nav-row counts follow the B-final sidebar', () {
    for (final mode in const [
      QCopyShellMode.tablet,
      QCopyShellMode.desktop,
    ]) {
      testWidgets('$mode: 文件 / 已收藏 rows carry live counts', (tester) async {
        await _pumpRail(tester, mode: mode);

        final texts = tester
            .widgetList<Text>(find.descendant(
              of: find.byType(ShellNavRail),
              matching: find.byType(Text),
            ))
            .map((t) => t.data ?? '')
            .toList();
        final numbers =
            texts.where((data) => RegExp(r'^\d+$').hasMatch(data));
        // 文件 + 已收藏 = two live counts (harness store is empty → 0).
        expect(numbers.length, greaterThanOrEqualTo(2),
            reason: 'B-final sidebar: the 文件 / 已收藏 rows show counts');

        // The tab entries themselves survive with their counts.
        expect(find.byKey(const Key('shell_nav_chat')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_files')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_favorites')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_settings')), findsOneWidget);
      });
    }

    testWidgets('iconRail: counts stay hidden on the 64px dock',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      final texts = tester
          .widgetList<Text>(find.descendant(
            of: find.byType(ShellNavRail),
            matching: find.byType(Text),
          ))
          .map((t) => t.data ?? '')
          .toList();
      expect(
        texts.where((data) => RegExp(r'^\d+$').hasMatch(data)),
        isEmpty,
        reason: 'collapsed dock: no room for counts — the badge (tri-state) '
            'is the only numeric affordance, and it is absent at 0/0',
      );
    });
  });