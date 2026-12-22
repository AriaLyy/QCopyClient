/// One adaptive style layer shared by every surface (style guide §11).
///
/// There is a single UI codebase for phone and desktop. What changes between a
/// 380px popup and a maximised window is *layout*, measured from the width a
/// surface actually gets — never `Platform.isX` branches that fork a screen
/// into two implementations.
///
/// Two inputs resolve every number a widget needs:
///
/// * **family** — the design language of the *surface* (same on every
///   platform): [QCopyStyleFamily.fluent] for surfaces you read and act on
///   (assistant/chat, clip history, file list): compact rows, 6–8px radii,
///   hover wash, accent selection with a 3px leading indicator, rectangular
///   search fields, flyout menus with leading checkmarks.
///   [QCopyStyleFamily.macos] for surfaces you configure (settings, the
///   pairing guide, revoked): inset-grouped cards with hairline strokes,
///   roomy controls, no selection bar.
/// * **width** — supplied by [QCopyStyleScope] and turned into a
///   [QCopyAdaptiveDensity] plus the derived row height, gutter, control
///   height and content measure.
///
/// Only genuinely platform-bound UI lives outside this system — the mobile
/// camera QR scanner and the host tray/hotkey surfaces.
///
/// Widgets call [QCopyStyleProfile.of] once and read numbers; they never
/// compare platforms and never carry a second copy of a screen.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Which design language a surface renders in.
enum QCopyStyleFamily { fluent, macos }

/// Width-driven layout step.
enum QCopyAdaptiveDensity { compact, regular, wide }

/// Below this a surface is a single column with touch-sized controls.
const double kQCopyRegularBreakpoint = 480;

/// At or above this a surface can carry a navigation rail beside its content.
const double kQCopyWideBreakpoint = 640;

/// Resolved style + layout parameters for the current surface.
@immutable
class QCopyStyleProfile extends ThemeExtension<QCopyStyleProfile> {
  /// Constructs a profile.
  const QCopyStyleProfile({
    required this.family,
    required this.width,
    this.shellMode = QCopyShellMode.none,
  });

  /// The surface family this profile belongs to.
  final QCopyStyleFamily family;

  /// Width the surface was laid out at.
  final double width;

  /// Shell mode in force above this surface ([QCopyShellScope]); defaults to
  /// [QCopyShellMode.none] for unscoped/theme-fallback profiles (the
  /// pre-shell behaviour).
  final QCopyShellMode shellMode;

  // -- family constants: shape --------------------------------------------

  /// Row / list-item corner radius.
  double get rowRadius => switch (family) {
        QCopyStyleFamily.fluent => 6,
        QCopyStyleFamily.macos => 8,
      };

  /// Alpha of the hover wash drawn over the accent colour.
  double get rowHoverAlpha => switch (family) {
        QCopyStyleFamily.fluent => 0.05,
        QCopyStyleFamily.macos => 0.06,
      };

  /// Alpha of the accent fill used by selection.
  double get rowSelectedAlpha => switch (family) {
        QCopyStyleFamily.fluent => 0.10,
        QCopyStyleFamily.macos => 0.14,
      };

  /// Leading selection indicator width; macOS has none.
  double get selectionIndicatorWidth => switch (family) {
        QCopyStyleFamily.fluent => 3,
        QCopyStyleFamily.macos => 0,
      };

  /// Card / panel corner radius.
  double get cardRadius => switch (family) {
        QCopyStyleFamily.fluent => 8,
        QCopyStyleFamily.macos => 10,
      };

  /// Alpha of the card hairline stroke.
  double get cardStrokeAlpha => switch (family) {
        QCopyStyleFamily.fluent => 0.06,
        QCopyStyleFamily.macos => 0.12,
      };

  /// Button / input corner radius.
  double get controlRadius => switch (family) {
        QCopyStyleFamily.fluent => 6,
        QCopyStyleFamily.macos => 7,
      };

  /// Flyout corner radius.
  double get menuRadius => switch (family) {
        QCopyStyleFamily.fluent => 8,
        QCopyStyleFamily.macos => 6,
      };

  /// Search field corner radius.
  double get searchRadius => switch (family) {
        QCopyStyleFamily.fluent => 6,
        QCopyStyleFamily.macos => 8,
      };

  /// Chat bubble corner radius.
  double get bubbleRadius => switch (family) {
        QCopyStyleFamily.fluent => 8,
        QCopyStyleFamily.macos => 12,
      };

  /// Font size of section / group headers.
  double get sectionHeaderSize => switch (family) {
        QCopyStyleFamily.fluent => 12,
        QCopyStyleFamily.macos => 11,
      };

  /// Inset of separators inside a grouped card (aligned to the control
  /// column, which is what makes a macOS group read as one list).
  double get listSeparatorInset => switch (family) {
        QCopyStyleFamily.fluent => 16,
        QCopyStyleFamily.macos => 48,
      };

  // -- width-driven metrics ------------------------------------------------

  /// Layout step for the current width.
  QCopyAdaptiveDensity get density {
    if (width >= kQCopyWideBreakpoint) return QCopyAdaptiveDensity.wide;
    if (width >= kQCopyRegularBreakpoint) return QCopyAdaptiveDensity.regular;
    return QCopyAdaptiveDensity.compact;
  }

  /// Whether the persistent shell has mounted a rail beside the content.
  ///
  /// Formerly a width-derived dead token; since scheme E it means "the shell
  /// is present" ([QCopyShellMode.none] means the Navigator is full-window).
  bool get showsRail => shellMode != QCopyShellMode.none;

  /// Rendered width of the shell rail (0 when there is none).
  double get railWidth => switch (shellMode) {
        QCopyShellMode.none => 0,
        QCopyShellMode.mobile => 0,
        QCopyShellMode.iconRail => QCopyShellDimens.railIconWidth,
        QCopyShellMode.tablet => QCopyShellDimens.railTabletWidth,
        QCopyShellMode.desktop => QCopyShellDimens.railDesktopWidth,
        QCopyShellMode.narrowDock => QCopyShellDimens.railDockWidth,
      };

  /// Chat bubble maximum width, derived from the surface width (P0-3 /
  /// AC6–AC7): `min(600, 72%)` on wide surfaces, falling back to the mobile
  /// 280px constant on narrow windows. Replaces the unconditional
  /// `QCopyCompactDimens.bubbleMaxWidth` the bubble layout used to read.
  double get bubbleMaxWidth {
    final relative = width * 0.72;
    if (relative < QCopyCompactDimens.bubbleMaxWidth) {
      // Narrow window / mobile: keep the pre-2026-10 value.
      return QCopyCompactDimens.bubbleMaxWidth;
    }
    // 液态玻璃 B: the B-final chat measure is 640px (kit `.msg`).
    return relative.clamp(0, QCopyGlassDimens.chatBubbleMaxWidth);
  }

  /// List row height — compact where the surface is narrow or touch-driven.
  double get rowHeight => switch ((family, density)) {
        (QCopyStyleFamily.fluent, QCopyAdaptiveDensity.compact) => 40,
        (QCopyStyleFamily.fluent, _) => 44,
        (QCopyStyleFamily.macos, QCopyAdaptiveDensity.compact) => 36,
        (QCopyStyleFamily.macos, QCopyAdaptiveDensity.regular) => 40,
        (QCopyStyleFamily.macos, QCopyAdaptiveDensity.wide) => 44,
      };

  /// Height of standard controls (buttons, fields, menu triggers).
  double get controlHeight => switch (density) {
        QCopyAdaptiveDensity.compact => 40,
        QCopyAdaptiveDensity.regular => switch (family) {
            QCopyStyleFamily.fluent => 32,
            QCopyStyleFamily.macos => 28,
          },
        QCopyAdaptiveDensity.wide => switch (family) {
            QCopyStyleFamily.fluent => 32,
            QCopyStyleFamily.macos => 28,
          },
      };

  /// Height of one menu item — touch targets stay large on compact widths.
  double get menuItemHeight => density == QCopyAdaptiveDensity.compact
      ? 44
      : switch (family) {
          QCopyStyleFamily.fluent => 32,
          QCopyStyleFamily.macos => 24,
        };

  /// Page gutter.
  double get gutter => switch (density) {
        QCopyAdaptiveDensity.compact => 16,
        QCopyAdaptiveDensity.regular => 20,
        QCopyAdaptiveDensity.wide => 24,
      };

  /// Reading measure for a column of cards or a detail pane.
  double get contentMaxWidth => switch (density) {
        QCopyAdaptiveDensity.compact => double.infinity,
        QCopyAdaptiveDensity.regular => 560,
        QCopyAdaptiveDensity.wide => 720,
      };

  /// Window toolbar / command bar height.
  double get toolbarHeight => switch (family) {
        QCopyStyleFamily.fluent => 40,
        QCopyStyleFamily.macos =>
          density == QCopyAdaptiveDensity.compact ? 48 : 52,
      };

  /// Side length of a tappable icon affordance: touch surfaces keep the 48dp
  /// floor, pointer surfaces can go tighter.
  double get touchTarget => density == QCopyAdaptiveDensity.compact ? 48 : 32;

  /// Hover affordances are harmless on touch (the region simply never fires),
  /// so a single widget tree serves both. Kept as a named getter so pages
  /// don't re-derive the intent.
  bool get hasHover => true;

  /// Profile in force. Outside a [QCopyStyleScope] a surface falls back to the
  /// language shared by most of the app ([QCopyStyleFamily.fluent]).
  static QCopyStyleProfile of(BuildContext context) {
    final scoped = QCopyStyleScope.maybeOf(context);
    if (scoped != null) return scoped;
    final fromTheme = Theme.of(context).extension<QCopyStyleProfile>();
    return fromTheme ??
        QCopyStyleProfile(
          family: QCopyStyleFamily.fluent,
          width: MediaQuery.sizeOf(context).width,
        );
  }

  @override
  QCopyStyleProfile copyWith({
    QCopyStyleFamily? family,
    double? width,
    QCopyShellMode? shellMode,
  }) =>
      QCopyStyleProfile(
        family: family ?? this.family,
        width: width ?? this.width,
        shellMode: shellMode ?? this.shellMode,
      );

  @override
  QCopyStyleProfile lerp(
      covariant ThemeExtension<QCopyStyleProfile>? other, double t) {
    // Families are discrete: swap at the midpoint rather than blending radii
    // into a half-Fluent half-macOS hybrid.
    if (other is! QCopyStyleProfile) return this;
    return t < 0.5 ? this : other;
  }
}

/// Declares a surface's family and lets the available width drive its layout.
///
/// Place once at the root of every screen; everything underneath reads
/// [QCopyStyleProfile.of].
class QCopyStyleScope extends StatelessWidget {
  /// Constructs the scope.
  const QCopyStyleScope({
    required this.family,
    required this.child,
    super.key,
  });

  /// Fluent family (chat / list surfaces).
  const QCopyStyleScope.fluent({required this.child, super.key})
      : family = QCopyStyleFamily.fluent;

  /// macOS family (configuration / setup surfaces).
  const QCopyStyleScope.macos({required this.child, super.key})
      : family = QCopyStyleFamily.macos;

  /// The surface family.
  final QCopyStyleFamily family;

  /// Subtree.
  final Widget child;

  /// Profile resolved for the nearest scope, or null when unscoped.
  static QCopyStyleProfile? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedStyle>()?.profile;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        // The shell (when mounted) sits ABOVE the page scope, so its mode
        // flows into every profile resolved below it.
        final shellMode = QCopyShellScope.modeOf(context);
        return _InheritedStyle(
          profile: QCopyStyleProfile(
            family: family,
            width: width,
            shellMode: shellMode,
          ),
          child: child,
        );
      },
    );
  }
}

class _InheritedStyle extends InheritedWidget {
  const _InheritedStyle({required this.profile, required super.child});

  final QCopyStyleProfile profile;

  @override
  bool updateShouldNotify(_InheritedStyle oldWidget) =>
      oldWidget.profile != profile;
}
