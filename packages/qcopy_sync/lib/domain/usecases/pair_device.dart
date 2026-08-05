// T-14 / terminal PRD US-T08: pairing gate use case (AC-T14-5).
//
// Determines whether the device must (re)pair before it can connect. Per the
// class-ADB trust model (auth PRD §2.1), once pairing succeeds the terminal
// keeps its ed25519 key pair in the Keychain and the server fingerprint in the
// FingerprintStore; subsequent connections skip the pairing guide. The guide
// is only re-entered when:
//   * the private key is missing/lost (reinstall, corruption) → the device
//     can no longer sign AUTH_PROOF, OR
//   * the persisted fingerprint is absent → first run, or the device was
//     revoked and the local state wiped.
//
// "Revoked" is not detected locally: the hub signals revocation via
// AUTH_FAIL{REVOKED} / KICKED during the connection (T-06 / T-08), which then
// routes back into the pairing guide. That path is covered by AC-T08-3.
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.domain.usecases.pair_device;

import '../../data/datasources/fingerprint_store.dart';
import '../../platform/keystore_interface.dart';

/// Decides whether the pairing guide must be shown before connecting.
///
/// Depends only on abstract interfaces (DIP); the same instance is reusable.
class PairDeviceUseCase {
  PairDeviceUseCase({
    required this.keystore,
    required this.fingerprintStore,
  });

  final KeyStoreInterface keystore;
  final FingerprintStore fingerprintStore;

  /// Returns `true` if the device must (re)pair before connecting (AC-T14-5).
  ///
  /// `true` when EITHER no ed25519 key pair exists OR no server fingerprint is
  /// persisted. `false` only when both are present — i.e. pairing previously
  /// succeeded and the local trust material is intact.
  Future<bool> needsPairing() async {
    // A missing key surfaces as KeyUnavailableException on sign; here we
    // detect it via getPublicKey() == null so we never trigger an exception.
    final publicKey = await keystore.getPublicKey();
    if (publicKey == null) {
      return true;
    }
    final fingerprint = await fingerprintStore.getFingerprint();
    return fingerprint == null;
  }
}
