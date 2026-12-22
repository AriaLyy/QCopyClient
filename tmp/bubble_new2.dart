        decoration: BoxDecoration(
          // 液态玻璃 B (B-final kit `.msg.in .bub` / `.msg.out .bub`):
          // incoming = the translucent glass wash with a white hairline;
          // outgoing = the brand gradient (#3B76F6 → #2563EB) with the
          // brand glow. No hardcoded hex — the colours are glass tokens.
          gradient: mine
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    QCopyGlassChat.bubbleOutTopLight,
                    QCopyGlassChat.bubbleOutBottomLight,
                  ],
                )
              : null,
          color: mine ? null : bubbleInFill,
          borderRadius: radius,
          border: mine
              ? null
              : Border.all(color: bubbleInBorder),
          boxShadow: mine
              ? [
                  BoxShadow(
                    offset: const Offset(0, 8),
                    blurRadius: 18,
                    spreadRadius: -8,
                    color: bubbleOutShadow,
                  ),
                ]
              : [
                  BoxShadow(
                    offset: const Offset(0, 1),
                    blurRadius: 2,
                    color: bubbleInShadow,
                  ),
                ],
        ),