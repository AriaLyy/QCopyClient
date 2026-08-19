// T-26 RED: contract tests for AndroidClipboard — the Flutter Clipboard
// adapter for Android.
//
// Seam under test: AndroidClipboard (the kernel [ClipboardInterface]
// implementation). The real Android clipboard is unavailable in `flutter
// test`, so the `flutter/platform` MethodChannel (the channel Flutter's own
// Clipboard API talks to) is mocked via
// TestDefaultBinaryMessengerBinding. This is a platform-channel contract
// test per the mobile test strategy (§9): it pins the exact channel methods
// and arguments the adapter must issue.
//
// Covers AC-T26-3 (writeText writes the system clipboard; readLatest reads
// an async text snapshot — the US-T04/US-T06 precondition) and AC-T26-4
// (changeCount is an empty stream and no background polling Timer is ever
// created — BR-T04 battery rule).
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_clipboard.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Text the mock `flutter/platform` channel reports for
  /// Clipboard.getData; null simulates an empty/non-text clipboard.
  String? systemClipboardText;
  final setDataCalls = <Map<dynamic, dynamic>>[];

  setUp(() {
    systemClipboardText = null;
    setDataCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          setDataCalls.add(call.arguments as Map<dynamic, dynamic>);
          return null;
        case 'Clipboard.getData':
          final text = systemClipboardText;
          return text == null ? null : <String, Object?>{'text': text};
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('AndroidClipboard', () {
    test('implements the kernel ClipboardInterface (DI contract)', () {
      expect(AndroidClipboard(), isA<ClipboardInterface>());
    });

    // -----------------------------------------------------------------
    // AC-T26-3: writeText → system clipboard
    // -----------------------------------------------------------------

    test(
        'AC-T26-3: writeText writes the text to the system clipboard via the '
        'flutter/platform channel',
        () async {
      final clipboard = AndroidClipboard();
      clipboard.writeText('hello from qcopy');

      // The channel call is async; flush microtasks/event queue so the mock
      // handler records the setData invocation.
      await Future<void>.delayed(Duration.zero);

      expect(setDataCalls, hasLength(1));
      expect(setDataCalls.single['text'], 'hello from qcopy');
    });

    test(
        'AC-T26-3: writeText replaces previous clipboard content '
        '(subsequent write wins)',
        () async {
      final clipboard = AndroidClipboard();
      clipboard.writeText('first');
      clipboard.writeText('second');
      await Future<void>.delayed(Duration.zero);

      expect(setDataCalls, hasLength(2));
      expect(setDataCalls.last['text'], 'second');
    });

    test('writeText keeps the kernel void contract (never throws)', () async {
      final clipboard = AndroidClipboard();
      // Even an empty string must be accepted by the void contract.
      clipboard.writeText('');
      await Future<void>.delayed(Duration.zero);
      expect(setDataCalls, hasLength(1));
      expect(setDataCalls.single['text'], '');
    });

    // -----------------------------------------------------------------
    // AC-T26-3: readLatest — async text snapshot read
    // -----------------------------------------------------------------

    test(
        'AC-T26-3: readLatest returns a text snapshot of the current system '
        'clipboard',
        () async {
      systemClipboardText = 'copied elsewhere';
      final clipboard = AndroidClipboard();

      final snapshot = await clipboard.readLatest();

      expect(snapshot, isNotNull);
      expect(snapshot!.text, 'copied elsewhere');
      expect(snapshot.isText, isTrue);
    });

    test(
        'AC-T26-3: readLatest returns null when the clipboard holds no text',
        () async {
      systemClipboardText = null;
      final clipboard = AndroidClipboard();

      expect(await clipboard.readLatest(), isNull);
    });

    test(
        'AC-T26-3: readLatest returns null for an empty-string clipboard '
        '(boundary: no usable content)',
        () async {
      systemClipboardText = '';
      final clipboard = AndroidClipboard();

      expect(await clipboard.readLatest(), isNull);
    });

    // -----------------------------------------------------------------
    // read() — cached snapshot satisfies the synchronous kernel signature
    // (tech doc §5.2: Android read path is readLatest(); read() serves the
    // desktop-shaped contract from the most recent known snapshot)
    // -----------------------------------------------------------------

    test(
        'read returns an empty snapshot before any write or readLatest '
        '(boundary: fresh adapter)',
        () {
      final clipboard = AndroidClipboard();

      final snapshot = clipboard.read();

      expect(snapshot.isEmpty, isTrue);
    });

    test('read returns the last text written through writeText', () async {
      final clipboard = AndroidClipboard();
      clipboard.writeText('cached-write');
      await Future<void>.delayed(Duration.zero);

      expect(clipboard.read().text, 'cached-write');
    });

    test('read returns the snapshot last fetched by readLatest', () async {
      systemClipboardText = 'cached-read';
      final clipboard = AndroidClipboard();
      await clipboard.readLatest();

      expect(clipboard.read().text, 'cached-read');
    });

    test(
        'read cache is cleared when readLatest finds no text (the source of '
        'truth wins over the cache)',
        () async {
      final clipboard = AndroidClipboard();
      clipboard.writeText('stale');
      await Future<void>.delayed(Duration.zero);

      systemClipboardText = null; // system clipboard no longer has text
      expect(await clipboard.readLatest(), isNull);
      expect(clipboard.read().isEmpty, isTrue);
    });

    // -----------------------------------------------------------------
    // AC-T26-4: changeCount is an empty stream with no polling
    // -----------------------------------------------------------------

    test(
        'AC-T26-4: changeCount emits nothing and schedules no Timer over a '
        'long elapse (no background clipboard polling — BR-T04)',
        () {
      fakeAsync((async) {
        final clipboard = AndroidClipboard();
        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);

        // Elapse far beyond any plausible poll interval.
        async.elapse(const Duration(minutes: 10));

        expect(emitted, isEmpty);
        // No Timer (periodic or one-shot) may ever be pending — polling is
        // the desktop design, forbidden on Android for battery.
        expect(async.pendingTimers, isEmpty);
        expect(async.periodicTimerCount, 0);
      });
    });

    test(
        'AC-T26-4: changeCount subscriptions do not throw (multiple '
        'subscribers tolerated)',
        () async {
      final clipboard = AndroidClipboard();
      final first = clipboard.changeCount.listen(expectAsync1((_) {}, count: 0,
          id: 'first must never fire'));
      final second = clipboard.changeCount.listen(expectAsync1((_) {}, count: 0,
          id: 'second must never fire'));

      await Future<void>.delayed(Duration.zero);

      await first.cancel();
      await second.cancel();
    });
  });
}
