/// Overlay-tier glass menu (液态玻璃 B 右键菜单 / 下拉浮层).
///
/// A real `BackdropFilter` popup route — the generic `PopupMenuButton`
/// flyouts approximate the recipe through `popupMenuTheme`, but the
/// cursor-driven context menu (and any caller that wants the true frost)
/// comes through here: overlay tint + deep blur + rim, positioned at the
/// anchor or the cursor, dismissed by any outside tap / Esc.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';

/// One row of a glass menu.
class GlassMenuItem<T> {
  /// Builds a row. [value] is popped back to the caller on tap.
  const GlassMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.checked = false,
    this.trailing,
  });

  /// The value reported back through [showGlassMenu].
  final T value;

  /// Visible label.
  final String label;

  /// Optional leading glyph.
  final IconData? icon;

  /// Leading checkmark (single-select menus).
  final bool checked;

  /// Trailing shortcut hint (context menus).
  final String? trailing;
}

/// Estimated flyout width for edge clamping before the first layout.
///
/// Public so the drive E2E computes the placement contract from the SAME
/// number instead of hand-mirroring it (PR #203 评审: 常量漂移防护).
const double kGlassMenuEstimatedWidth = 220;

/// Opens the glass menu and pops with the picked value (null = dismissed).
///
/// Give [anchorRect] (global, the anchor button's box) to open under it, or
/// [position] (global, the cursor) for context menus — one of the two.
Future<T?> showGlassMenu<T>({
  required BuildContext context,
  required List<GlassMenuItem<T>> items,
  Rect? anchorRect,
  Offset? position,
}) {
  assert(anchorRect != null || position != null);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: QCopyMotion.fast,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final style = QCopyStyleProfile.of(dialogContext);

      // Placement: under the anchor (or at the cursor), clamped inside the
      // viewport with an estimated size until the menu measures itself.
      //
      // Geometry runs in the ROUTE OVERLAY's local space (2026-12-29 fix):
      // the desktop glass shell nests the app navigator inside the sheet's
      // content pane, so that overlay's origin sits at (rail width, title
      // bar) in window coordinates — feeding raw global coords to the
      // Positioned below drifted every flyout by exactly that offset (右键
      // 菜单偏离光标). Convert, and clamp against the overlay's own size
      // (the visible pane), not the raw window.
      final windowOrigin = anchorRect != null
          ? Offset(anchorRect.left, anchorRect.bottom + 4)
          : position!;
      final overlayBox =
          Overlay.of(dialogContext).context.findRenderObject() as RenderBox?;
      final RenderBox? box =
          (overlayBox != null && overlayBox.hasSize) ? overlayBox : null;
      final local = box?.globalToLocal(windowOrigin) ?? windowOrigin;
      final Size viewportSize;
      if (box != null) {
        viewportSize = box.size;
      } else {
        final view = View.of(dialogContext);
        viewportSize = Size(
          view.physicalSize.width / view.devicePixelRatio,
          view.physicalSize.height / view.devicePixelRatio,
        );
      }

      var left = local.dx;
      var top = local.dy;
      if (left + kGlassMenuEstimatedWidth > viewportSize.width - 8) {
        left = viewportSize.width - kGlassMenuEstimatedWidth - 8;
      }
      if (left < 8) left = 8;
      if (top + items.length * style.menuItemHeight + 16 >
          viewportSize.height - 8) {
        top = viewportSize.height - items.length * style.menuItemHeight - 24;
      }
      if (top < 8) top = 8;

      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: GlassPopup(
                radius: style.menuRadius,
                child: IntrinsicWidth(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in items)
                        _GlassMenuRow<T>(
                          item: item,
                          itemHeight: style.menuItemHeight,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _GlassMenuRow<T> extends StatefulWidget {
  const _GlassMenuRow({required this.item, required this.itemHeight});

  final GlassMenuItem<T> item;
  final double itemHeight;

  @override
  State<_GlassMenuRow<T>> createState() => _GlassMenuRowState<T>();
}

class _GlassMenuRowState<T> extends State<_GlassMenuRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final item = widget.item;
    // 液态玻璃 B: hover is the glass hover wash (kit `--hover`).
    final hoverFill = brightness == Brightness.light
        ? QCopyGlassColors.hoverLight
        : QCopyGlassColors.hoverDark;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: item.checked,
        label: item.label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).pop(item.value),
          child: Container(
            height: widget.itemHeight,
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
            ),
            color: _hovered ? hoverFill : Colors.transparent,
            child: Row(
              children: [
                SizedBox(
                  width: QCopyIconSize.md,
                  child: item.checked
                      ? Icon(Icons.check,
                          size: QCopyIconSize.sm,
                          color: theme.colorScheme.primary)
                      : null,
                ),
                if (item.icon != null) ...[
                  SizedBox(width: item.checked ? QCopySpacing.space2 : 0),
                  Icon(item.icon,
                      size: QCopyIconSize.sm,
                      color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: QCopySpacing.space2),
                ],
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: item.checked ? FontWeight.w600 : null,
                    ),
                  ),
                ),
                if (item.trailing != null) ...[
                  const SizedBox(width: QCopySpacing.space3),
                  Text(
                    item.trailing!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: QCopyTypography.monoFontFamily,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
