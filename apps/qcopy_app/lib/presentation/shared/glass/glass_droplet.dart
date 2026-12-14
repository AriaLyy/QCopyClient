import 'package:flutter/material.dart';

import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The selection droplet: a purely visual indicator (AS-6) that glides to the
/// selected item's rect. Hosts place it as a direct child of the same [Stack]
/// that holds the selectable items and simply update [target].
///
/// Motion: 250ms `Cubic(0.2, 0.8, 0.2, 1)` (design spec §9); under
/// `MediaQuery.disableAnimations` the droplet lands immediately.
class GlassDroplet extends StatelessWidget {
  const GlassDroplet({
    super.key,
    required this.target,
    required this.brightness,
    this.radius,
  });

  /// Rect (in the host stack's coordinates) of the selected item.
  final Rect target;
  final Brightness brightness;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.disableAnimationsOf(context);
    final r =
        radius ?? QCopyGlassTokens.radiusBar / 2; // pill by default
    return TweenAnimationBuilder<Rect?>(
      tween: RectTween(end: target),
      duration: disabled ? Duration.zero : GlassMaterialSpec.dropletDuration,
      curve: GlassMaterialSpec.dropletCurve,
      builder: (context, rect, _) {
        return Positioned.fromRect(
          rect: rect ?? target,          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: brightness == Brightness.light
                      ? [
                          QCopyColors.brandContainerLight,
                          QCopyColors.brandLight,
                        ]
                      : [
                          QCopyColors.brandContainerDark,
                          QCopyColors.brandDark,
                        ],
                ),
                boxShadow: [
                  BoxShadow(
                    blurRadius: 12,
                    color: (brightness == Brightness.light
                            ? QCopyColors.brandLight
                            : QCopyColors.brandDark)
                        .withValues(alpha: 0.35),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
