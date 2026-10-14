// Isolate which SPAKE2 step diverges from the RustCrypto crate.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:qcopy_sync/domain/crypto/spake2_ed25519.dart';
import 'package:test/test.dart';

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('hash_to_scalar("password") matches crate vector', () {
    final scalar = hashToScalarForTest(utf8.encode('password'));
    // crate test_password_to_scalar: decimal 3515301705789368674385125653994241092664323519848410154015274772661223168839
    // little-endian 32B (from the crate's println): compute from decimal.
    final expected = BigInt.parse(
        '3515301705789368674385125653994241092664323519848410154015274772661223168839',
        radix: 10);
    expect(scalar, expected);
  });

  test('base point compresses to the crate vector', () {
    // crate test_serialize_basepoint: 5866666666666666666666666666666666666666666666666666666666666666
    final bx = BigInt.parse(
        '15112221349535400772501151409588531511454012693041857206046113283949847762202',
        radix: 10);
    final by = BigInt.parse(
        '46316835694926478169428394003475163141307993866256225615783033603165251855960',
        radix: 10);
    expect(_hex(compressXYForTest(bx, by)),
        '5866666666666666666666666666666666666666666666666666666666666666');
  });

  test('M constant round-trips', () {
    const m = [
      0x15, 0xcf, 0xd1, 0x8e, 0x38, 0x59, 0x52, 0x98, 0x2b, 0x6a, 0x8f, 0x8c, 0x78, 0x54,
      0x96, 0x3b, 0x58, 0xe3, 0x43, 0x88, 0xc8, 0xe6, 0xda, 0xe8, 0x91, 0xdb, 0x75, 0x64,
      0x81, 0xa0, 0x23, 0x12,
    ];
    expect(_hex(decompressCompressForTest(m)), _hex(m));
  });

  test('N constant round-trips', () {
    const n = [
      0xf0, 0x4f, 0x2e, 0x7e, 0xb7, 0x34, 0xb2, 0xa8, 0xf8, 0xb4, 0x72, 0xea, 0xf9, 0xc3,
      0xc6, 0x32, 0x57, 0x6a, 0xc6, 0x4a, 0xea, 0x65, 0x0b, 0x49, 0x6a, 0x8a, 0x20, 0xff,
      0x00, 0xe5, 0x83, 0xc3,
    ];
    expect(_hex(decompressCompressForTest(n)), _hex(n));
  });
}
