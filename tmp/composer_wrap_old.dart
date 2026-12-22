    return SafeArea(
      top: false,
      child: Padding(
        // Bottom breathing room: on desktop the SafeArea inset is 0, so the
        // bar would otherwise sit flush against the window edge.
        padding: const EdgeInsets.fromLTRB(
          QCopySpacing.space3,
          0,
          QCopySpacing.space3,
          QCopySpacing.space4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _draftHint(context, l10n),
            if (phoneComposer)
              _phoneComposerRow(context, l10n, offline)
            else
              _uploadBarRow(context, l10n, offline),
          ],
        ),
      ),
    );