    await windowManager.setSize(_kDefaultWindowSize);
    // 液态玻璃 B (2026-12): frameless window — the unified in-app title bar
    // (48px, page title + round window buttons) replaces the native one on
    // every desktop surface. The ⌘K strip path already ran hidden-titlebar
    // sessions; restyleMain must now restore HIDDEN, not normal.
    try {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    } on Object {
      // Headless / unsupported — the native title bar stays.
    }
    await windowManager.setTitle('QCopy');