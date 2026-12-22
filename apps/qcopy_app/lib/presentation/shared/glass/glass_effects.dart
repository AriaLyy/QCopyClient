/// Selection droplet (液滴) + scroll fade — the two shared glass behaviours
/// from 03-设计规范 §8/§9.
///
/// The droplet is a PURE VISUAL layer (AS-6): selection semantics, keyboard
/// navigation and screen-reader states stay with the rows themselves. The
/// parent provides the target rect (measured via its own keys) in its local
/// coordinates; the droplet animates there with the spec curve. No target =
/// invisible (pairing / revoked surfaces clear the rail).
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The selection droplet. Place inside the same Stack that hosts the rows.
class GlassDroplet extends StatelessWidget {
  /// Constructs the droplet.
  const GlassDroplet({
    required this.target,
    super.key,
    this.radius = 10,
  });

  /// Target rect in the parent Stack's coordinates; null hides the droplet.
  final Rect? target;

  /// Corner radius (default the sidebar row radius).
  final double radius;

  @override
  Widget build(BuildContext context) {
    final box = target;
    if (box == null) return const SizedBox.shrink();
    return AnimatedPositioned(
      key: const Key('glass_droplet'),
      duration: QCopyGlassMotion.dropletMove,
      curve: QCopyGlassMotion.droplet,
      left: box.left,
      top: box.top,
      width: box.width,
      height: box.height,
      child: GlassDropletFill(radius: radius),
    );
  }
}

/// The droplet's paint (kit `.sel`: `--sel-bg` + `--sel-shadow`) on its own
/// — for the selection surfaces that position the droplet themselves and
/// therefore cannot host an [AnimatedPositioned] (FR-8: navigation, tab bar,
/// segmented controls and chips all wear this one material).
class GlassDropletFill extends StatelessWidget {
  /// Constructs the fill.
  const GlassDropletFill({required this.radius, super.key});

  /// Corner radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: light
            ? QCopyGlassColors.dropletLight
            : QCopyGlassColors.dropletDark,
        boxShadow: [
          BoxShadow(
            offset: const Offset(0, 1),
            blurRadius: 3,
            color: theme.colorScheme.shadow.withValues(alpha: 0.14),
          ),
          BoxShadow(
            offset: const Offset(0, 1),
            blurRadius: 0,
            spreadRadius: 0,
            color: light ? Colors.white : Colors.white.withValues(alpha: 0.28),
          ),
        ],
      ),
    );
  }
}

/// Scroll edge fade (kit `--glass-shadow` 遮罩段 + 03 §8.2): content fades
/// out as it approaches a glass edge so the rim band never shows smeared
/// text. Direction-controlled; zero-cost when nothing needs fading.
///
/// [floor] keeps the band short of fully transparent (kit `.frame.mobile
/// .chat{mask-image:linear-gradient(180deg,#000 calc(100% - 178px),
/// rgba(0,0,0,.2) calc(100% - 126px))}` — content under the phone composer
/// and tab bar dims to 20%, it does not vanish).
class GlassScrollFade extends StatelessWidget {
  /// Top fade band (scrolling under a glass title bar).
  const GlassScrollFade.top({
    required this.child,
    super.key,
    this.near = QCopyGlassDimens.fadeNear,
    this.far = QCopyGlassDimens.fadeFar,
    this.floor = 0,
  })  : _top = true,
        _bottom = false;

  /// Bottom fade band (scrolling under the composer / dock).
  const GlassScrollFade.bottom({
    required this.child,
    super.key,
    this.near = QCopyGlassDimens.fadeNear,
    this.far = QCopyGlassDimens.fadeFar,
    this.floor = 0,
  })  : _top = false,
        _bottom = true;

  /// Both edges (chat stream under the sheet's own rim).
  const GlassScrollFade.both({
    required this.child,
    super.key,
    this.near = QCopyGlassDimens.fadeNear,
    this.far = QCopyGlassDimens.fadeFar,
    this.floor = 0,
  })  : _top = true,
        _bottom = true;

  /// Content.
  final Widget child;

  /// Distance from the edge where the band reaches [floor].
  final double near;

  /// Fade start distance.
  final double far;

  /// Minimum opacity inside the band (0 = fully transparent).
  final double floor;

  final bool _top;
  final bool _bottom;

  @override
  Widget build(BuildContext context) {
    if (!_top && !_bottom) return child;
    return ShaderMask(
      shaderCallback: (bounds) {
        final h = bounds.height;
        final colors = <Color>[];
        final stops = <double>[];
        final dimmed = Color.fromRGBO(0, 0, 0, floor.clamp(0.0, 1.0));
        if (_top) {
          colors
            ..add(dimmed)
            ..add(dimmed)
            ..add(const Color(0xFFFFFFFF));
          stops
            ..add(0)
            ..add((near / h).clamp(0.0, 1.0))
            ..add((far / h).clamp(0.0, 1.0));
        }
        if (_bottom) {
          colors
            ..add(const Color(0xFFFFFFFF))
            ..add(const Color(0xFFFFFFFF))
            ..add(dimmed)
            ..add(dimmed);
          stops
            ..add(_top ? ((h - far) / h).clamp(0.0, 1.0) : 0.0)
            ..add(((h - far) / h).clamp(0.0, 1.0))
            ..add(((h - near) / h).clamp(0.0, 1.0))
            ..add(1);
        }
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: stops,
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }
}

/// A keyboard-hint chip (kit `kbd`): 20px-tall mono key cap.
class GlassKeyHint extends StatelessWidget {
  /// One key cap.
  const GlassKeyHint(this.label, {super.key}) : _join = null;

  /// A joined combo (`Ctrl` + `F`).
  const GlassKeyHint.combo(List<String> keys, {super.key})
      : label = null,
        _join = keys;

  final String? label;
  final List<String>? _join;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    final style = theme.textTheme.labelSmall?.copyWith(
      fontSize: 10.5,
      height: 1,
      fontFamily: QCopyTypography.monoFontFamily,
      fontWeight: FontWeight.w500,
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget cap(String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color:
                light ? QCopyGlassColors.washLight : QCopyGlassColors.washDark,
            border: Border.all(
              color: light
                  ? QCopyGlassColors.hairLight
                  : QCopyGlassColors.hairDark,
            ),
          ),
          child: Text(text, style: style),
        );
    final keys = _join ?? [label ?? ''];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < keys.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          cap(keys[i]),
        ],
      ],
    );
  }
}
