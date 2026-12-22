    test('640 opens the tablet rail, 1000 widens to the desktop rail', () {
      expect(
        resolveShellMode(640, isDesktopHost: true),
        QCopyShellMode.tablet,
      );
      expect(
        resolveShellMode(999, isDesktopHost: true),
        QCopyShellMode.tablet,
      );
      expect(
        resolveShellMode(1000, isDesktopHost: true),
        QCopyShellMode.desktop,
      );
      // The tablet band is width-driven on any host (an Android tablet IS
      // a non-desktop host and still gets the two-pane rail).
      expect(
        resolveShellMode(800, isDesktopHost: false),
        QCopyShellMode.tablet,
      );
    });