          Container(
            key: seed == null ? null : Key('bubble_$seed'),
            constraints: BoxConstraints(
              minWidth: QCopyGlassChat.fileBubbleMinWidth,
              maxWidth: style.bubbleMaxWidth,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: QCopyGlassChat.bubblePadX,
              vertical: QCopyGlassChat.bubblePadY,
            ),
            decoration: BoxDecoration(
              // 液态玻璃 B (kit `.filebub`): both directions render the
              // same glass-wash card, radius 18 with the tail corner.
              color: bubbleInFill,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(
                    QCopyGlassChat.fileBubbleRadius),
                topRight: const Radius.circular(
                    QCopyGlassChat.fileBubbleRadius),
                bottomLeft: Radius.circular(
                    mine
                        ? QCopyGlassChat.fileBubbleRadius
                        : QCopyGlassChat.bubbleTail),
                bottomRight: Radius.circular(
                    mine
                        ? QCopyGlassChat.bubbleTail
                        : QCopyGlassChat.fileBubbleRadius),
              ),
              border: Border.all(color: bubbleInBorder),
              boxShadow: [
                BoxShadow(
                  offset: const Offset(0, 1),
                  blurRadius: 2,
                  color: bubbleInShadow,
                ),
              ],
            ),
            child: _FileCardCell(data: data, onAction: _fireAction),
          ),