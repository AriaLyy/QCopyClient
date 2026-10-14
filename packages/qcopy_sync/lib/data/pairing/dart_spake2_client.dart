// Pure-Dart concrete [Spake2Client] over [spake2StartA] (domain/crypto/
// spake2_ed25519.dart), byte-compatible with the hub's RustCrypto `spake2`
// crate (contract v1.2.1 §3.4.2).
//
// Password derivation mirrors the hub's `pad_totp_password`:
//   password bytes = SHA-256("qcopy-pair-v1:" + 6-digit TOTP ascii)
// Identities bind the session to the invitation:
//   idA = pairing_id (UTF-8), idB = "qcopy-hub".
library qcopy_sync.data.pairing.dart_spake2_client;

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/crypto/spake2_ed25519.dart';
import 'spake2_pairing.dart';

/// Concrete [Spake2Client] backed by the pure-Dart SPAKE2-Ed25519 port.
class DartSpake2Client implements Spake2Client {
  @override
  Spake2Session start({required String password, required String pairingId}) {
    final passwordBytes = deriveSpake2Password(password);
    final session = spake2StartA(
      passwordBytes,
      Uint8List.fromList(utf8.encode(pairingId)),
      Uint8List.fromList(utf8.encode(kSpake2IdB)),
    );
    return _DartSpake2Session(session);
  }
}

/// idB — must match the hub's `SPAKE2_ID_B` constant.
const String kSpake2IdB = 'qcopy-hub';

class _DartSpake2Session implements Spake2Session {
  _DartSpake2Session(this._session);

  final Spake2Ed25519Session _session;

  @override
  List<int> publicKey() => _session.publicKey;

  @override
  List<int> finish(List<int> peerPublicKey) => _session.finish(peerPublicKey);
}
