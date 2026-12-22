  /// The persistent upload bar (P0-7, desktop / tablet): text field + the
  /// 「文件」"+" picker + the「上传」primary button (2026-11 user-report fix:
  /// the picker moved to the RIGHT of the input — [输入域][+][上传] — and
  /// re-iconed as "+"; its a11y key/tooltip are unchanged).
  Widget _uploadBarRow(
    BuildContext context,
    AppLocalizations l10n,
    bool offline,
  ) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('assistant_input_field'),
            controller: _controller,
            onSubmitted: (_) => _submit(),
            style:
                const TextStyle(fontSize: QCopyTypographyCompact.bodyMd),
            decoration: InputDecoration(
              hintText: l10n.uploadBarHint,
              isDense: true,
              border: const OutlineInputBorder(
                borderRadius:
                    BorderRadius.all(Radius.circular(QCopyRadius.sm)),
              ),
            ),
          ),
        ),
        const SizedBox(width: QCopySpacing.space2),
        // 常驻「文件」picker (P0-7): the desktop/tablet attach entry, now on
        // the right of the input (left of 上传) with the "+" glyph. The key
        // and the label (l10n.uploadBarFile) are the a11y contract — kept.
        // PRD §5: explicit labelled buttons (icon-only affordances) — the
        // explicit Semantics label mirrors the phone branch's "+" entry.
        Semantics(
          button: true,
          label: l10n.uploadBarFile,
          child: IconButton(
            key: const Key('assistant_upload_file_button'),
            tooltip: l10n.uploadBarFile,
            icon: const Icon(Icons.add),
            onPressed: _pickAndSend,
          ),
        ),
        const SizedBox(width: QCopySpacing.space2),
        // Primary「上传」button: text uploads to the hub; offline it
        // queues (the label follows the connection state). The visible
        // label IS the semantics label (no wrapper — a duplicated label
        // would announce twice).
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => FilledButton(
            key: const Key('assistant_upload_button'),
            onPressed: _hasSomethingToSend ? _submit : null,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(
              offline ? l10n.inputSendQueued : l10n.uploadBarAction,
            ),
          ),
        ),
      ],
    );
  }