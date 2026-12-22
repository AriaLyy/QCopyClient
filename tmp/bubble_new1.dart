    // Tail-side corner is smaller (chat tail); everything else full radius.
    // 液态玻璃 B (B-final kit `.bub`): full radius 20, and the TAIL lives on
    // the BOTTOM corner now (`.msg.in .bub{border-bottom-left-radius:7}` /
    // `.msg.out{border-bottom-right-radius:7}`), not the top.
    final fullRadius = QCopyGlassChat.bubbleRadius;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(fullRadius),
      topRight: Radius.circular(fullRadius),
      bottomLeft:
          Radius.circular(mine ? fullRadius : QCopyGlassChat.bubbleTail),
      bottomRight:
          Radius.circular(mine ? QCopyGlassChat.bubbleTail : fullRadius),
    );
    final onBubble = mine ? Colors.white : scheme.onSurface;
    final metaColor = mine
        ? QCopyGlassChat.bubbleOutMetaLight
        : scheme.onSurfaceVariant;