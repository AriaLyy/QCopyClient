/// T-31 filter chips (UI design §4): five single-select chips, AND-stacked
/// with the search query; the PIN chip carries the live pinned count.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_state.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// The chip row for [AssistantFilter].
class AssistantFilterChips extends StatelessWidget {
  /// Creates the chip row.
  const AssistantFilterChips({
    required this.filter,
    required this.pinnedCount,
    required this.onSelected,
    super.key,
  });

  /// Currently active filter.
  final AssistantFilter filter;

  /// Live pinned count badge (M-F09 AC2).
  final int pinnedCount;

  /// Receives the tapped chip (the notifier toggles to All on re-tap).
  final ValueChanged<AssistantFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      height: QCopyMobileDimens.chipHeight + QCopySpacing.space2,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding:
            const EdgeInsets.symmetric(horizontal: QCopySpacing.space4),
        children: [
          _chip(context, AssistantFilter.all, l10n.filterAll),
          _chip(context, AssistantFilter.pinned, l10n.filterPinned(pinnedCount)),
          _chip(context, AssistantFilter.text, l10n.filterText),
          _chip(context, AssistantFilter.image, l10n.filterImage),
          _chip(context, AssistantFilter.file, l10n.filterFile),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, AssistantFilter value, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: QCopySpacing.space2),
      child: FilterChip(
        label: Text(label),
        selected: filter == value,
        onSelected: (_) => onSelected(value),
      ),
    );
  }
}
