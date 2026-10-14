import 'dart:typed_data';
import 'package:qcopy_sync/domain/crypto/spake2_ed25519.dart';
import 'package:test/test.dart';
String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
void main() {
  test('B*2 matches affine reference', () {
    final out = Uint8List(32);
    var v = BigInt.two;
    for (var i = 0; i < 32; i++) { out[i] = (v & BigInt.from(255)).toInt(); v = v >> 8; }
    expect(_hex(scalarMulBaseForTest(out)),
        'c9a3f86aae465f0e56513864510f3997561fa2c9e85ea21dc2292309f3cd6022');
  });
}
