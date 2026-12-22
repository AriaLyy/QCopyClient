/// Skeleton placeholders of the glass UI (04-UI设计 §4「骨架屏：沿用现有
/// 骨架，底色换玻璃 token」).
///
/// One pulse driver per skeleton ([GlassSkeletonPulse]) rebuilds only the
/// placeholder subtree and animates the block COLOUR. It never animates an
/// `Opacity` widget: an opacity layer per row is an offscreen pass per row
/// per frame, which is exactly the wrong thing to add to a screen that is
/// still loading. Static under reduced-motion.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Base colour of every placeholder block: the glass hairline wash of the
/// theme — 12% ink on light, 13% white on dark. Reads on the solid base and
/// on every aurora preset alike.
Color glassSkeletonBase(BuildContext context) {
  final light = Theme.of(context).brightness == Brightness.light;
  return light ? QCopyGlassColors.hairLight : QCopyGlassColors.hairDark;
}

/// Drives the pulse and hands the current block colour to [builder].
class GlassSkeletonPulse extends StatefulWidget {
  /// Constructs the pulse driver.
  const GlassSkeletonPulse({required this.child, super.key});

  /// Builds the placeholders with the live block colour.
  final Widget Function(BuildContext context, Color ink) child;

  @override
  State<GlassSkeletonPulse> createState() => _GlassSkeletonPulseState();
}

class _GlassSkeletonPulseState extends State<GlassSkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: QCopyMotion.shimmer,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        _pulse.repeat(reverse: true);
      }
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = glassSkeletonBase(context);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => _SkeletonInk(
        // 45% → 100% of the base wash, back and forth.
        ink: base.withValues(alpha: base.a * (0.45 + 0.55 * _pulse.value)),
        child: widget.child(context, base),
      ),
    );
  }
}

/// The live block colour: the enclosing [GlassSkeletonPulse]'s pulsing ink,
/// or the static base wash outside one. For placeholders with their own
/// shape (a hairline, an inset bar) that [GlassSkeletonBlock] cannot draw.
Color glassSkeletonInkOf(BuildContext context) => _SkeletonInk.of(context);

/// The live block colour of the enclosing [GlassSkeletonPulse].
class _SkeletonInk extends InheritedWidget {
  const _SkeletonInk({required this.ink, required super.child});

  final Color ink;

  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkeletonInk>()?.ink ??
      glassSkeletonBase(context);

  @override
  bool updateShouldNotify(_SkeletonInk oldWidget) => oldWidget.ink != ink;
}

/// One rounded placeholder block.
class GlassSkeletonBlock extends StatelessWidget {
  /// Constructs a block sized by [width] (or its parent when null).
  const GlassSkeletonBlock({
    super.key,
    this.width,
    this.height = 12,
    this.radius = QCopyRadius.xs,
  });

  /// Fixed width; null = fill the available main-axis space.
  final double? width;

  /// Fixed height.
  final double height;

  /// Corner radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: _SkeletonInk.of(context),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A block that takes a fraction of the available width.
class GlassSkeletonLine extends StatelessWidget {
  /// Constructs a line of [height] covering [widthFactor] of its parent.
  const GlassSkeletonLine({
    super.key,
    required this.widthFactor,
    this.height = 12,
    this.radius = QCopyRadius.xs,
  });

  /// Fraction of the parent's width (0–1).
  final double widthFactor;

  /// Fixed height.
  final double height;

  /// Corner radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: widthFactor,
      child: GlassSkeletonBlock(height: height, radius: radius),
    );
  }
}
