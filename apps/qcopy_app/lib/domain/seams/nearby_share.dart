/// AirDrop-equivalent hand-off seam: give a local file to the operating
/// system's near-field share surface.
///
/// QCopy's own transport moves clips through the hub; this seam is the exit
/// to devices the hub knows nothing about — the phone next to you. Android
/// resolves it to the system share sheet, which is where Quick Share (13+) /
/// Nearby Share list the devices physically nearby; iOS binds the same contract
/// to `UIActivityViewController`'s AirDrop once a Runner exists.
///
/// Returns whether the OS took the file. `true` means the sheet was presented —
/// neither Android nor iOS reports whether the recipient accepted, so callers
/// must not announce a completed transfer, and a `false` is an honest failure
/// they surface (A-ARCH-4: never fake success).
///
/// This file is pure Dart (zero Flutter dependency).
library;

/// System near-field share surface.
abstract class NearbyShare {
  /// Presents the system share sheet carrying the file at [path].
  ///
  /// The OS resolves the file type (and the receiver's icon / preview) from the
  /// path's extension, so [path] has to be a materialised copy under the clip's
  /// original filename — not a content-addressed cache entry.
  Future<bool> shareFile(String path);
}
