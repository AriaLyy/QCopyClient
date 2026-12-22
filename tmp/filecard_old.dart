          Container(
            key: seed == null ? null : Key('bubble_$seed'),
            width: style.bubbleMaxWidth,
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: QCopySpacing.space3,
            ),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(style.cardRadius),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: _FileCardCell(data: data, onAction: _fireAction),
          ),