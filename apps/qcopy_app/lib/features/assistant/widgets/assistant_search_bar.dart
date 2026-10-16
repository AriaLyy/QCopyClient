/// T-31 search field (UI design §3): debounced local search, clear button.
///
/// A thin wrapper over the app's single [QCopySearchField] implementation —
/// the shared field draws the shape (radius, control height, affixes) from
/// the [QCopyStyleProfile] in force; this widget only owns the controller
/// and forwards the keystrokes to the notifier's 200ms debounce.
///
/// Hosted by [AssistantSearchDialog] (chat redesign), where it takes focus
/// immediately via [autofocus].
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';

/// Search box feeding the notifier's 200ms debounce.
class AssistantSearchBar extends StatefulWidget {
  /// Creates the search bar.
  const AssistantSearchBar({
    required this.onChanged,
    this.autofocus = false,
    super.key,
  });

  /// Receives every keystroke (the notifier debounces).
  final ValueChanged<String> onChanged;

  /// Grabs keyboard focus on mount (the popup variant).
  final bool autofocus;

  @override
  State<AssistantSearchBar> createState() => _AssistantSearchBarState();
}

class _AssistantSearchBarState extends State<AssistantSearchBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space4),
      child: QCopySearchField(
        // Contract key: tests locate the field (and `enterText` through it)
        // on this node — the shared field's EditableText is its descendant.
        key: const Key('assistant_search_field'),
        controller: _controller,
        hintText: l10n.searchHint,
        autofocus: widget.autofocus,
        onChanged: widget.onChanged,
        // PRD §5: labelled clear affordance (icon-only button).
        clearTooltip: l10n.searchClear,
      ),
    );
  }
}
