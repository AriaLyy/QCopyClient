// ignore_for_file: avoid_print

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

/// T-03 / AC-T03-1: SHA-256 of a 10 MB payload on desktop must finish
/// under 500 ms (terminal PRD NFR, §3.6).
///
/// This is a benchmark test: it asserts the performance threshold and
/// prints the observed timing for visibility. Timings are environment
/// dependent; the threshold matches the desktop NFR stated in the task.
void main() {
  const hasher = Sha256Hasher();
  const size = 10 * 1024 * 1024; // 10 MB

  test('hashBytes(10MB) completes under 500ms (AC-T03-1)', () async {
    final data = List<int>.filled(size, 0x42, growable: false);

    final sw = Stopwatch()..start();
    final hex = await hasher.hashBytes(data);
    sw.stop();

    expect(hex.length, 64);
    print('  hashBytes(10MB)  -> ${sw.elapsedMilliseconds}ms');
    expect(
      sw.elapsedMilliseconds,
      lessThan(500),
      reason: 'AC-T03-1: 10MB sha256 must be <500ms on desktop',
    );
  });

  test('hashStream(10MB, 64KB chunks) completes under 500ms (AC-T03-1)',
      () async {
    final data = List<int>.filled(size, 0x42, growable: false);
    const chunk = 64 * 1024;

    // Pre-materialize 64 KB slices; Stream.fromIterable emits on listen and
    // auto-completes (avoids the close-before-listen deadlock of a manual
    // StreamController).
    final chunks = <List<int>>[
      for (var i = 0; i < size; i += chunk)
        data.sublist(i, i + chunk > size ? size : i + chunk),
    ];

    final sw = Stopwatch()..start();
    final hex = await hasher.hashStream(Stream<List<int>>.fromIterable(chunks));
    sw.stop();

    expect(hex.length, 64);
    print('  hashStream(10MB) -> ${sw.elapsedMilliseconds}ms');
    expect(
      sw.elapsedMilliseconds,
      lessThan(500),
      reason: 'AC-T03-1: 10MB streaming sha256 must be <500ms on desktop',
    );
  });
}
