// UNVERIFIED-ON-MACOS: contract tests run on the Windows host VM against a
// fake MethodChannel — they pin the Dart-side channel contract (method names,
// argument/return types, snapshot semantics) but prove nothing about the
// native NSPasteboard behaviour, which needs a real macOS build (T-17).
//
// Contract tests for [MacosPasteboardBackend] (T-17 / D-F01).
//
// The channel seam is injected (mirrors how bonsoir_mdns.dart injects its
// browser): a [MethodChannel] subclass overrides invokeMethod, records the
// (method, arguments) pairs, and answers from a scripted handler — no
// platform messenger, no TestWidgetsFlutterBinding.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/macos_pasteboard_backend.dart';

/// Scriptable [MethodChannel] double: records every call, answers via
/// [handler]; a null handler reproduces the "native side missing" case by
/// throwing [MissingPluginException] exactly like the real messenger.
class _FakePasteboardChannel extends MethodChannel {
  _FakePasteboardChannel() : super(kPasteboardChannelName);

  final List<String> calls = [];
  final List<Object?> argLog = [];

  Object? Function(String method, Object? arguments)? handler;

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    calls.add(method);
    argLog.add(arguments as Object?);
    final handler = this.handler;
    if (handler == null) {
      throw MissingPluginException(
          'no handler registered for "$method" (test double)');
    }
    final result = handler(method, arguments);
    if (result is Future<Object?>) return await result as T?;
    return result as T?;
  }

  /// Arguments captured for the first call to [method].
  Object? argsOf(String method) => argLog[calls.indexOf(method)];

  /// How many times [method] was invoked.
  int countOf(String method) =>
      calls.where((m) => m == method).length;
}

void main() {
  group('MacosPasteboardBackend channel contract (T-17)', () {
    test('async surface maps 1:1 onto the channel method names', () async {
      final channel = _FakePasteboardChannel();
      final png = Uint8List.fromList([137, 80, 78, 71]);
      channel.handler = (method, arguments) {
        switch (method) {
          case 'sequenceNumber':
            return 42;
          case 'readText':
            return 'ns-text';
          case 'readImage':
            return png;
          case 'readFilePaths':
            return <String>['/Users/mac/notes.txt'];
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue(); // flush the constructor's priming refresh

      expect(await backend.fetchSequenceNumber(), 42);
      expect(await backend.fetchText(), 'ns-text');
      expect(await backend.fetchImagePng(), png);
      expect(await backend.fetchFilePaths(), <String>['/Users/mac/notes.txt']);

      expect(channel.calls, containsAll(<String>[
        'sequenceNumber',
        'readText',
        'readImage',
        'readFilePaths',
      ]));
    });

    test('roundtrip text: writeText payload + snapshot refresh after write',
        () async {
      final channel = _FakePasteboardChannel();
      String? stored;
      var seq = 1;
      channel.handler = (method, arguments) {
        switch (method) {
          case 'writeText':
            stored = arguments as String;
            seq++; // NSPasteboard changeCount bumps on the app's own write
            return true;
          case 'readText':
            return stored;
          case 'sequenceNumber':
            return seq;
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue();

      expect(await backend.pushText('hello mac'), isTrue);
      expect(channel.argsOf('writeText'), 'hello mac');
      expect(await backend.fetchText(), 'hello mac');
      // The sync facade sees the freshly written value (pushText refreshes).
      expect(backend.text, 'hello mac');
      expect(backend.changeCount, 2);
    });

    test('PasteboardBackend.writeText fires the push asynchronously',
        () async {
      final channel = _FakePasteboardChannel();
      String? stored;
      channel.handler = (method, arguments) {
        switch (method) {
          case 'writeText':
            stored = arguments as String;
            return true;
          case 'readText':
            return stored;
          case 'sequenceNumber':
            return stored == null ? 1 : 2;
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue();

      backend.writeText('async hello'); // sync interface, fire-and-forget
      await pumpEventQueue();

      expect(channel.calls, contains('writeText'));
      expect(channel.argsOf('writeText'), 'async hello');
      expect(backend.text, 'async hello');
    });

    test('null image: readImage null surfaces as null everywhere', () async {
      final channel = _FakePasteboardChannel();
      channel.handler = (method, arguments) {
        switch (method) {
          case 'sequenceNumber':
            return 5;
          case 'readImage':
            return null;
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue();

      expect(await backend.fetchImagePng(), isNull);
      expect(backend.imageBytes, isNull);
      // Text wins the read priority, so the snapshot is still usable.
      expect(backend.changeCount, 5);
    });

    test('writeImage / writeFilePaths send typed payloads', () async {
      final channel = _FakePasteboardChannel();
      final png = Uint8List.fromList([1, 2, 3, 4]);
      channel.handler = (method, arguments) {
        switch (method) {
          case 'writeImage':
          case 'writeFilePaths':
          case 'writeText':
            return true;
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);

      expect(await backend.pushImagePng(png), isTrue);
      expect(channel.argsOf('writeImage'), same(png));
      expect(await backend.pushFilePaths(['/tmp/a', '/tmp/b']), isTrue);
      expect(channel.argsOf('writeFilePaths'), <String>['/tmp/a', '/tmp/b']);
    });

    test('sequence number is monotonic across refreshes; unchanged '
        'sequence skips the content re-fetch', () async {
      final channel = _FakePasteboardChannel();
      var seq = 10;
      channel.handler = (method, arguments) {
        switch (method) {
          case 'sequenceNumber':
            return seq;
          case 'readText':
            return 'content-$seq';
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue(); // priming refresh fetches content once
      expect(backend.changeCount, 10);
      expect(backend.text, 'content-10');
      expect(channel.countOf('readText'), 1);

      seq = 11;
      await backend.refresh();
      expect(backend.changeCount, 11); // grew, never decreased
      expect(backend.text, 'content-11');
      expect(channel.countOf('readText'), 2);

      await backend.refresh(); // same sequence: content NOT re-fetched
      expect(channel.countOf('readText'), 2);
      expect(channel.countOf('sequenceNumber'), greaterThan(2));
    });

    test('filePath picks the first file-URL path of readFilePaths',
        () async {
      final channel = _FakePasteboardChannel();
      channel.handler = (method, arguments) {
        switch (method) {
          case 'sequenceNumber':
            return 3;
          case 'readFilePaths':
            return <String>['/Users/mac/a.txt', '/Users/mac/b.txt'];
          default:
            return null;
        }
      };
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue();

      expect(backend.filePath, '/Users/mac/a.txt');
    });

    test('missing native handler: MissingPluginException degrades to an '
        'empty snapshot without crashing', () async {
      final channel = _FakePasteboardChannel(); // handler == null → throws
      final backend = MacosPasteboardBackend(channel: channel);
      await pumpEventQueue();

      // Getters answer defaults and never throw; every poll tick keeps
      // scheduling refreshes that fail-logged-once (degrade, not crash).
      expect(backend.changeCount, 0);
      expect(backend.text, isNull);
      expect(backend.imageBytes, isNull);
      expect(backend.filePath, isNull);
      expect(backend.changeCount, 0);
      expect(() => backend.writeText('ignored'), returnsNormally);
      await pumpEventQueue();
    });
  });
}
