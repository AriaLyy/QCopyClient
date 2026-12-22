import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart';

/// The app backdrop: paints the aurora background for the preset held by
/// [glassPrefsProvider]. Mounted behind the shell (desktop panel shell and
/// mobile shell alike); the glass surfaces refract this layer. [child], when
/// given, renders above the aurora (the mobile band mounts the tab shell on
/// it directly).
class GlassBackdrop extends ConsumerWidget {
  /// Creates the backdrop with an optional [child] above the aurora.
  const GlassBackdrop({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset =
        ref.watch(glassPrefsProvider).valueOrNull ?? GlassPreset.auroraDawn;
    final aurora = AuroraBackground(
      preset: preset,
      brightness: Theme.brightnessOf(context),
    );
    if (child == null) return aurora;
    return Stack(
      children: [
        Positioned.fill(child: aurora),
        Positioned.fill(child: child!),
      ],
    );
  }
}
