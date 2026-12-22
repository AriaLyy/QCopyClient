  // -------------------------------------------------------------------------
  // 需求 2 (2026-10): the rail's count badges are gone — the chat / files
  // tabs no longer render 「N」 next to their glyph.
  // -------------------------------------------------------------------------
  group('the rail renders no count badge on any band', () {
    for (final mode in const [
      QCopyShellMode.iconRail,
      QCopyShellMode.tablet,
      QCopyShellMode.desktop,
    ]) {
      testWidgets('$mode: no numeric Text rides the tab entries',
          (tester) async {
        await _pumpRail(tester, mode: mode);

        // A count badge was a bare 「3」 / 「2」 Text inside the nav entry.
        // Every remaining Text in the rail is copy (labels, tooltips, the
        // status line), never a lone number.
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
          reason: '需求 2: the count badge block was removed from the rail',
        );

        // The tab entries themselves survive — only their badge is gone.
        expect(find.byKey(const Key('shell_nav_chat')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_files')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_favorites')), findsOneWidget,
            reason: 'the 已收藏 tab is a top-level entry on every band — and '
                'carries no count either (it lost the sub-item badge)');
        expect(find.byKey(const Key('shell_nav_settings')), findsOneWidget);
      });
    }
  });