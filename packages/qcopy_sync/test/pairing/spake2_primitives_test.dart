// Isolated primitive checks for the SPAKE2 file's hand-rolled SHA-256/HMAC/HKDF.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:qcopy_sync/domain/crypto/spake2_ed25519.dart';
import 'package:test/test.dart';

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('SHA-256("abc") matches RFC 6234', () {
    expect(
      _hex(sha256SyncForTest(utf8.encode('abc'))),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });
  test('SHA-256("") matches FIPS vector', () {
    expect(
      _hex(sha256SyncForTest(const [])),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
  });
  test('SHA-256 56-byte boundary vector', () {
    final data = utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq');
    expect(
      _hex(sha256SyncForTest(data)),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    );
  });
  test('HKDF-SHA256 RFC 5869 Test Case 3 (empty salt, spake2 path)', () {
    final ikm = Uint8List.fromList(List<int>.filled(22, 0x0b));
    final okm = hkdfSha256ForTest(ikm, const <int>[], const <int>[], 42);
    expect(
      _hex(okm),
      '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8',
    );
  });
  test('HMAC-SHA256 RFC 4231 Test Case 1', () {
    final key = Uint8List.fromList(List<int>.filled(20, 0x0b));
    expect(
      _hex(hmacSha256ForTest(key, utf8.encode('Hi There'))),
      'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
    );
  });
}
