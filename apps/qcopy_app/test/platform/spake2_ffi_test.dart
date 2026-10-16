// FFI plumbing tests for the SPAKE2 shim.
//
// The crypto itself is proven on the Rust side (native/qcopy_spake2 asserts
// that its C-ABI client and the crate's `start_b` server derive the same key).
// These pin what only Dart can check: message sizes, the A-side marker, error
// propagation, and that a session handle is consumed exactly once — a double
// free would corrupt the heap rather than fail a test.
@TestOn('vm')
library;


import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/spake2_ffi.dart';

FfiSpake2Client? _client;

String? _shimMissing;

void _probe() {
  try {
    _client = FfiSpake2Client();
  } on Spake2ShimException catch (e) {
    _shimMissing = e.message;
  }
}

// New kernel seam takes strings and derives the bytes itself
// (deriveSpake2Password + idA=pairingId + idB=kSpake2IdB).
const String _password = '123456';
const String _pairingId = '30A2D951';

void main() {
  _probe();

  group('FfiSpake2Client', () {
    test('start yields a full A-side message', () {
      final session =
          _client!.start(password: _password, pairingId: _pairingId);
      final message = session.publicKey();

      expect(message, hasLength(33));
      expect(message.first, 'A'.codeUnitAt(0));
    });

    test('every start draws a fresh scalar', () {
      final first =
          _client!.start(password: _password, pairingId: _pairingId).publicKey();
      final second =
          _client!.start(password: _password, pairingId: _pairingId).publicKey();

      expect(first, isNot(equals(second)));
    });

    test('a full-length message from the wrong side is refused', () {
      // SPAKE2 tags each message with a side byte, so an A-side message fed
      // back into an A-side session must be rejected rather than silently
      // deriving a key. Reaching that verdict proves the 33-byte peer buffer
      // really crossed the FFI boundary intact.
      final first = _client!.start(password: _password, pairingId: _pairingId);
      final second = _client!.start(password: _password, pairingId: _pairingId);

      expect(
        () => first.finish(second.publicKey()),
        throwsA(isA<Spake2ShimException>().having(
          (e) => e.message,
          'message',
          contains('code 3'),
        )),
      );
    });

    test('finish refuses a peer message that is not part of the exchange', () {
      final session =
          _client!.start(password: _password, pairingId: _pairingId);

      expect(
        () => session.finish(List<int>.filled(33, 0)),
        throwsA(isA<Spake2ShimException>()),
      );
    });

    test('a session cannot be finished twice', () {
      final session =
          _client!.start(password: _password, pairingId: _pairingId);
      final garbage = List<int>.filled(33, 0);

      expect(() => session.finish(garbage), throwsA(isA<Spake2ShimException>()));
      expect(
        () => session.finish(garbage),
        throwsA(
          isA<Spake2ShimException>().having(
            (e) => e.message,
            'message',
            contains('code 1'),
          ),
        ),
      );
    });
  }, skip: _client == null ? 'SPAKE2 垫片未构建：$_shimMissing' : false);
}
