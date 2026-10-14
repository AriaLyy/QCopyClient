/// T-31 search field (UI design §3): debounced local search, clear button.
///
/// Hosted by [AssistantSearchDialog] (chat redesign), where it takes focus
/// immediately via [autofocus].
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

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
      child: TextField(
        key: const Key('assistant_search_field'),
        controller: _controller,
        autofocus: widget.autofocus,
        onChanged: widget.onChanged,
        style: const TextStyle(fontSize: QCopyTypographyCompact.bodyMd),
        decoration: InputDecoration(
          hintText: l10n.searchHint,
          prefixIcon: const Icon(Icons.search),
          prefixIconColor: Theme.of(context).colorScheme.onSurfaceVariant,
          isDense: true,
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(QCopyRadius.sm)),
          ),
          // Clear affordance appears only with text present.
          suffixIcon: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => _controller.text.isEmpty
                ? const SizedBox.shrink()
                : Semantics(
                    // PRD §5: explicit label for the icon-only clear button.
                    button: true,
                    label: l10n.searchClear,
                    child: IconButton(
                      tooltip: l10n.searchClear,
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _controller.clear();
                        widget.onChanged('');
                      },
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
