import 'package:test/test.dart';

// Importing the barrel proves it resolves from any consumer (AC-T01-2).
// If this file compiles, the barrel export is reachable.
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('qcopy_sync skeleton smoke', () {
    test('barrel is importable', () {
      // T-01 only scaffolds the skeleton; no runtime API exists yet.
      // The import above compiling IS the assertion that the barrel works.
      expect(1 + 1, 2);
    });
  });
}
