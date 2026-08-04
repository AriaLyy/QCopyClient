/// Platform-agnostic ed25519 key-management contract.
///
/// qcopy_sync depends on this abstract interface (DIP); each app injects a
/// concrete platform implementation:
///   - macOS: Keychain + Secure Enclave (priority) — see MacosKeystore.
///   - Windows: DPAPI (future).
///   - Android: Keystore (future).
///   - iOS: Keychain (future).
///
/// Security invariants (terminal PRD BR-T05 / auth PRD BR-P05):
///   - The ed25519 PRIVATE KEY must NEVER leave the secure storage boundary.
///     It is not returned by any method, not persisted to the app database
///     (SQLite), and not written to logs.
///   - Only the PUBLIC KEY and SIGNATURES are ever exposed as base64 strings.
///
/// This file is pure Dart (zero host-framework dependency) so it can be
/// shared across every platform and unit-tested without Flutter.
library;

/// Thrown when the ed25519 private key is missing, corrupted, or otherwise
/// unavailable for signing.
///
/// Per terminal PRD US-T08, callers that catch this should route the user to
/// the pairing guide (the device must re-pair and generate a new key pair).
class KeyUnavailableException implements Exception {
  /// Human-readable description of why the key is unavailable.
  final String message;

  /// Optional underlying cause (e.g. an OS error, or a sentinel like
  /// 'not_found' / 'corrupted'). Kept opaque so platform implementations can
  /// attach context without leaking sensitive material.
  final Object? cause;

  KeyUnavailableException(this.message, {this.cause});

  @override
  String toString() {
    final c = cause;
    return c == null
        ? 'KeyUnavailableException: $message'
        : 'KeyUnavailableException: $message (cause: $c)';
  }
}

/// Contract for platform-injected ed25519 key pair management.
///
/// Method-level responsibility split (ISP): generation, signing, and public
/// key retrieval are independent operations so callers depend only on what
/// they use.
///
/// Declared as a plain `abstract class` (not `abstract interface class`) so
/// that concrete platform implementations in the app package can `implement`
/// it across library boundaries.
abstract class KeyStoreInterface {
  /// Generates a new ed25519 key pair and stores the private key in the
  /// platform secure store (Keychain / Secure Enclave on macOS).
  ///
  /// The private key is NEVER returned by this method (BR-T05). Only the
  /// base64-encoded public key is returned so the caller can submit it to
  /// the hub during pairing.
  ///
  /// Returns the base64-encoded ed25519 public key (32 raw bytes).
  Future<String> generateKeyPair();

  /// Signs [challenge] with the stored ed25519 private key and returns the
  /// base64-encoded signature (64 raw bytes).
  ///
  /// Throws [KeyUnavailableException] if no key pair exists or the stored
  /// private key is corrupted.
  Future<String> sign(List<int> challenge);

  /// Returns the base64-encoded public key, or `null` if no key pair has
  /// been generated yet.
  Future<String?> getPublicKey();
}
