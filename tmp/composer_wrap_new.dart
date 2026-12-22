    return SafeArea(
      top: false,
      child: Padding(
        // 液态玻璃 B (vB sheet fix): the composer capsule hugs the pane's
        // left/right/bottom edges with the 12px inset (the float shell's
        // 88px dock offset does not apply inside the sheet).
        padding: EdgeInsets.fromLTRB(
          phoneComposer
              ? QCopySpacing.space3
              : QCopyGlassDimens.composerInset,
          0,
          phoneComposer
              ? QCopySpacing.space3
              : QCopyGlassDimens.composerInset,
          phoneComposer
              ? QCopySpacing.space4
              : QCopyGlassDimens.composerInset,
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