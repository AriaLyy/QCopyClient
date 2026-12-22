  /// The persistent upload bar (P0-7, desktop / tablet), 液态玻璃 B restyle:
  /// the B-final composer capsule — a 56px glass bar (radius 28) holding
  /// [round "+" picker][transparent field][status dot][brand send circle]
  /// (kit `.composer.desk`). The input keys / semantics labels are the same
  /// contract as before; only the chrome is glass.
  Widget _uploadBarRow(
    BuildContext context,
    AppLocalizations l10n,
    bool offline,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final round = QCopyGlassDimens.composerRoundButton;

    Widget roundGhost({
      required String tooltip,
      required String testKey,
      required VoidCallback? onTap,
      required IconData icon,
    }) {
      return Semantics(
        button: true,
        label: tooltip,
        child: Material(
          key: Key(testKey),
          color: isLight
              ? QCopyGlassColors.wash2Light
              : QCopyGlassColors.wash2Dark,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            hoverColor:
                isLight ? QCopyGlassColors.hoverLight : QCopyGlassColors.hoverDark,
            onTap: onTap,
            child: SizedBox(
              width: round,
              height: round,
              child: Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }

    return GlassBar(
      radius: QCopyGlassDimens.composerRadius,
      child: SizedBox(
        height: QCopyGlassDimens.composerHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              roundGhost(
                tooltip: l10n.uploadBarFile,
                testKey: 'assistant_upload_file_button',
                onTap: _pickAndSend,
                icon: Icons.add,
              ),
              Expanded(
                child: TextField(
                  key: const Key('assistant_input_field'),
                  controller: _controller,
                  onSubmitted: (_) => _submit(),
                  style: const TextStyle(
                      fontSize: QCopyTypographyCompact.bodyMd),
                  decoration: InputDecoration(
                    hintText: l10n.uploadBarHint,
                    isDense: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: offline
                        ? QCopyTheme.statusColor(
                            ConnectionStatusColor.offline, theme.brightness)
                        : QCopyTheme.statusColor(
                            ConnectionStatusColor.online, theme.brightness),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => Semantics(
                  button: true,
                  label: offline ? l10n.inputSendQueued : l10n.uploadBarAction,
                  child: Material(
                    key: const Key('assistant_upload_button'),
                    color: scheme.primary,
                    shape: const CircleBorder(),
                    elevation: 0,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _hasSomethingToSend ? _submit : null,
                      child: SizedBox(
                        width: round,
                        height: round,
                        child: Icon(
                          Icons.arrow_upward,
                          size: 18,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }