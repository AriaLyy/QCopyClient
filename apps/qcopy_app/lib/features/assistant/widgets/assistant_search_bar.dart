/// T-31 search field (UI design §3): debounced local search, clear button.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';

/// Search box feeding the notifier's 200ms debounce.
class AssistantSearchBar extends StatefulWidget {
  /// Creates the search bar.
  const AssistantSearchBar({required this.onChanged, super.key});

  /// Receives every keystroke (the notifier debounces).
  final ValueChanged<String> onChanged;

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
        key: const Key('assistant_search_field'),
        controller: _controller,
        hintText: l10n.searchHint,
        onChanged: widget.onChanged,
        clearTooltip: l10n.searchClear,
      ),
    );
  }
}
