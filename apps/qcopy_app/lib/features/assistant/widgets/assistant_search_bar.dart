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

/// A controller holding [text] with the caret at its end: the field of a
/// reopened search panel starts on the query in force and typing continues
/// after it.
TextEditingController searchFieldController(String text) {
  // This fork's TextEditingController takes no `selection` in its
  // constructor (upstream 3.41.10-ohos: `TextEditingController({String? text})`).
  final controller = TextEditingController(text: text);
  controller.selection = TextSelection.collapsed(offset: text.length);
  return controller;
}

/// Search box feeding the notifier's 200ms debounce.
class AssistantSearchBar extends StatefulWidget {
  /// Creates the search bar.
  ///
  /// [initialQuery] is read once, on mount (the popup is rebuilt for every
  /// opening, never re-queried in place).
  const AssistantSearchBar({
    required this.onChanged,
    this.autofocus = false,
    this.initialQuery = '',
    super.key,
  });

  /// Receives every keystroke (the notifier debounces).
  final ValueChanged<String> onChanged;

  /// Grabs keyboard focus on mount (the popup variant).
  final bool autofocus;

  /// The text the field opens on (empty = a fresh search).
  final String initialQuery;

  @override
  State<AssistantSearchBar> createState() => _AssistantSearchBarState();
}

class _AssistantSearchBarState extends State<AssistantSearchBar> {
  late final TextEditingController _controller =
      searchFieldController(widget.initialQuery);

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
