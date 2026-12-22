      // 液态玻璃 B: the app is frameless everywhere now — the reveal path
      // restores the HIDDEN title bar (the in-app 48px bar owns the chrome),
      // never the native one.
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden,
          windowButtonVisibility: false);