// T-07 RED: contract tests for RestSigner (REST signature header X-QCopy-Sig).
//
// Seam under test: the public `RestSigner.sign` contract. We mock
// [KeyStoreInterface] with a capturing fake that (a) records the exact bytes
// handed to `sign()` and (b) returns a fixed base64 signature. This lets us
// assert the canonical-string concatenation INDEPENDENTLY of how the signer
// builds it (no tautology): we reconstruct the expected canonical string from
// the header values the signer emitted and compare it to what the keystore
// actually received.
//
// Covers:
// - AC-T07-1: canonical_str = "${method}\n${path}\n${ts}\n${nonce}\n${body_sha256_hex}"
//   method uppercase (GET/POST/DELETE/PUT), path includes query string.
// - AC-T07-2: injects X-QCopy-Device / X-QCopy-Ts(unix_ms) /
//   X-QCopy-Nonce(16-byte hex) / X-QCopy-Sig(base64).
// - AC-T07-3: empty body => body_sha256_hex = sha256("").
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('RestSigner', () {
    late CapturingKeyStore keystore;
    late RestSigner signer;

    setUp(() {
      // A fixed, valid base64 string ('test' => 'dGVzdA==').
      keystore = CapturingKeyStore('dGVzdA==');
      signer = RestSigner(deviceId: 'device-007');
    });

    test('AC-T07-1: canonical orders method/path/query/ts/nonce/bodySha '
        '(hub BR-P07: sorted query line, method uppercased)', () async {
      final headers = await signer.sign(
        // Deliberately lowercase to prove the signer uppercases it.
        method: 'post',
        pathWithQuery: '/api/files/upload?foo=bar&baz=qux',
        bodySha256Hex: 'abc123def456',
        keystore: keystore,
      );

      // Reconstruct the expected canonical string from the emitted headers,
      // then compare to what the keystore was asked to sign. The query line
      // carries the raw pairs sorted by key (baz < foo).
      final ts = headers['X-QCopy-Ts']!;
      final nonce = headers['X-QCopy-Nonce']!;
      final expectedCanonical =
          'POST\n/api/files/upload\nbaz=qux&foo=bar\n$ts\n$nonce\nabc123def456';

      expect(keystore.capturedChallenge, isNotNull);
      final captured = utf8.decode(keystore.capturedChallenge!);
      expect(captured, expectedCanonical);
    });

    test('AC-T07-1: all four HTTP verbs are uppercased', () async {
      for (final verb in ['get', 'post', 'delete', 'put']) {
        keystore.reset();
        await signer.sign(
          method: verb,
          pathWithQuery: '/x',
          bodySha256Hex: 'h',
          keystore: keystore,
        );
        // Resulting headers are not asserted here; this test only verifies
        // the method verb is uppercased inside the signed canonical string.
        final captured = utf8.decode(keystore.capturedChallenge!);
        expect(
          captured.startsWith('${verb.toUpperCase()}\n'),
          isTrue,
          reason: '$verb should be uppercased to ${verb.toUpperCase()}',
        );
      }
    });

    test('AC-T07-1: path with no query string is preserved verbatim', () async {
      final headers = await signer.sign(
        method: 'GET',
        pathWithQuery: '/api/files/abc/download',
        bodySha256Hex: '0',
        keystore: keystore,
      );
      final ts = headers['X-QCopy-Ts']!;
      final nonce = headers['X-QCopy-Nonce']!;
      final captured = utf8.decode(keystore.capturedChallenge!);
      expect(
        captured,
        'GET\n/api/files/abc/download\n\n$ts\n$nonce\n0',
      );
    });

    test('AC-T07-2: injects all four headers with correct formats', () async {
      final before = DateTime.now().millisecondsSinceEpoch;
      final headers = await signer.sign(
        method: 'GET',
        pathWithQuery: '/api/files/k/download',
        bodySha256Hex: 'deadbeef',
        keystore: keystore,
      );
      final after = DateTime.now().millisecondsSinceEpoch;

      // Header presence.
      expect(headers.containsKey('X-QCopy-Device'), isTrue);
      expect(headers.containsKey('X-QCopy-Ts'), isTrue);
      expect(headers.containsKey('X-QCopy-Nonce'), isTrue);
      expect(headers.containsKey('X-QCopy-Sig'), isTrue);

      // X-QCopy-Device: the injected device id.
      expect(headers['X-QCopy-Device'], 'device-007');

      // X-QCopy-Ts: unix_ms, numeric, within the call window.
      final ts = int.parse(headers['X-QCopy-Ts']!);
      expect(ts, greaterThanOrEqualTo(before));
      expect(ts, lessThanOrEqualTo(after));

      // X-QCopy-Nonce: 16 bytes hex = 32 lowercase hex chars.
      final nonce = headers['X-QCopy-Nonce']!;
      expect(nonce.length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(nonce), isTrue);

      // X-QCopy-Sig: the algorithm-tagged form the hub parses
      // (`ed25519:` prefix + standard base64).
      final sig = headers['X-QCopy-Sig']!;
      expect(sig.startsWith('ed25519:'), isTrue);
      expect(() => base64Decode(sig.substring('ed25519:'.length)),
          returnsNormally);
    });

    test('AC-T07-2: X-QCopy-Sig equals the keystore.sign() return value',
        () async {
      final headers = await signer.sign(
        method: 'DELETE',
        pathWithQuery: '/api/history/1',
        bodySha256Hex: 'x',
        keystore: keystore,
      );
      expect(headers['X-QCopy-Sig'], 'ed25519:dGVzdA==');
    });

    test('AC-T07-2: nonce is unique across successive calls', () async {
      final h1 = await signer.sign(
        method: 'GET',
        pathWithQuery: '/a',
        bodySha256Hex: '1',
        keystore: keystore,
      );
      final h2 = await signer.sign(
        method: 'GET',
        pathWithQuery: '/a',
        bodySha256Hex: '1',
        keystore: keystore,
      );
      expect(h1['X-QCopy-Nonce'], isNot(equals(h2['X-QCopy-Nonce'])));
    });

    test('AC-T07-3: empty body hash equals sha256("") known constant',
        () async {
      // sha256("") computed independently via the T-03 Sha256Hasher.
      final emptyBodyHash = await Sha256Hasher().hashBytes([]);
      expect(
        emptyBodyHash,
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('AC-T07-3: canonical_str embeds the empty-body hash when body is empty',
        () async {
      final emptyBodyHash = await Sha256Hasher().hashBytes([]);
      // Only the side-effect matters here: the keystore captures the signed
      // canonical bytes, which we then inspect.
      await signer.sign(
        method: 'POST',
        pathWithQuery: '/api/files/upload',
        bodySha256Hex: emptyBodyHash,
        keystore: keystore,
      );
      final captured = utf8.decode(keystore.capturedChallenge!);
      // The canonical string must end with the empty-body hash on its last
      // line, proving an empty body flows through as sha256("").
      expect(captured.endsWith('\n$emptyBodyHash'), isTrue);
    });
  });
}

/// Capturing fake [KeyStoreInterface] for testing.
///
/// Records the challenge bytes passed to [sign] into [capturedChallenge] and
/// returns a fixed base64 [signature], so tests can assert the canonical
/// string independently of real cryptography. Only the `sign` method is
/// exercised by RestSigner; the other two methods are stubbed.
class CapturingKeyStore implements KeyStoreInterface {
  /// The exact bytes handed to the last `sign()` call, or null before any call.
  List<int>? capturedChallenge;

  final String _signature;

  CapturingKeyStore(this._signature);

  /// Clears the captured challenge so the same instance can be reused.
  void reset() => capturedChallenge = null;

  @override
  Future<String> sign(List<int> challenge) async {
    capturedChallenge = List<int>.from(challenge);
    return _signature;
  }

  @override
  Future<String> generateKeyPair() async =>
      throw UnimplementedError('not used by RestSigner');

  @override
  Future<String?> getPublicKey() async =>
      throw UnimplementedError('not used by RestSigner');
}
