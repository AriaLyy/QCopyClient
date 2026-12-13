import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart';

/// The app backdrop: paints the aurora background for the preset held by
/// [glassPrefsProvider]. Mounted behind the shell (desktop panel shell and
/// mobile shell alike); the glass surfaces refract this layer.
class GlassBackdrop extends ConsumerWidget {
  /// Creates the backdrop.
  const GlassBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset =
        ref.watch(glassPrefsProvider).valueOrNull ?? GlassPreset.auroraDawn;
    return AuroraBackground(
      preset: preset,
      brightness: Theme.brightnessOf(context),
    );
  }
}
