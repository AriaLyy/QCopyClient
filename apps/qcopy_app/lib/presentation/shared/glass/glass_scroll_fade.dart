import 'package:flutter/material.dart';

import 'package:qcopy_app/core/glass/glass_material.dart';

/// Which edge of the scroll viewport sits under a glass surface.
enum GlassFadeEdge { top, bottom }

/// Content fades before it reaches a glass edge (design spec §8.2): it holds
/// a faint floor inside the near band (40px) and ramps to fully visible by
/// the far band (84px), so text is never refracted at the rim.
class GlassScrollFade extends StatelessWidget {
  const GlassScrollFade({
    super.key,
    required this.edge,
    required this.child,
  });

  final GlassFadeEdge edge;
  final Widget child;

  /// Mask gradient for a viewport of [extent] px along the fade axis.
  static LinearGradient gradientFor(GlassFadeEdge edge,
      {required double extent}) {
    final near = GlassMaterialSpec.fadeNear / extent;
    final far = GlassMaterialSpec.fadeFar / extent;
    const opaque = Color(0xFF000000);
    const floor = Color(0x33000000); // alpha .2
    if (edge == GlassFadeEdge.top) {
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, near, far],
        colors: [floor, floor, opaque],
      );
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [1 - far, 1 - near, 1.0],
      colors: [opaque, floor, floor],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final axis = Axis.vertical;
      final extent =
          axis == Axis.vertical ? constraints.maxHeight : constraints.maxWidth;
      return ShaderMask(
        shaderCallback: (bounds) =>
            gradientFor(edge, extent: extent).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: child,
      );
    });
  }
}
