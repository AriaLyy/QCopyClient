// Cross-check Dart point ops against curve25519-dalek reference values
// (spake2_probe.rs output for the crate's test_asymmetric fixture scalars).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:qcopy_sync/domain/crypto/spake2_ed25519.dart';
import 'package:test/test.dart';

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _le(String hexLe) {
  final out = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    out[i] = int.parse(hexLe.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

void main() {
  const xLe = '25184061a70b1142f1a9f043a52cf7033dc308b5a0a32e42b003ecd59c2ac605';
  const pwLe = '471b4e67302ba4f03b095c8acdfadf9f32977a1baac193085aa11b161b97c507';
  const mCompressed = [
    0x15, 0xcf, 0xd1, 0x8e, 0x38, 0x59, 0x52, 0x98, 0x2b, 0x6a, 0x8f, 0x8c, 0x78, 0x54,
    0x96, 0x3b, 0x58, 0xe3, 0x43, 0x88, 0xc8, 0xe6, 0xda, 0xe8, 0x91, 0xdb, 0x75, 0x64,
    0x81, 0xa0, 0x23, 0x12,
  ];

  test('B*x matches dalek', () {
    expect(
      _hex(scalarMulBaseForTest(_le(xLe))),
      '98347e93da263a7f8ef16063fc31a2637275ffbdf99769408ab98af9778e54e1',
    );
  });

  test('M*pw matches dalek', () {
    expect(
      _hex(scalarMulPointForTest(mCompressed, _le(pwLe))),
      'fba70960cce92676a248f9bf1aa8ce16c12c368079e5201e231d01687c77c03b',
    );
  });

  test('B*x + M*pw matches dalek X', () {
    final bx = scalarMulBaseForTest(_le(xLe));
    final mpw = scalarMulPointForTest(mCompressed, _le(pwLe));
    expect(
      _hex(pointAddForTest(bx, mpw)),
      '6fc960df73c9cf8ed7198b0c9534e2e96a5984bfc5edc023fd24dacf371f2af9',
    );
  });
}
