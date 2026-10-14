/// T-31 type filter as a dropdown (2026-10 restyle of the chip row): the
/// AppBar filter icon opens a single-select menu — the active type carries
/// a checkmark, and while a non-all filter is active the anchor icon stays
/// tinted so an invisible-but-narrowing filter is discoverable. AND-stacked
/// with the search; pinned items keep their position under every filter
/// (pinning is a state, not a filter).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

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
    final theme = Theme.of(context);
    final active = filter != AssistantFilter.all;
    return Semantics(
      button: true,
      selected: active,
      label: l10n.assistantFilterTooltip,
      excludeSemantics: true,
      child: PopupMenuButton<AssistantFilter>(
        key: const Key('assistant_filter_toggle'),
        tooltip: l10n.assistantFilterTooltip,
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 160),
        icon: Icon(
          Icons.filter_list,
          color: active ? theme.colorScheme.primary : null,
        ),
        itemBuilder: (context) => [
          _item(context, AssistantFilter.all, l10n.filterAll),
          _item(context, AssistantFilter.text, l10n.filterText),
          _item(context, AssistantFilter.image, l10n.filterImage),
          _item(context, AssistantFilter.file, l10n.filterFile),
        ],
        onSelected: onSelected,
      ),
    );
  }

  PopupMenuItem<AssistantFilter> _item(
    BuildContext context,
    AssistantFilter value,
    String label,
  ) {
    final theme = Theme.of(context);
    final selected = filter == value;
    return PopupMenuItem<AssistantFilter>(
      value: value,
      height: QCopyCompactDimens.touchTargetMin,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Row(
          children: [
            SizedBox(
              width: QCopyCompactDimens.thumbSize / 3,
              child: selected
                  ? Icon(
                      Icons.check,
                      size: 18,
                      color: theme.colorScheme.primary,
                    )
                  : null,
            ),
            const SizedBox(width: QCopySpacing.space2),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: QCopyTypographyCompact.bodySm,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
