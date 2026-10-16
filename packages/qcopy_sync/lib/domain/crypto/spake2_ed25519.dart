// Pure-Dart SPAKE2 over the Ed25519 group, byte-compatible with the
// RustCrypto `spake2` 0.4 crate (the hub's primitive, contract v1.2.1 §3.4.2).
//
// No Dart SPAKE2 package exists on pub.dev, so the group arithmetic is ported
// directly from the crate source (spake2-0.4.0/src/{lib,ed25519}.rs) over
// Dart's BigInt: twisted Edwards curve a=-1, p = 2^255-19, extended
// coordinates, unified addition (also used for doubling).
//
// Wire compatibility is pinned by the crate's own test vectors, re-asserted in
// `test/pairing/spake2_ed25519_test.dart`:
//   password=b"password", idA=b"idA", idB=b"idB", x = 261169406...:
//     msg1 = 41 6fc960df73c9cf8ed7198b0c9534e2e96a5984bfc5edc023fd24dacf371f2af9
//     key  = 712295de7219c675ddd31942184aa26e0a957cf216bc230d165b215047b520c1
//
// Hash-to-scalar (contract-critical): HKDF-SHA256(salt="", ikm=password,
// info="SPAKE2 pw", L=48) → the 48 OKM bytes are interpreted as a big-endian
// integer and reduced mod L (spake2.py compatibility).
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.domain.crypto.spake2_ed25519;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Field prime p = 2^255 - 19.
final BigInt _p = BigInt.parse('7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffed',
    radix: 16);

/// Group order L.
final BigInt _l = BigInt.parse('1000000000000000000000000000000014def9dea2f79cd65812631a5cf5d3ed',
    radix: 16);

/// d = -121665/121666 mod p.
final BigInt _d = BigInt.parse('52036cee2b6ffe738cc740797779e89800700a4d4141d8ab75eb4dca135978a3',
    radix: 16);

/// sqrt(-1) mod p = 2^((p-1)/4).
final BigInt _sqrtM1 = BigInt.parse('2b8324804fc1df0b2b4d00993dfbd7a72f431806ad2fe478c4ee1b274a0ea0b0',
    radix: 16);

/// Standard Ed25519 base point (RFC 8032 §5.1).
const String _baseXDec =
    '15112221349535400772501151409588531511454012693041857206046113283949847762202';
const String _baseYDec =
    '46316835694926478169428394003475163141307993866256225615783033603165251855960';

/// `M` constant (compressed Edwards Y, little-endian) — spake2.py ParamsEd25519.M.
const List<int> _mCompressed = [
  0x15, 0xcf, 0xd1, 0x8e, 0x38, 0x59, 0x52, 0x98, 0x2b, 0x6a, 0x8f, 0x8c, 0x78, 0x54,
  0x96, 0x3b, 0x58, 0xe3, 0x43, 0x88, 0xc8, 0xe6, 0xda, 0xe8, 0x91, 0xdb, 0x75, 0x64,
  0x81, 0xa0, 0x23, 0x12,
];

/// `N` constant — spake2.py ParamsEd25519.N.
const List<int> _nCompressed = [
  0xf0, 0x4f, 0x2e, 0x7e, 0xb7, 0x34, 0xb2, 0xa8, 0xf8, 0xb4, 0x72, 0xea, 0xf9, 0xc3,
  0xc6, 0x32, 0x57, 0x6a, 0xc6, 0x4a, 0xea, 0x65, 0x0b, 0x49, 0x6a, 0x8a, 0x20, 0xff,
  0x00, 0xe5, 0x83, 0xc3,
];

BigInt _modP(BigInt x) => x % _p;

BigInt _modL(BigInt x) => x % _l;

/// Extended point (X, Y, Z, T), x = X/Z, y = Y/Z, T = X*Y/Z.
class _Point {
  final BigInt x, y, z, t;
  const _Point(this.x, this.y, this.z, this.t);

  static _Point get base =>
      _Point(BigInt.parse(_baseXDec), BigInt.parse(_baseYDec), BigInt.one,
          (BigInt.parse(_baseXDec) * BigInt.parse(_baseYDec)) % _p);

  /// Identity (0, 1, 1, 0).
  static _Point get identity => _Point(BigInt.zero, BigInt.one, BigInt.one, BigInt.zero);

  /// Unified addition (add-2008-hwcd-3, a = -1) — also valid for doubling.
  _Point add(_Point o) {
    final a = _modP((y - x) * (o.y - o.x));
    final b = _modP((y + x) * (o.y + o.x));
    final c = _modP(t * BigInt.two * o.t * _d);
    final dd = _modP(z * BigInt.two * o.z);
    final e = _modP(b - a);
    final f = _modP(dd - c);
    final g = _modP(dd + c);
    final h = _modP(b + a);
    return _Point(_modP(e * f), _modP(g * h), _modP(f * g), _modP(e * h));
  }

  _Point scalarMul(BigInt k) {
    // Left-to-right binary method: result = 2·result + bit·P per step.
    var result = _Point.identity;
    final bits = k.toRadixString(2);
    for (var i = 0; i < bits.length; i++) {
      result = result.add(result);
      if (bits[i] == '1') {
        result = result.add(this);
      }
    }
    return result;
  }

  /// Compressed Edwards Y: 32-byte little-endian y with the x parity in bit 255.
  Uint8List compress() {
    final zi = z.modInverse(_p);
    final x = _modP(this.x * zi);
    final y = _modP(this.y * zi);
    final bytes = _bigTo32Le(y);
    bytes[31] |= (x.isOdd ? 0x80 : 0x00);
    return bytes;
  }
}

BigInt _bigFrom32Le(List<int> bytes) {
  var acc = BigInt.zero;
  for (var i = 31; i >= 0; i--) {
    acc = (acc << 8) | BigInt.from(bytes[i]);
  }
  return acc;
}

Uint8List _bigTo32Le(BigInt v) {
  final out = Uint8List(32);
  var x = v;
  for (var i = 0; i < 32; i++) {
    out[i] = (x & BigInt.from(0xff)).toInt();
    x = x >> 8;
  }
  return out;
}

/// Recover (x, y) from a compressed Edwards Y (RFC 8032 §5.1.3 decompression).
_Point _decompress(List<int> compressed) {
  final copy = Uint8List.fromList(compressed);
  final signX = (copy[31] & 0x80) != 0;
  copy[31] &= 0x7f;
  final y = _bigFrom32Le(copy);
  if (y >= _p) throw const Spake2FormatException('y out of range');
  // x² = (y² - 1) / (d·y² + 1)
  final y2 = _modP(y * y);
  final u = _modP(y2 - BigInt.one);
  final v = _modP(_d * y2 + BigInt.one);
  final ratio = _modP(u * v.modPow(_p - BigInt.two, _p));
  // p ≡ 5 (mod 8): candidate = ratio^((p+3)/8); if candidate² == -ratio,
  // multiply by sqrt(-1).
  var x = ratio.modPow((_p + BigInt.from(3)) >> 3, _p);
  final x2 = _modP(x * x);
  if (x2 != ratio) {
    if (x2 == _modP(-ratio)) {
      x = _modP(x * _sqrtM1);
    } else {
      throw const Spake2FormatException('point not on curve');
    }
  }
  if ((x.isOdd ? true : false) != signX) {
    x = _modP(-x);
  }
  return _Point(x, y, BigInt.one, _modP(x * y));
}

/// HKDF-SHA256 expand-only over [ikm] with salt "" and [info], L bytes.
/// (Extract phase is sha256(ikm) when salt is empty — matches HKDF spec.)
Uint8List _hkdfSha256(Uint8List ikm, Uint8List salt, List<int> info, int length) {
  // extract: PRK = HMAC-SHA256(salt="", ikm). HMAC with an empty key = HMAC
  // keyed by 32 zero bytes; implement HMAC inline to avoid crypto deps here.
  final prk = salt.isEmpty ? _hmacSha256(Uint8List(32), ikm) : _hmacSha256(salt, ikm);
  // expand
  final out = BytesBuilder();
  var t = <int>[];
  var counter = 1;
  while (out.length < length) {
    final input = <int>[...t, ...info, counter];
    t = _hmacSha256(prk, input);
    out.add(t);
    counter++;
  }
  return Uint8List.sublistView(out.toBytes(), 0, length);
}

Uint8List _hmacSha256(List<int> key, List<int> message) {
  Uint8List k;
  if (key.length > 64) {
    k = _sha256(key);
  } else {
    k = Uint8List.fromList(key);
  }
  final block = Uint8List(64)..setAll(0, k);
  final oKey = Uint8List(64);
  final iKey = Uint8List(64);
  for (var i = 0; i < 64; i++) {
    oKey[i] = block[i] ^ 0x5c;
    iKey[i] = block[i] ^ 0x36;
  }
  return _sha256([...oKey, ..._sha256([...iKey, ...message])]);
}

Uint8List _sha256(List<int> data) {
  // Use package:crypto via the sync kernel's hasher? qcopy_sync depends on
  // `cryptography`; Sha256 from it is async — the SPAKE2 hash-to-scalar needs
  // a sync digest, so implement SHA-256 directly (RFC 6234, standard tables).
  return _Sha256._process(data);
}

// ── Public API ─────────────────────────────────────────────────────────────

/// Raised when a peer message cannot be parsed as a curve point.
class Spake2FormatException implements Exception {
  final String message;
  const Spake2FormatException(this.message);
  @override
  String toString() => 'Spake2FormatException($message)';
}

/// Client-side (role A) SPAKE2 session, RustCrypto-`spake2`-compatible.
class Spake2Ed25519Session {
  Spake2Ed25519Session._(
      this._x, this._passwordScalar, this._password, this._idA, this._idB, this._msg1);

  final BigInt _x;
  final BigInt _passwordScalar;
  final Uint8List _password;
  final Uint8List _idA;
  final Uint8List _idB;
  final Uint8List _msg1; // 32B compressed X (without the 'A' side byte).

  /// The outbound message: `0x41 || X` (33 bytes).
  Uint8List get publicKey {
    final out = Uint8List(33);
    out[0] = 0x41;
    out.setAll(1, _msg1);
    return out;
  }

  /// Finish against the peer message (`0x42 || Y`, 33 bytes) → 32-byte key.
  Uint8List finish(List<int> peerMsg) {
    final msg2 = Uint8List.fromList(peerMsg);
    if (msg2.length != 33) {
      throw const Spake2FormatException('peer message must be 33 bytes');
    }
    if (msg2[0] != 0x42) {
      throw const Spake2FormatException('bad side byte');
    }
    final peerPoint = _decompress(msg2.sublist(1));
    // K = (Y + N·(−pw))·x
    final nPoint = _decompress(_nCompressed);
    final unblind = nPoint.scalarMul(_modL(_l - _passwordScalar));
    final tmp = peerPoint.add(unblind);
    final keyPoint = tmp.scalarMul(_x);
    final keyBytes = keyPoint.compress();
    // key = sha256( sha256(pw) || sha256(idA) || sha256(idB) || X || Y || K )
    final transcript = BytesBuilder()
      ..add(_sha256(_password))
      ..add(_sha256(_idA))
      ..add(_sha256(_idB))
      ..add(_msg1)
      ..add(msg2.sublist(1))
      ..add(keyBytes);
    return _sha256(transcript.toBytes());
  }
}

/// Starts a role-A session. [xOverride] (little-endian 32B scalar) is for
/// deterministic tests only.
Spake2Ed25519Session spake2StartA(
  Uint8List password,
  Uint8List idA,
  Uint8List idB, {
  Uint8List? xOverride,
  BigInt? xScalarOverride,
}) {
  final x = xScalarOverride ??
      (xOverride != null ? _bigFrom32Le(xOverride) % _l : _randomScalar());
  final pwScalar = _hashToScalar(password);
  // X = B·x + M·pw
  final mPoint = _decompress(_mCompressed);
  final xPoint = _Point.base.scalarMul(x).add(mPoint.scalarMul(pwScalar));
  final msg1 = xPoint.compress();
  return Spake2Ed25519Session._(x, pwScalar, password, idA, idB, msg1);
}

BigInt _hashToScalar(Uint8List password) {
  // spake2.py: HKDF(salt="", ikm=pw, info=b"SPAKE2 pw", L=48) → int → mod L.
  final okm = _hkdfSha256(password, Uint8List(0), utf8.encode('SPAKE2 pw'), 48);
  var acc = BigInt.zero;
  for (final b in okm) {
    acc = (acc << 8) | BigInt.from(b);
  }
  return _modL(acc);
}

/// Server-side (role B) session — test/interop mirror of the hub's
/// `Spake2::<Ed25519Group>::start_b` + `finish`.
class Spake2Ed25519ServerSession {
  Spake2Ed25519ServerSession._(this._y, this._passwordScalar, this._password,
      this._idA, this._idB, this._msg1);

  final BigInt _y;
  final BigInt _passwordScalar;
  final Uint8List _password;
  final Uint8List _idA;
  final Uint8List _idB;
  final Uint8List _msg1;

  /// Outbound message: `0x42 || Y` (33 bytes).
  Uint8List get publicKey {
    final out = Uint8List(33);
    out[0] = 0x42;
    out.setAll(1, _msg1);
    return out;
  }

  /// Finish against the client message (`0x41 || X`) → 32-byte key.
  Uint8List finish(List<int> peerMsg) {
    final msg1 = Uint8List.fromList(peerMsg);
    if (msg1.length != 33) {
      throw const Spake2FormatException('peer message must be 33 bytes');
    }
    if (msg1[0] != 0x41) {
      throw const Spake2FormatException('bad side byte');
    }
    final peerPoint = _decompress(msg1.sublist(1));
    // K = (X + M·(−pw))·y
    final mPoint = _decompress(_mCompressed);
    final unblind = mPoint.scalarMul(_modL(_l - _passwordScalar));
    final tmp = peerPoint.add(unblind);
    final keyPoint = tmp.scalarMul(_y);
    final keyBytes = keyPoint.compress();
    // Server transcript (hash_ab): first = peer X_msg, second = own Y_msg —
    // both sides hash (X_msg || Y_msg) in the same order.
    final transcript = BytesBuilder()
      ..add(_sha256(_password))
      ..add(_sha256(_idA))
      ..add(_sha256(_idB))
      ..add(msg1.sublist(1))
      ..add(_msg1)
      ..add(keyBytes);
    return _sha256(transcript.toBytes());
  }
}

/// Starts a role-B session (mirrors the hub). [yScalarOverride] is for tests.
Spake2Ed25519ServerSession spake2StartB(
  Uint8List password,
  Uint8List idA,
  Uint8List idB, {
  BigInt? yScalarOverride,
}) {
  final y = yScalarOverride ?? _randomScalar();
  final pwScalar = _hashToScalar(password);
  // Y = B·y + N·pw
  final nPoint = _decompress(_nCompressed);
  final yPoint = _Point.base.scalarMul(y).add(nPoint.scalarMul(pwScalar));
  final msg1 = yPoint.compress();
  return Spake2Ed25519ServerSession._(y, pwScalar, password, idA, idB, msg1);
}

BigInt _randomScalar() {
  final rng = Random.secure();
  while (true) {
    final bytes = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      bytes[i] = rng.nextInt(256);
    }
    final v = _bigFrom32Le(bytes) % _l;
    if (v > BigInt.one) return v;
  }
}

// ── SHA-256 (sync, self-contained) ─────────────────────────────────────────

class _Sha256 {
  static const List<int> _k = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static Uint8List _process(List<int> data) {
    var h = <int>[
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ];
    final bitLen = data.length * 8;
    final padded = BytesBuilder()
      ..add(data)
      ..addByte(0x80);
    while (padded.length % 64 != 56) {
      padded.addByte(0);
    }
    final lenBytes = Uint8List(8);
    for (var i = 0; i < 8; i++) {
      lenBytes[7 - i] = (bitLen >> (8 * i)) & 0xff;
    }
    padded.add(lenBytes);
    final msg = padded.toBytes();

    final w = List<int>.filled(64, 0);
    for (var off = 0; off < msg.length; off += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = (msg[off + 4 * i] << 24) |
            (msg[off + 4 * i + 1] << 16) |
            (msg[off + 4 * i + 2] << 8) |
            msg[off + 4 * i + 3];
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      var a = h[0], b = h[1], c = h[2], d = h[3];
      var e = h[4], f = h[5], g = h[6], hh = h[7];
      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (hh + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;
        hh = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }
      h[0] = (h[0] + a) & 0xffffffff;
      h[1] = (h[1] + b) & 0xffffffff;
      h[2] = (h[2] + c) & 0xffffffff;
      h[3] = (h[3] + d) & 0xffffffff;
      h[4] = (h[4] + e) & 0xffffffff;
      h[5] = (h[5] + f) & 0xffffffff;
      h[6] = (h[6] + g) & 0xffffffff;
      h[7] = (h[7] + hh) & 0xffffffff;
    }
    final out = Uint8List(32);
    for (var i = 0; i < 8; i++) {
      out[4 * i] = (h[i] >> 24) & 0xff;
      out[4 * i + 1] = (h[i] >> 16) & 0xff;
      out[4 * i + 2] = (h[i] >> 8) & 0xff;
      out[4 * i + 3] = h[i] & 0xff;
    }
    return out;
  }

  static int _rotr(int x, int n) {
    final r = ((x >> n) | (x << (32 - n))) & 0xffffffff;
    return r;
  }
}

// ── Test hooks (visibleForTesting by naming convention) ────────────────────

/// @visibleForTesting — RFC 6234 vector checks for the internal SHA-256.
Uint8List sha256SyncForTest(List<int> data) => _sha256(data);

/// @visibleForTesting — RFC 5869 vector checks for the internal HKDF.
Uint8List hkdfSha256ForTest(List<int> ikm, List<int> salt, List<int> info, int length) =>
    _hkdfSha256(Uint8List.fromList(ikm), Uint8List.fromList(salt), info, length);

/// @visibleForTesting — RFC 4231 vector checks for the internal HMAC-SHA256.
Uint8List hmacSha256ForTest(List<int> key, List<int> message) =>
    _hmacSha256(key, message);

/// @visibleForTesting — hash_to_scalar vector checks.
BigInt hashToScalarForTest(List<int> password) =>
    _hashToScalar(Uint8List.fromList(password));

/// @visibleForTesting — decompress→compress round trip.
List<int> decompressCompressForTest(List<int> compressed) {
  final p = _decompress(Uint8List.fromList(compressed));
  return p.compress();
}

/// @visibleForTesting — compress an (x,y) decimal pair (base point check).
List<int> compressXYForTest(BigInt x, BigInt y) {
  final p = _Point(x, y, BigInt.one, _modP(x * y));
  return p.compress();
}

/// @visibleForTesting — compress(B·scalar) with scalar as 32B LE.
List<int> scalarMulBaseForTest(List<int> scalarLe) {
  final p = _Point.base.scalarMul(_bigFrom32Le(Uint8List.fromList(scalarLe)));
  return p.compress();
}

/// @visibleForTesting — compress(scalar·point) with point given compressed.
List<int> scalarMulPointForTest(List<int> compressed, List<int> scalarLe) {
  final p = _decompress(Uint8List.fromList(compressed));
  final r = p.scalarMul(_bigFrom32Le(Uint8List.fromList(scalarLe)));
  return r.compress();
}

/// @visibleForTesting — unified point addition of two compressed points.
List<int> pointAddForTest(List<int> a, List<int> b) {
  final pa = _decompress(Uint8List.fromList(a));
  final pb = _decompress(Uint8List.fromList(b));
  return pa.add(pb).compress();
}

/// Derives the SPAKE2 password bytes from the 6-digit TOTP, mirroring the
/// hub's pad_totp_password: SHA-256("qcopy-pair-v1:" + totp ascii).
Uint8List deriveSpake2Password(String totp6) {
  return _sha256(utf8.encode('qcopy-pair-v1:$totp6'));
}
