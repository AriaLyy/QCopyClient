/// Domain contracts for the glass module: the built-in background presets,
/// the persistence boundary for user glass preferences, and the desktop
/// narrow-window breakpoint. Zero Flutter-UI dependencies (DIP).
library;

/// Preset keys for the built-in aurora background.
enum GlassPreset { auroraDawn, tundra, dusk, ink }

/// Persistence boundary for glass preferences (background preset, mobile tab).
/// Implemented in `data/glass` over the existing preference mechanism; tests
/// replace it with in-memory fakes (LSP).
abstract interface class GlassPrefsRepository {
  /// Reads the persisted background preset; returns the default when unset.
  Future<GlassPreset> read();

  /// Persists [preset].
  Future<void> write(GlassPreset preset);
}

/// Desktop window width below which the compact (icon-dock) shell is used,
/// confirmed at intake (AS-4) and finalized in the UI stage narrow-window
/// supplement.
abstract final class NarrowBreakpoint {
  static const double width = 900;
}
