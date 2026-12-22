    final onBubble = mine ? Colors.white : scheme.onSurface;
    final metaColor = mine
        ? QCopyGlassChat.bubbleOutMetaLight
        : scheme.onSurfaceVariant;
    // 液态玻璃 B bubble material (kit `--bubble-in` / `--bubble-in-sh` and
    // the out-bubble glow), resolved per brightness.
    final isLight = theme.brightness == Brightness.light;
    final bubbleInFill = isLight
        ? QCopyGlassColors.bubbleInLight
        : QCopyGlassColors.bubbleInDark;
    final bubbleInBorder = isLight
        ? QCopyGlassChat.bubbleInBorderLight
        : QCopyGlassChat.bubbleInBorderDark;
    final bubbleInShadow = isLight
        ? QCopyGlassChat.bubbleInShadowLight
        : QCopyGlassChat.bubbleInShadowDark;
    final bubbleOutShadow = QCopyGlassChat.bubbleOutShadowLight;