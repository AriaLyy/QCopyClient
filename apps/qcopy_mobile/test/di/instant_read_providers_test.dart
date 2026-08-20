// T-30 RED: tests for the instant-read DI wiring + the A10 staggered-
// entrance hint state.
//
// Seams under test:
//   * resumeClipReaderProvider — assembles ResumeClipReaderImpl from the
//     T-26 clipboard seam, the T-28 session and the kernel LocalStore
//     (proved end-to-end with a REAL offline MobileSyncSession: reading a
//     pushed text must park the payload in that session's queue).
//   * appLifecycleObserverProvider — resident lifecycle observer wired to
//     the reader, disposed with the container.
//   * instantReadHintProvider (AC-T30-3) — the assistant-list animation
//     flag: carries each accepted new item with a monotonic sequence;
//     duplicates change nothing; and no Toast/SnackBar feedback is ever
//     presented (A10: the list animation is the whole feedback).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_clipboard.dart';
import 'package:qcopy_mobile/di/instant_read_providers.dart';
import 'package:qcopy_mobile/di/sync_providers.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_mobile/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// In-memory LocalStore double.
class _FakeLocalStore implements LocalStore {
  final List<RecentItem> items = [];

  @override
  Future<List<RecentItem>> getRecent(int limit) async =>
      List.of(items.take(limit));

  @override
  Future<void> upsert(RecentItem record) async => items.add(record);

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<void> close() async {}
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> generateKeyPair() async => 'pub';

  @override
  Future<String?> getPublicKey() async => null;

  @override
  Future<String> sign(List<int> challenge) async => 'sig';
}

class _FakeFingerprintStore implements FingerprintStore {
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

/// Scriptable ResumeClipReader double.
class _FakeReader implements ResumeClipReader {
  int calls = 0;

  ResumeReadResult result =
      const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);

  @override
  Future<ResumeReadResult> readAndPush() async {
    calls++;
    return result;
  }
}

const _hintItem = RecentItem(
  dedupHash: 'hash-hint',
  type: ClipItemType.text,
  payload: 'animate me in',
  serverTs: 12,
  clientTs: 34,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// Mocks the flutter/platform clipboard channel with [text].
  void mockClipboard(String? text) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return text == null ? null : <String, Object?>{'text': text};
      }
      return null;
    });
  }

  group('resumeClipReaderProvider', () {
    testWidgets('assembles a working reader from the T-26/T-28 seams '
        '(real offline session end-to-end)', (tester) async {
      mockClipboard('assembled by the provider graph');

      final session = MobileSyncSession(
        transportFactory: () => throw StateError('never started'),
        keystore: _FakeKeystore(),
        fingerprintStore: _FakeFingerprintStore(),
        localStore: _FakeLocalStore(),
        deviceId: 'device-di',
        host: 'hub.local',
        port: 8443,
      );
      addTearDown(session.disposeSync);

      final localStore = _FakeLocalStore();
      final container = ProviderContainer(
        overrides: [
          clipboardProvider.overrideWithValue(AndroidClipboard()),
          syncSessionConfigProvider.overrideWithValue(
            const SyncSessionConfig(
                deviceId: 'device-di', host: 'hub.local', port: 8443),
          ),
          syncLocalStoreProvider.overrideWithValue(localStore),
          syncSessionProvider.overrideWithValue(session),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(resumeClipReaderProvider).readAndPush();

      // Push went through the real (offline) session → queued there; the
      // clipboard read came through AndroidClipboard; the store stayed
      // untouched (offline items are not listed locally).
      expect(result.outcome, ResumeReadOutcome.queuedOffline);
      expect(result.sha256, isNotNull);
      expect(session.pendingQueueLength, 1);
      expect(localStore.items, isEmpty);
    });

    test('resolves a ResumeClipReader (interface contract)', () {
      mockClipboard(null);
      final session = MobileSyncSession(
        transportFactory: () => throw StateError('never started'),
        keystore: _FakeKeystore(),
        fingerprintStore: _FakeFingerprintStore(),
        localStore: _FakeLocalStore(),
        deviceId: 'device-di',
        host: 'hub.local',
        port: 8443,
      );
      final container = ProviderContainer(
        overrides: [
          clipboardProvider.overrideWithValue(AndroidClipboard()),
          syncSessionConfigProvider.overrideWithValue(
            const SyncSessionConfig(
                deviceId: 'device-di', host: 'hub.local', port: 8443),
          ),
          syncLocalStoreProvider.overrideWithValue(_FakeLocalStore()),
          syncSessionProvider.overrideWithValue(session),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(session.disposeSync);

      expect(container.read(resumeClipReaderProvider),
          isA<ResumeClipReader>());
    });
  });

  group('appLifecycleObserverProvider', () {
    testWidgets('constructs a binding-registered observer wired to the '
        'reader; container disposal detaches it', (tester) async {
      final reader = _FakeReader();
      final container = ProviderContainer(
        overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
      );

      // Resolving constructs + registers the observer with the binding.
      container.read(appLifecycleObserverProvider);
      await tester.pump();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(reader.calls, 1);

      // Disposing the container unregisters the observer: a later resumed
      // reads nothing.
      container.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(reader.calls, 1);
    });
  });

  group('AC-T30-3: instantReadHintProvider (assistant-list animation flag)',
      () {
    testWidgets('an accepted push flags the new item with a monotonic '
        'sequence for the staggered entrance', (tester) async {
      final reader = _FakeReader()
        ..result = const ResumeReadResult(
          outcome: ResumeReadOutcome.pushed,
          newItem: _hintItem,
        );
      final container = ProviderContainer(
        overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
      );
      addTearDown(container.dispose);
      container.read(appLifecycleObserverProvider);
      // Activate the hint BEFORE the first read — the assistant list keeps
      // it watched in production, and the newItems feed is a hot stream.
      expect(container.read(instantReadHintProvider), isNull);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      final first = container.read(instantReadHintProvider);
      expect(first, isNotNull);
      expect(first!.item, _hintItem);
      expect(first.sequence, 1);

      // A second accepted push advances the sequence so the list can
      // distinguish repeated equal items.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      final second = container.read(instantReadHintProvider);
      expect(second!.item, _hintItem);
      expect(second.sequence, 2);
    });

    testWidgets('duplicates and empty reads leave the hint untouched',
        (tester) async {
      final reader = _FakeReader()
        ..result =
            const ResumeReadResult(outcome: ResumeReadOutcome.duplicate);
      final container = ProviderContainer(
        overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
      );
      addTearDown(container.dispose);
      container.read(appLifecycleObserverProvider);
      // Same activation ordering as production (list watches the hint).
      expect(container.read(instantReadHintProvider), isNull);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(container.read(instantReadHintProvider), isNull);
    });

    testWidgets('AC-T30-3: no Toast/SnackBar is ever presented on a hit '
        '(A10: the list animation is the whole feedback)', (tester) async {
      final reader = _FakeReader()
        ..result = const ResumeReadResult(
          outcome: ResumeReadOutcome.pushed,
          newItem: _hintItem,
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
          child: MaterialApp(
            home: Scaffold(
              body: const _HintProbe(),
              floatingActionButton: FloatingActionButton(
                onPressed: () {
                  // A feedback surface exists (ScaffoldMessenger mounted) —
                  // the instant-read path simply never uses it.
                  ScaffoldMessenger.of(
                    tester.element(find.byType(Scaffold)),
                  ).showSnackBar(
                    const SnackBar(content: Text('probe')),
                  );
                },
              ),
            ),
          ),
        ),
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // The hint state did flip (the hit happened) …
      expect(find.text('hint-1'), findsOneWidget);
      // … and still no SnackBar (or any other Toast surface) was shown.
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}

/// Renders a marker when the instant-read hint is set (probe widget).
class _HintProbe extends ConsumerWidget {
  const _HintProbe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hint = ref.watch(instantReadHintProvider);
    return Text(hint == null ? 'no-hint' : 'hint-${hint.sequence}');
  }
}

extension on MobileSyncSession {
  /// Test-only synchronous teardown hook (stop without awaiting).
  void disposeSync() {
    unawaited(stop());
  }
}
