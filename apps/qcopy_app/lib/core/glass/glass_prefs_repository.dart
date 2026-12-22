/// Persistence seam for the aurora background preset (FR-2 / AA-2).
///
/// Two methods only (ISP); the implementation lives in `data/glass` (DIP:
/// core never imports data). Failures degrade to the default preset and are
/// logged by the implementation — never thrown to the UI (05 §4).
library;

import 'glass_preset.dart';

/// Reads / writes the persisted background preset.
abstract interface class GlassPrefsRepository {
  /// The stored preset, or [GlassPreset.auroraDawn] when unset / unreadable.
  Future<GlassPreset> read();

  /// Persists [preset].
  Future<void> write(GlassPreset preset);
}
