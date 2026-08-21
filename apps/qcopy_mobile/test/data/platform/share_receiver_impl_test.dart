// T-29 (AC-T29-2 entry side): ShareReceiverImpl contract tests.
//
// Seam under test: the [ShareReceiver] domain contract (shared /
// consumeColdStart) implemented over receive_sharing_intent. The plugin is
// faked with its own @visibleForTesting hook
// (ReceiveSharingIntent.setMockValues) — no platform channels and no device
// are involved; the on-device share menu is covered by AC-T29-1's manifest
// declarations plus the T-37 checklist.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/share_receiver_impl.dart';
import 'package:qcopy_mobile/domain/seams/share_receiver.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

/// Standing fake for the image-byte reader (avoids real file IO in tests).
class _FakeBytesReader {
  _FakeBytesReader(this.bytes, {this.failFor = const <String>{}});

  final List<int> bytes;

  /// Paths the reader simulates as unreadable.
  final Set<String> failFor;

  Future<List<int>> call(String path) async {
    if (failFor.contains(path)) return const <int>[];
    return bytes;
  }
}

SharedMediaFile _text(String value) =>
    SharedMediaFile(path: value, type: SharedMediaType.text);

SharedMediaFile _image(String path) =>
    SharedMediaFile(path: path, type: SharedMediaType.image, mimeType: 'image/png');

SharedMediaFile _file(String path, {String? mime}) =>
    SharedMediaFile(path: path, type: SharedMediaType.file, mimeType: mime);

void main() {
  setUp(() {
    ReceiveSharingIntent.setMockValues(initialMedia: [], mediaStream: const Stream.empty());
  });

  group('AC-T29-2 ShareReceiverImpl.shared (foreground stream)', () {
    test('maps a text share to SharedText with the shared string', () async {
      final controller = StreamController<List<SharedMediaFile>>.broadcast();
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: controller.stream,
      );
      final receiver = ShareReceiverImpl();
      final received = <SharedContent>[];
      final sub = receiver.shared.listen(received.add);

      controller.add([_text('shared note')]);
      await pumpEventQueue();

      expect(received, hasLength(1));
      expect(received.single, isA<SharedText>());
      expect((received.single as SharedText).text, 'shared note');
      await sub.cancel();
      await controller.close();
    });

    test('maps a single image share to SharedImage with decoded bytes', () async {
      final controller = StreamController<List<SharedMediaFile>>.broadcast();
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: controller.stream,
      );
      final receiver = ShareReceiverImpl(
        readBytes: _FakeBytesReader(const [1, 2, 3, 4]).call,
      );
      final received = <SharedContent>[];
      final sub = receiver.shared.listen(received.add);

      controller.add([_image('/cache/img.png')]);
      await pumpEventQueue();

      final image = received.single as SharedImage;
      expect(image.uri, '/cache/img.png');
      expect(image.bytes, const [1, 2, 3, 4]);
      await sub.cancel();
      await controller.close();
    });

    test('maps a multi-file share to one SharedFiles batch', () async {
      final controller = StreamController<List<SharedMediaFile>>.broadcast();
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: controller.stream,
      );
      final receiver = ShareReceiverImpl();
      final received = <SharedContent>[];
      final sub = receiver.shared.listen(received.add);

      controller.add([
        _file('/cache/a.pdf', mime: 'application/pdf'),
        _file('/cache/b.zip', mime: 'application/zip'),
      ]);
      await pumpEventQueue();

      final files = received.single as SharedFiles;
      expect(files.files.map((f) => f.uri), ['/cache/a.pdf', '/cache/b.zip']);
      expect(files.files.first.name, 'a.pdf');
      await sub.cancel();
      await controller.close();
    });

    test('drops empty batches and empty-text shares (no-op events)', () async {
      final controller = StreamController<List<SharedMediaFile>>.broadcast();
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: controller.stream,
      );
      final receiver = ShareReceiverImpl();
      final received = <SharedContent>[];
      final sub = receiver.shared.listen(received.add);

      controller.add([]);
      controller.add([_text('')]);
      await pumpEventQueue();

      expect(received, isEmpty, reason: 'empty share intents must not reach the pipeline');
      await sub.cancel();
      await controller.close();
    });

    test('a non-text single file (video/url share) maps to SharedFiles', () async {
      final controller = StreamController<List<SharedMediaFile>>.broadcast();
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: controller.stream,
      );
      final receiver = ShareReceiverImpl();
      final received = <SharedContent>[];
      final sub = receiver.shared.listen(received.add);

      controller.add([
        SharedMediaFile(path: '/cache/clip.mp4', type: SharedMediaType.video),
      ]);
      await pumpEventQueue();

      final files = received.single as SharedFiles;
      expect(files.files.single.uri, '/cache/clip.mp4');
      await sub.cancel();
      await controller.close();
    });

    test('an unreadable image degrades to empty bytes (sent on, fails at send-time validation)', () async {
      final controller = StreamController<List<SharedMediaFile>>.broadcast();
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: controller.stream,
      );
      final receiver = ShareReceiverImpl(
        readBytes: _FakeBytesReader(const [9], failFor: {'/cache/gone.png'}).call,
      );
      final received = <SharedContent>[];
      final sub = receiver.shared.listen(received.add);

      controller.add([_image('/cache/gone.png')]);
      await pumpEventQueue();

      expect((received.single as SharedImage).bytes, isEmpty);
      await sub.cancel();
      await controller.close();
    });
  });

  group('AC-T29-2 ShareReceiverImpl.consumeColdStart', () {
    test('returns the cold-start media mapped to domain content', () async {
      ReceiveSharingIntent.setMockValues(
        initialMedia: [_text('cold start text')],
        mediaStream: const Stream.empty(),
      );
      final receiver = ShareReceiverImpl();

      final items = await receiver.consumeColdStart();

      expect(items, hasLength(1));
      expect((items.single as SharedText).text, 'cold start text');
    });

    test('consumes the cold-start payload exactly once (reset)', () async {
      ReceiveSharingIntent.setMockValues(
        initialMedia: [_file('/cache/doc.pdf', mime: 'application/pdf')],
        mediaStream: const Stream.empty(),
      );
      final receiver = ShareReceiverImpl();

      final first = await receiver.consumeColdStart();
      final second = await receiver.consumeColdStart();

      expect(first, hasLength(1));
      expect(second, isEmpty, reason: 'a cold-start share must be drained once');
    });

    test('an empty cold-start payload is an empty list (boundary)', () async {
      ReceiveSharingIntent.setMockValues(
        initialMedia: [],
        mediaStream: const Stream.empty(),
      );
      final receiver = ShareReceiverImpl();

      expect(await receiver.consumeColdStart(), isEmpty);
    });
  });
}
