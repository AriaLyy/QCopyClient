/// Animated art for the four onboarding pages (方案A「三幕滑动」).
///
/// Each scene renders a fixed design canvas inside a [FittedBox], so one
/// coordinate space serves the 390 phone, the 768 tablet and the 1180
/// desktop window alike — the same trick the preview HTML used.
///
/// Motion budget: every scene owns short repeating controllers. When the
/// platform asks for reduced motion (`animate: false`) the controller is
/// parked on a representative frame instead of repeating.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Page 1 — a clip flies from the desktop to this device.
class SyncScene extends StatefulWidget {
  const SyncScene({super.key, required this.animate});

  final bool animate;

  @override
  State<SyncScene> createState() => _SyncSceneState();
}

class _SyncSceneState extends State<SyncScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  // The fly loop from the preview mock: enter by the left card, arc over,
  // land on the right card, fade.
  late final Animation<double> _flyX = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(-96.0), weight: 0.01),
    TweenSequenceItem(
      tween: Tween(begin: -96.0, end: -70.0)
          .chain(CurveTween(curve: QCopyMotion.easeOut)),
      weight: 0.13,
    ),
    TweenSequenceItem(
      tween: Tween(begin: -70.0, end: 0.0)
          .chain(CurveTween(curve: QCopyMotion.easeInOut)),
      weight: 0.44,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.0, end: 70.0)
          .chain(CurveTween(curve: QCopyMotion.easeInOut)),
      weight: 0.22,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 70.0, end: 96.0)
          .chain(CurveTween(curve: QCopyMotion.easeOut)),
      weight: 0.12,
    ),
    TweenSequenceItem(tween: ConstantTween(96.0), weight: 0.08),
  ]).animate(_c);

  late final Animation<double> _flyOpacity = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 0.06),
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 0.08),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 0.66),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 0.12),
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 0.08),
  ]).animate(_c);

  // A light streak under the flying bubble.
  late final Animation<double> _spark = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 0.18),
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 0.9), weight: 0.22),
    TweenSequenceItem(tween: Tween(begin: 0.9, end: 0.35), weight: 0.3),
    TweenSequenceItem(tween: Tween(begin: 0.35, end: 0.0), weight: 0.3),
  ]).animate(_c);

  // "已同步 0.2s" appears when the clip lands.
  late final Animation<double> _landed = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 0.72),
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 0.08),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 0.14),
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 0.06),
  ]).animate(_c);

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _c.repeat();
    } else {
      _c.value = 0.62;
    }
  }

  @override
  void didUpdateWidget(covariant SyncScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate == widget.animate) return;
    if (widget.animate) {
      _c.repeat();
    } else {
      _c.stop();
      _c.value = 0.62;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return FittedBox(
      child: SizedBox(
        width: 330,
        height: 270,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 60,
              child: _DeviceCard(
                label: l10n.onboardingSceneDesktop,
                sample: l10n.onboardingSampleClip,
                highlight: true,
              ),
            ),
            Positioned(
              right: 0,
              top: 60,
              child: _DeviceCard(
                label: l10n.onboardingSceneThis,
                sample: l10n.onboardingSampleClip,
                incoming: true,
              ),
            ),
            Positioned(
              left: 105,
              top: 52,
              width: 120,
              height: 2,
              child: AnimatedBuilder(
                animation: _spark,
                builder: (context, _) => Opacity(
                  opacity: _spark.value,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        scheme.primary.withValues(alpha: 0),
                        scheme.primary,
                        scheme.primary.withValues(alpha: 0),
                      ]),
                      borderRadius: BorderRadius.circular(QCopyRadius.pill),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 117,
              top: 92,
              width: 96,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => Opacity(
                  opacity: _flyOpacity.value,
                  child: Transform.translate(
                    offset: Offset(_flyX.value, -10),
                    child: _ClipBubble(text: l10n.onboardingSampleClip),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 4,
              top: 78,
              child: AnimatedBuilder(
                animation: _landed,
                builder: (context, _) => Opacity(
                  opacity: _landed.value,
                  child: Text(
                    l10n.onboardingSyncDone,
                    style: _monoOf(theme,
                        size: QCopyTypography.caption,
                        color: QCopyTheme.statusColor(
                          ConnectionStatusColor.online,
                          theme.brightness,
                        )),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Page 2 — the hub lives on the user's own NAS; links breathe.
class HubScene extends StatefulWidget {
  const HubScene({super.key, required this.animate});

  final bool animate;

  @override
  State<HubScene> createState() => _HubSceneState();
}

class _HubSceneState extends State<HubScene> with TickerProviderStateMixin {
  late final AnimationController _links = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final AnimationController _led = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _links.repeat();
      _led.repeat();
    } else {
      _links.value = 0.4;
      _led.value = 0.5;
    }
  }

  @override
  void didUpdateWidget(covariant HubScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate == widget.animate) return;
    if (widget.animate) {
      _links.repeat();
      _led.repeat();
    } else {
      _links.stop();
      _led.stop();
    }
  }

  @override
  void dispose() {
    _links.dispose();
    _led.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final hubGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        scheme.primary,
        Color.lerp(
          scheme.primary,
          theme.brightness == Brightness.light ? Colors.white : Colors.black,
          0.18,
        )!,
      ],
    );

    return FittedBox(
      child: SizedBox(
        width: 330,
        height: 270,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _links,
                builder: (context, _) => CustomPaint(
                  painter: _DashedLinksPainter(
                    color: scheme.outline,
                    dashOffset: -18 * _links.value,
                  ),
                ),
              ),
            ),
            const Positioned(left: 6, top: 6, child: _OrbitBox(icon: Icons.phone_android, label: 'Android')),
            Positioned(
              right: 6,
              top: 6,
              child: _OrbitBox(icon: Icons.laptop_windows, label: 'Windows'),
            ),
            const Positioned(
              left: 139,
              top: 212,
              child: _OrbitBox(icon: Icons.laptop_mac, label: 'macOS'),
            ),
            Positioned(
              left: 109,
              top: 98,
              width: 112,
              height: 74,
              child: AnimatedBuilder(
                animation: _led,
                builder: (context, _) {
                  double blink(double phase) {
                    final t = (_led.value + phase) % 1.0;
                    return 0.45 + 0.5 * (1 - (2 * t - 1).abs());
                  }

                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: hubGradient,
                      borderRadius: BorderRadius.circular(QCopyRadius.lg),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: 0.28),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _HubBar(opacity: blink(0)),
                          _HubBar(opacity: blink(0.25) * 0.78),
                          _HubBar(opacity: blink(0.5) * 0.52, width: 22),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 196,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      scheme.onSurfaceVariant.withValues(alpha: 0.08),
                      scheme.surface,
                    ),
                    border: Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.circular(QCopyRadius.pill),
                  ),
                  child: Text(
                    l10n.onboardingSceneHubTag,
                    style: _monoOf(theme,
                        size: QCopyTypography.caption,
                        color: theme.textTheme.labelSmall?.color),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Page 3 — the three pairing steps with a scanning QR frame.
class ScanScene extends StatefulWidget {
  const ScanScene({super.key, required this.animate});

  final bool animate;

  @override
  State<ScanScene> createState() => _ScanSceneState();
}

class _ScanSceneState extends State<ScanScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  late final Animation<double> _laserOpacity = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 0.12),
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 0.08),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 0.72),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 0.08),
  ]).animate(_c);

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _c.repeat();
    } else {
      _c.value = 0.5;
    }
  }

  @override
  void didUpdateWidget(covariant ScanScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate == widget.animate) return;
    if (widget.animate) {
      _c.repeat();
    } else {
      _c.stop();
      _c.value = 0.5;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accentSoft = theme.brightness == Brightness.light
        ? QCopyColors.accentSoftLight
        : QCopyColors.accentSoftDark;

    final steps = [
      l10n.onboardingStep1,
      l10n.onboardingStep2,
      l10n.onboardingStep3,
    ];

    // Natural-size column under a scaleDown FittedBox: children carry their
    // own fixed widths, so nothing ever gets a tight height to overflow.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // QR frame with corner arms + sweeping laser.
          SizedBox(
            width: 150,
            height: 150,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final top = UiLerp.lerp(12.0, 132.0, _c.value);
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: QCopyColors.bgSurfaceLight,
                            border: Border.all(color: scheme.outlineVariant),
                            borderRadius:
                                BorderRadius.circular(QCopyRadius.lg),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: CustomPaint(
                              painter: _QrPainter(
                                module: scheme.onSurface,
                                seed: 'qcopy-onboarding',
                              ),
                            ),
                          ),
                        ),
                      ),
                      const _CornerArm(corner: Corner.topLeft),
                      const _CornerArm(corner: Corner.topRight),
                      const _CornerArm(corner: Corner.bottomLeft),
                      const _CornerArm(corner: Corner.bottomRight),
                      Positioned(
                        left: 8,
                        right: 8,
                        top: top,
                        height: 2,
                        child: Opacity(
                          opacity: _laserOpacity.value,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: [
                                scheme.primary.withValues(alpha: 0),
                                scheme.primary,
                                scheme.primary.withValues(alpha: 0),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            SizedBox(height: QCopySpacing.space4),
            // The three steps highlight in turn.
            AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final hot = (_c.value * 3).floor().clamp(0, 2);
                return Column(
                  children: [
                    for (var i = 0; i < steps.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: _StepRow(
                          index: i + 1,
                          label: steps[i],
                          hot: i == hot,
                          accentSoft: accentSoft,
                        ),
                      ),
                  ],
                );
              },
            ),
            SizedBox(height: QCopySpacing.space3),
            Container(
              width: 330,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                border: Border.all(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(QCopyRadius.sm),
              ),
              child: Text.rich(
                TextSpan(
                  text: '${l10n.onboardingFpLabel}  ',
                  style: theme.textTheme.labelSmall,
                  children: [
                    TextSpan(
                      text: l10n.onboardingFpSample,
                      style: _monoOf(theme,
                          size: QCopyTypography.caption,
                          color: scheme.primary,
                          weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
    );
  }
}

/// Page 4 — static prerequisites before handing off to the guide.
class ReadyScene extends StatelessWidget {
  const ReadyScene({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ok = theme.brightness == Brightness.light
        ? QCopyColors.successLight
        : QCopyColors.successDark;

    // Natural-size column under a scaleDown FittedBox (no tight canvas
    // height → nothing to overflow).
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color.alphaBlend(ok.withValues(alpha: 0.14), scheme.surface),
              border: Border.all(color: ok.withValues(alpha: 0.4)),
            ),
            child: Icon(Icons.check, size: 34, color: ok),
          ),
          SizedBox(height: QCopySpacing.space5),
          Container(
            width: 330,
            padding: const EdgeInsets.all(QCopySpacing.space4),
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border.all(color: scheme.outlineVariant),
              borderRadius: BorderRadius.circular(QCopyRadius.lg),
              boxShadow: QCopyElevation.elevation2(theme.brightness),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.onboardingReadyCardTitle,
                    style: theme.textTheme.titleSmall),
                SizedBox(height: QCopySpacing.space3),
                _FactRow(
                  icon: Icons.lan_outlined,
                  text: l10n.onboardingReadyLan,
                ),
                SizedBox(height: QCopySpacing.space3),
                _FactRow(
                  icon: Icons.phonelink_setup_outlined,
                  text: l10n.onboardingReadyPerm,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Building blocks
// ---------------------------------------------------------------------------

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.label,
    required this.sample,
    this.highlight = false,
    this.incoming = false,
  });

  final String label;
  final String sample;
  final bool highlight;
  final bool incoming;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final bubble = incoming
        ? Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
            ),
            child: Text(
              sample,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _monoOf(theme,
                  size: 10.5, color: scheme.onSurface, height: 1.3),
            ),
          )
        : _ClipBubble(text: sample, inline: true);

    return Container(
      width: 104,
      height: 150,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(
          color: highlight ? scheme.primary : scheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: QCopyElevation.elevation1Light(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          SizedBox(height: QCopySpacing.space2),
          const _Bar(width: 70),
          SizedBox(height: QCopySpacing.space2),
          bubble,
          SizedBox(height: QCopySpacing.space2),
          const _Bar(width: 52),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({this.width});

  final double? width;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: 4,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
        ),
      );
}

/// A mono "clipboard content" chip; the flying one and the in-card one.
class _ClipBubble extends StatelessWidget {
  const _ClipBubble({required this.text, this.inline = false});

  final String text;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: inline ? double.infinity : 96,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: _monoOf(theme,
            size: 10.5, color: scheme.onPrimaryContainer, height: 1.3),
      ),
    );
  }
}

class _HubBar extends StatelessWidget {
  const _HubBar({required this.opacity, this.width = 34});

  final double opacity;
  final double width;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Container(
            width: width,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(QCopyRadius.pill),
            ),
          ),
        ),
      );
}

class _OrbitBox extends StatelessWidget {
  const _OrbitBox({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          Text(
            label,
            style: _monoOf(theme,
                size: 9, color: theme.textTheme.labelSmall?.color),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.label,
    required this.hot,
    required this.accentSoft,
  });

  final int index;
  final String label;
  final bool hot;
  final Color accentSoft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: 330,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: hot ? accentSoft : scheme.surface,
        border: Border.all(color: hot ? scheme.primary : scheme.outlineVariant),
        borderRadius: BorderRadius.circular(QCopyRadius.md),
      ),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hot ? scheme.primary : scheme.surfaceContainerHighest,
            ),
            child: Text(
              '$index',
              style: _monoOf(theme,
                  size: 10,
                  weight: FontWeight.w600,
                  color: hot ? Colors.white : scheme.onSurfaceVariant),
            ),
          ),
          SizedBox(width: QCopySpacing.space3),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: hot ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: scheme.primary),
        SizedBox(width: QCopySpacing.space3),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _CornerArm extends StatelessWidget {
  const _CornerArm({required this.corner});

  final Corner corner;

  @override
  Widget build(BuildContext context) {
    final borderColor = Theme.of(context).colorScheme.primary;
    final b = BorderSide(color: borderColor, width: 2.5);
    final topLeft = corner == Corner.topLeft;
    final topRight = corner == Corner.topRight;
    final bottomLeft = corner == Corner.bottomLeft;
    final bottomRight = corner == Corner.bottomRight;

    return Positioned(
      left: topLeft || bottomLeft ? -1 : null,
      right: topRight || bottomRight ? -1 : null,
      top: topLeft || topRight ? -1 : null,
      bottom: bottomLeft || bottomRight ? -1 : null,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          border: Border(
            top: topLeft || topRight ? b : BorderSide.none,
            bottom: bottomLeft || bottomRight ? b : BorderSide.none,
            left: topLeft || bottomLeft ? b : BorderSide.none,
            right: topRight || bottomRight ? b : BorderSide.none,
          ),
          borderRadius: BorderRadius.only(
            topLeft:
                topLeft ? const Radius.circular(3) : Radius.zero,
            topRight:
                topRight ? const Radius.circular(3) : Radius.zero,
            bottomLeft:
                bottomLeft ? const Radius.circular(3) : Radius.zero,
            bottomRight:
                bottomRight ? const Radius.circular(3) : Radius.zero,
          ),
        ),
      ),
    );
  }
}

enum Corner { topLeft, topRight, bottomLeft, bottomRight }

/// Dashed bezier links between the orbit devices and the hub.
class _DashedLinksPainter extends CustomPainter {
  const _DashedLinksPainter({required this.color, required this.dashOffset});

  final Color color;
  final double dashOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = color;

    final paths = <Path>[
      Path()
        ..moveTo(60, 40)
        ..cubicTo(110, 70, 130, 90, 148, 112),
      Path()
        ..moveTo(270, 40)
        ..cubicTo(220, 70, 200, 90, 182, 112),
      Path()
        ..moveTo(165, 220)
        ..lineTo(165, 188),
    ];

    for (final path in paths) {
      for (final metric in path.computeMetrics()) {
        const dashLen = 5.0;
        const gap = 4.0;
        final period = dashLen + gap;
        var distance = dashOffset % period;
        if (distance < 0) distance += period;
        while (distance < metric.length) {
          final end = math.min(distance + dashLen, metric.length);
          canvas.drawPath(metric.extractPath(distance, end), paint);
          distance = end + gap;
        }
      }
    }
  }

  @override
  bool shouldRepaint(_DashedLinksPainter oldDelegate) =>
      oldDelegate.dashOffset != dashOffset || oldDelegate.color != color;
}

/// Deterministic pseudo-QR (finder + timing patterns; modules seeded from
/// [seed]). A real scan payload never exists on this page — the guide hands
/// off before any QR is rendered from live data.
class _QrPainter extends CustomPainter {
  const _QrPainter({required this.module, required this.seed});

  final Color module;
  final String seed;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 29;
    final cell = size.width / n;

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = QCopyColors.bgSurfaceLight,
    );

    var h = 2166136261;
    for (final codeUnit in seed.codeUnits) {
      h ^= codeUnit;
      h = (h * 16777619) & 0x7FFFFFFF;
    }
    double rnd() {
      h ^= h << 13;
      h &= 0x7FFFFFFF;
      h ^= h >> 17;
      h ^= h << 5;
      h &= 0x7FFFFFFF;
      return h / 0x7FFFFFFF;
    }

    final grid = List.generate(n, (_) => List.filled(n, false));
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        grid[y][x] = rnd() > 0.5;
      }
    }

    void clear(int ox, int oy) {
      for (var y = -1; y <= 7; y++) {
        for (var x = -1; x <= 7; x++) {
          final py = oy + y;
          final px = ox + x;
          if (py >= 0 && px >= 0 && py < n && px < n) grid[py][px] = false;
        }
      }
    }

    void finder(int ox, int oy) {
      for (var y = 0; y < 7; y++) {
        for (var x = 0; x < 7; x++) {
          grid[oy + y][ox + x] = x == 0 ||
              x == 6 ||
              y == 0 ||
              y == 6 ||
              (x > 1 && x < 5 && y > 1 && y < 5);
        }
      }
    }

    clear(0, 0);
    finder(0, 0);
    clear(22, 0);
    finder(22, 0);
    clear(0, 22);
    finder(0, 22);
    for (var t = 8; t < n - 8; t++) {
      grid[6][t] = t.isEven;
      grid[t][6] = t.isEven;
    }

    final paint = Paint()..color = module;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (grid[y][x]) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell, cell),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) =>
      oldDelegate.module != module || oldDelegate.seed != seed;
}

/// Linear lerp helper (kept local so scenes don't grow a shared utility).
class UiLerp {
  const UiLerp._();

  static double lerp(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);
}

TextStyle _monoOf(
  ThemeData theme, {
  double? size,
  Color? color,
  FontWeight? weight,
  double? height,
}) =>
    TextStyle(
      fontFamily: QCopyTypography.monoFontFamily,
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: height,
    );
