/// Shared clip context menu (P0-6 / AC17–AC19).
///
/// One renderer for the action set extracted into [clipItemActionsFor]:
///
///   * pointer-driven desktop host → `showMenu` at the given (cursor)
///     position, with a shortcut column;
///   * touch host (Android / tablet) → `showModalBottomSheet` + a trailing
///     取消 entry.
///
/// The desktop/sheet split rides [isDesktopHostProvider] (pointer vs touch
/// semantics), deliberately decoupled from the width breakpoints. Esc / scrim
/// tap dismiss without executing anything (null selection).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Opens the shared clip menu for [item] and executes the picked action.
///
/// [position] is the cursor position (right-click) on desktop hosts; when
/// null the menu opens centered in the overlay.
Future<void> showClipItemMenu(
  BuildContext context,
  WidgetRef ref, {
  required RecentItem item,
  required ClipItemActionHandlers handlers,
  Offset? position,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final actions = clipItemActionsFor(
    item.type,
    canShareNearby: ref.read(nearbyShareProvider) != null,
    pinned: item.pinned,
  );

  final ClipItemAction? selected;
  if (ref.read(isDesktopHostProvider)) {
    selected = await _showDesktopMenu(context, l10n, actions, position, item);
  } else {
    selected = await _showBottomSheet(context, l10n, actions, item);
  }
  await _execute(selected, item, handlers);
}

Future<ClipItemAction?> _showDesktopMenu(
  BuildContext context,
  AppLocalizations l10n,
  List<ClipItemAction> actions,
  Offset? position,
  RecentItem item,
) {
  final overlay =
      Overlay.of(context).context.findRenderObject() as RenderBox?;
  final box = position ??
      (overlay == null
          ? Offset.zero
          : Offset(overlay.size.width / 2, overlay.size.height / 2));
  return showMenu<ClipItemAction>(
    context: context,
    position: RelativeRect.fromLTRB(box.dx, box.dy, box.dx + 1, box.dy + 1),
    items: [
      for (final action in actions)
        PopupMenuItem<ClipItemAction>(
          value: action,
          height: QCopyStyleProfile.of(context).menuItemHeight,
          child: _MenuRow(action: action, label: _label(l10n, action, item)),
        ),
    ],
  );
}

Future<ClipItemAction?> _showBottomSheet(
  BuildContext context,
  AppLocalizations l10n,
  List<ClipItemAction> actions,
  RecentItem item,
) {
  return showModalBottomSheet<ClipItemAction>(
    context: context,
    showDragHandle: true,
    // A file clip carries five tiles, which overflows the sheet's 9/16
    // height cap on a short screen — let it scroll instead.
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final action in actions)
              ListTile(
                leading: Icon(_icon(action, item)),
                title: Text(_label(l10n, action, item)),
                onTap: () => Navigator.of(sheetContext).pop(action),
              ),
            ListTile(
              leading: const Icon(Icons.close),
              title: Text(l10n.menuCancel),
              onTap: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _execute(
  ClipItemAction? action,
  RecentItem item,
  ClipItemActionHandlers handlers,
) async {
  switch (action) {
    case ClipItemAction.open:
      await handlers.onOpen(item);
    case ClipItemAction.shareNearby:
      await handlers.onShareNearby(item);
    case ClipItemAction.download:
      await handlers.onDownload(item);
    case ClipItemAction.togglePin:
      await handlers.onTogglePin(item);
    case ClipItemAction.copyText:
      await handlers.onCopyText(item);
    case ClipItemAction.delete:
      await handlers.onDelete(item);
    case null:
      // Dismissed (Esc / scrim tap / 取消) — nothing executes.
      return;
  }
}

String _label(AppLocalizations l10n, ClipItemAction action, RecentItem item) =>
    switch (action) {
      ClipItemAction.open => l10n.fileListButtonOpen,
      ClipItemAction.shareNearby => l10n.itemShareAction,
      ClipItemAction.download => l10n.itemFileDownload,
      ClipItemAction.togglePin =>
        item.pinned ? l10n.itemUnpinAction : l10n.itemPinAction,
      ClipItemAction.copyText => l10n.itemCopyAction,
      ClipItemAction.delete => l10n.itemDeleteAction,
    };

IconData _icon(ClipItemAction action, RecentItem item) => switch (action) {
      ClipItemAction.open => Icons.open_in_new,
      ClipItemAction.shareNearby => Icons.ios_share,
      ClipItemAction.download => Icons.download,
      ClipItemAction.togglePin =>
        item.pinned ? Icons.push_pin : Icons.push_pin_outlined,
      ClipItemAction.copyText => Icons.content_copy,
      ClipItemAction.delete => Icons.delete_outline,
    };

/// The shortcut column of the desktop menu (null → no trailing text).
String? _shortcutFor(AppLocalizations l10n, ClipItemAction action) =>
    switch (action) {
      ClipItemAction.open => l10n.contextMenuShortcutOpen,
      ClipItemAction.download => l10n.contextMenuShortcutDownload,
      ClipItemAction.togglePin => l10n.contextMenuShortcutPin,
      ClipItemAction.delete => l10n.contextMenuShortcutDelete,
      ClipItemAction.shareNearby ||
      ClipItemAction.copyText =>
        null,
    };

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.action, required this.label});

  final ClipItemAction action;
  final String label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final shortcut = _shortcutFor(l10n, action);
    return Row(
      children: [
        Expanded(child: Text(label)),
        if (shortcut != null)
          Text(
            shortcut,
            style: theme.textTheme.labelSmall?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
