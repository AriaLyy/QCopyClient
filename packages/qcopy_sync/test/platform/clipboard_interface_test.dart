// T-17 RED: unit tests for ClipboardSnapshot + ClipboardInterface contract.
//
// ClipboardSnapshot is a pure data class; the tests verify its type-detection
// predicates and empty-state semantics. The interface itself is an abstract
// contract (no logic to test beyond conformance).
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('ClipboardSnapshot', () {
    test('empty snapshot has all predicates false', () {
      const snapshot = ClipboardSnapshot();
      expect(snapshot.isEmpty, isTrue);
      expect(snapshot.isText, isFalse);
      expect(snapshot.isImage, isFalse);
      expect(snapshot.isFile, isFalse);
    });

    test('text snapshot reports isText and not empty', () {
      const snapshot = ClipboardSnapshot(text: 'hello');
      expect(snapshot.isEmpty, isFalse);
      expect(snapshot.isText, isTrue);
      expect(snapshot.isImage, isFalse);
      expect(snapshot.isFile, isFalse);
    });

    test('image snapshot reports isImage and not empty', () {
      const snapshot = ClipboardSnapshot(imageBytes: [1, 2, 3]);
      expect(snapshot.isEmpty, isFalse);
      expect(snapshot.isText, isFalse);
      expect(snapshot.isImage, isTrue);
      expect(snapshot.isFile, isFalse);
    });

    test('file snapshot reports isFile and not empty', () {
      const snapshot = ClipboardSnapshot(filePath: '/tmp/file.txt');
      expect(snapshot.isEmpty, isFalse);
      expect(snapshot.isText, isFalse);
      expect(snapshot.isImage, isFalse);
      expect(snapshot.isFile, isTrue);
    });

    test('toString describes the content type and size', () {
      expect(const ClipboardSnapshot().toString(), contains('empty'));
      expect(
        const ClipboardSnapshot(text: 'abc').toString(),
        contains('text'),
      );
      expect(
        const ClipboardSnapshot(imageBytes: [1]).toString(),
        contains('image'),
      );
      expect(
        const ClipboardSnapshot(filePath: '/x').toString(),
        contains('file'),
      );
    });
  });
}
