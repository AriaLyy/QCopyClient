/// The app's single key/value secure-store seam.
///
/// Two identical seams used to exist — `KeychainBackend` (desktop) and
/// `SecureStorageBackend` (mobile) — which let the same value drift between
/// different guarantees depending on who read it. They are now one interface
/// with one implementation per host:
///
/// * desktop — [DesktopSecretStore], files under the app-support directory;
/// * Android — [FlutterSecureStorageBackend], EncryptedSharedPreferences whose
///   AES keys live in the Android Keystore.
library;

/// Minimal read/write/delete contract over a secure store.
///
/// Deliberately narrow (ISP): every consumer only needs these three
/// operations, which keeps production backends thin adapters and lets tests
/// swap in an in-memory double.
abstract class SecureStorageBackend {
  /// Reads the value for [key], or null when absent.
  Future<String?> read(String key);

  /// Writes [value] for [key], overwriting any previous value.
  Future<void> write(String key, String value);

  /// Deletes the value for [key] (no-op when absent).
  Future<void> delete(String key);
}
