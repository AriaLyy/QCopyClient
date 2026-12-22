    test('640 opens the tablet rail, 1000 widens to the desktop rail', () {
      // 液态玻璃 B bands (2026-12, B-final): the desktop host's 640–899 band
      // is the narrow icon dock; ≥900 is the 236px glass sidebar (the old
      // 1000 threshold is gone).
      expect(
        resolveShellMode(640, isDesktopHost: true),
        QCopyShellMode.iconRail,
      );
      expect(
        resolveShellMode(899, isDesktopHost: true),
        QCopyShellMode.iconRail,
      );
      expect(
        resolveShellMode(900, isDesktopHost: true),
        QCopyShellMode.desktop,
      );
      expect(
        resolveShellMode(1000, isDesktopHost: true),
        QCopyShellMode.desktop,
      );
      // Touch hosts keep the tablet rail for the 640–999 band (an Android
      // tablet IS a non-desktop host and still gets the two-pane rail).
      expect(
        resolveShellMode(800, isDesktopHost: false),
        QCopyShellMode.tablet,
      );
    });