/// T-31 type filter as a dropdown (2026-10 restyle of the chip row): the
/// AppBar filter icon opens a single-select menu — the active type carries
/// a checkmark, and while a non-all filter is active the anchor stays
/// tinted so an invisible-but-narrowing filter is discoverable. AND-stacked
/// with the search; pinned items keep their position under every filter
/// (pinning is a state, not a filter).
///
/// Thin wrapper over the app's single [QCopyFilterMenu] — the shared menu
/// owns the anchor Semantics (button / selected / label = the filter
/// tooltip) and the per-item Semantics; this widget only maps
/// [AssistantFilter] onto its options.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_filter_menu.dart';

/// The type-filter dropdown for [AssistantFilter].
class AssistantFilterDropdown extends StatelessWidget {
  /// Creates the dropdown anchor.
  const AssistantFilterDropdown({
    required this.filter,
    required this.onSelected,
    super.key,
  });

  /// Currently active filter.
  final AssistantFilter filter;

  /// Receives the picked filter (re-picking the active one is the caller's
  /// no-op decision — dropdown semantics, no chip-style toggle).
  final ValueChanged<AssistantFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyFilterMenu<AssistantFilter>(
      // Contract key: tests open the menu through this anchor; the shared
      // menu's PopupMenuButton fills the same rect, so taps land on it.
      key: const Key('assistant_filter_toggle'),
      tooltip: l10n.assistantFilterTooltip,
      selected: filter,
      onSelected: onSelected,
      // AppBar action slot: icon-only anchor (a label would crowd the
      // search / settings actions).
      showLabel: false,
      options: [
        QCopyFilterOption(value: AssistantFilter.all, label: l10n.filterAll),
        QCopyFilterOption(value: AssistantFilter.text, label: l10n.filterText),
        QCopyFilterOption(
            value: AssistantFilter.image, label: l10n.filterImage),
        QCopyFilterOption(value: AssistantFilter.file, label: l10n.filterFile),
        QCopyFilterOption(
            value: AssistantFilter.favorite, label: l10n.filterFavorite),
      ],
    );
  }
}
