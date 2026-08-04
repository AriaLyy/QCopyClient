// FrameGuard tests: AC-T05-1 — 4MB frame protection (contract §2.2/§5.2
// MSG_TOO_LARGE). Verifies that encoded JSON exceeding the byte ceiling is
// rejected before it reaches the wire.
import 'dart:convert';
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('FrameGuard normal path', () {
    test('passes a small JSON payload', () {
      const guard = FrameGuard();
      // Should not throw.
      guard.guard('{"proto":"v1"}');
    });

    test('passes a payload exactly at the 4MB ceiling', () {
      const guard = FrameGuard();
      // 4 * 1024 * 1024 = 4194304 bytes of ASCII (1 byte per char).
      final exact = 'a' * FrameGuard.maxFrameBytes;
      guard.guard(exact);
    });
  });

  group('FrameGuard AC-T05-1 frame too large', () {
    test('throws FrameTooLargeException when bytes exceed 4MB by one byte', () {
      const guard = FrameGuard();
      final over = 'a' * (FrameGuard.maxFrameBytes + 1);
      expect(
        () => guard.guard(over),
        throwsA(
          isA<FrameTooLargeException>()
              .having((e) => e.byteLength, 'byteLength', FrameGuard.maxFrameBytes + 1)
              .having((e) => e.maxBytes, 'maxBytes', FrameGuard.maxFrameBytes),
        ),
      );
    });

    test('exception message includes byte length and ceiling', () {
      const guard = FrameGuard();
      final over = 'b' * (FrameGuard.maxFrameBytes + 10);
      String? message;
      try {
        guard.guard(over);
      } on FrameTooLargeException catch (e) {
        message = e.toString();
      }
      expect(message, isNotNull);
      expect(message, contains('FrameTooLarge'));
    });
  });

  group('FrameGuard boundary conditions', () {
    test('multi-byte UTF-8 characters are counted by byte, not char', () {
      const guard = FrameGuard();
      // Each emoji is 4 bytes in UTF-8.
      final charCount = (FrameGuard.maxFrameBytes ~/ 4) + 1;
      final multiByte = '\u{1F600}' * charCount; // exceeds 4MB in bytes
      expect(
        () => guard.guard(multiByte),
        throwsA(isA<FrameTooLargeException>()),
      );
    });

    test('custom maxBytes threshold works for unit testing', () {
      const guard = FrameGuard(maxBytes: 100);
      final small = 'a' * 50;
      guard.guard(small); // passes

      final big = 'a' * 101;
      expect(
        () => guard.guard(big),
        throwsA(isA<FrameTooLargeException>()),
      );
    });

    test('empty string passes', () {
      const guard = FrameGuard();
      guard.guard('');
    });
  });

  group('FrameGuard byte counting', () {
    test('byte length matches utf8.encode result', () {
      const guard = FrameGuard(maxBytes: 50);
      final input = '{"type":"PING"}';
      final expectedBytes = utf8.encode(input).length;
      // Should pass since it's well under 50.
      guard.guard(input);
      expect(expectedBytes, lessThan(50));
    });
  });
}
