    // Tail-side corner is smaller (chat tail); everything else full radius.
    final fullRadius = style.bubbleRadius;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(mine ? fullRadius : QCopyRadius.xs),
      topRight: Radius.circular(mine ? QCopyRadius.xs : fullRadius),
      bottomLeft: Radius.circular(fullRadius),
      bottomRight: Radius.circular(fullRadius),
    );
    final onBubble = mine ? scheme.onPrimaryContainer : scheme.onSurface;
    final metaColor = mine
        ? scheme.onPrimaryContainer.withValues(alpha: QCopyAlpha.accentMuted)
        : scheme.onSurfaceVariant;