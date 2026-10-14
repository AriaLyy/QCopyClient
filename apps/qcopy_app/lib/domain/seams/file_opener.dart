/// Opens a local file with the platform's default application.
///
/// The seam keeps the UI free of plugin types (DIP): desktop arms shell out
/// through the OS, Android goes through a FileProvider intent, tests inject a
/// recorder. Returns whether the platform accepted the request — a `false`
/// is an honest failure the caller surfaces, never a fake success.
library;

/// System "open with default app" surface.
abstract class FileOpener {
  /// Opens the file at [path]; true when the platform launched a viewer.
  Future<bool> open(String path);
}
