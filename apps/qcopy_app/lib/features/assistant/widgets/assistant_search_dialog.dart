/// AppBar search popup (assistant chat redesign): the query field lives in a
/// SmartDialog above the transcript instead of a strip under the AppBar, so
/// the message stream keeps the whole page while a search is in progress.
///
/// Shown through `SmartDialog.show` by the page; dismissal (mask tap, back,
/// or the close button) resets the query there, so an invisible filter can
/// never be left behind.
library;

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_search_bar.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The dialog card: an autofocused search field plus an explicit close.
class AssistantSearchDialog extends StatelessWidget {
  /// Creates the popup body.
  const AssistantSearchDialog({required this.onChanged, super.key});

  /// Receives every keystroke (the notifier debounces).
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius:
          const BorderRadius.vertical(bottom: Radius.circular(QCopyRadius.lg)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            0,
            QCopySpacing.space2,
            QCopySpacing.space2,
            QCopySpacing.space2,
          ),
          child: Row(
            children: [
              Expanded(
                child: AssistantSearchBar(
                  autofocus: true,
                  onChanged: onChanged,
                ),
              ),
              Semantics(
                button: true,
                label: l10n.drawerClose,
                excludeSemantics: true,
                child: IconButton(
                  key: const Key('assistant_search_dialog_close'),
                  tooltip: l10n.drawerClose,
                  icon: const Icon(Icons.close),
                  onPressed: () => SmartDialog.dismiss(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
