// T-30 (chat-draft revision, 2026-10 assistant redesign): tests for the
// instant-read DI wiring + the composer draft state.
//
// Seams under test:
//   * resumeClipReaderProvider — assembles ResumeClipReaderImpl from the
//     T-26 clipboard seam and the kernel LocalStore (proved end-to-end with
//     a REAL AndroidClipboard over the mocked platform channel: reading the
//     clipboard text must come back as a composer DRAFT, never a push).
//   * appLifecycleObserverProvider (+ the nullable degradation wrapper) —
//     resident lifecycle observer wired to the reader, disposed with the
//     container.
//   * composerDraftProvider — the chat "draft" state: carries each accepted
//     clipboard text with a monotonic sequence so the composer can fill its
//     text field; duplicates and empty reads change nothing; and no
//     Toast/SnackBar feedback is ever presented (the subtle in-composer
//     hint is the whole feedback — sending happens only on user tap).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_clipboard.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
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

/// Scriptable ResumeClipReader double (the reader never pushes in the
/// draft contract — the only method is readDraft).
class _FakeReader implements ResumeClipReader {
  int calls = 0;

  ResumeReadResult result =
      const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);

  @override
  Future<ResumeReadResult> readDraft() async {
    calls++;
    return result;
  }
}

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
    testWidgets('assembles a working reader from the T-26 clipboard seam + '
        'the kernel LocalStore (end-to-end over the platform channel)',
        (tester) async {
      mockClipboard('assembled by the provider graph');

      final localStore = _FakeLocalStore();
      final container = ProviderContainer(
        overrides: [
          clipboardProvider.overrideWithValue(AndroidClipboard()),
          syncLocalStoreProvider.overrideWithValue(localStore),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(resumeClipReaderProvider).readDraft();

      // The clipboard read came through AndroidClipboard.readLatest; the
      // text is NOT pushed anywhere — it comes back as a composer draft.
      expect(result.outcome, ResumeReadOutcome.draftReady);
      expect(result.draftText, 'assembled by the provider graph');
      expect(result.sha256, isNotNull);
      expect(localStore.items, isEmpty);
    });

    testWidgets('degrades to duplicate when the hub already has the text '
        '(server latest proxied by the local most-recent item)',
        (tester) async {
      mockClipboard('already known');

      final localStore = _FakeLocalStore();
      final hash =
          await const Sha256Hasher().hashBytes('already known'.codeUnits);
      await localStore.upsert(RecentItem(
        dedupHash: hash,
        type: ClipItemType.text,
        payload: 'already known',
        serverTs: 10,
        clientTs: 10,
      ));
      final container = ProviderContainer(
        overrides: [
          clipboardProvider.overrideWithValue(AndroidClipboard()),
          syncLocalStoreProvider.overrideWithValue(localStore),
        ],
      );
      addTearDown(container.dispose);

      final result =
          await container.read(resumeClipReaderProvider).readDraft();

      expect(result.outcome, ResumeReadOutcome.duplicate);
      expect(result.draftText, isNull);
    });

    test('resolves a ResumeClipReader (interface contract)', () {
      mockClipboard(null);
      final container = ProviderContainer(
        overrides: [
          clipboardProvider.overrideWithValue(AndroidClipboard()),
          syncLocalStoreProvider.overrideWithValue(_FakeLocalStore()),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(resumeClipReaderProvider),
          isA<ResumeClipReader>());
    });

    test('the nullable wrapper degrades to null when the reader seam '
        'cannot resolve (store not loaded — never crashes the composer)',
        () {
      final container = ProviderContainer(
        overrides: [
          clipboardProvider.overrideWithValue(AndroidClipboard()),
          // loadedLocalStoreProvider stays null → syncLocalStoreProvider
          // throws → the observer cannot resolve.
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(appLifecycleObserverOrNullProvider), isNull);
      expect(container.read(composerDraftProvider), isNull);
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

  group('composerDraftProvider (the chat draft feed)', () {
    testWidgets('a draftReady read fills the draft with a monotonic '
        'sequence; the draft never sends by itself', (tester) async {
      final reader = _FakeReader()
        ..result = const ResumeReadResult(
          outcome: ResumeReadOutcome.draftReady,
          sha256: 'hash-1',
          draftText: 'fill the composer with me',
        );
      final container = ProviderContainer(
        overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
      );
      addTearDown(container.dispose);
      container.read(appLifecycleObserverProvider);
      // Activate the draft BEFORE the first read — the composer keeps it
      // watched in production, and the drafts feed is a hot stream.
      expect(container.read(composerDraftProvider), isNull);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      final first = container.read(composerDraftProvider);
      expect(first, isNotNull);
      expect(first!.text, 'fill the composer with me');
      expect(first.sequence, 1);

      // A second accepted read advances the sequence so the composer can
      // distinguish repeated equal drafts (each fill is a fresh event).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      final second = container.read(composerDraftProvider);
      expect(second!.text, 'fill the composer with me');
      expect(second.sequence, 2);
    });

    testWidgets('duplicates and empty reads leave the draft untouched',
        (tester) async {
      final reader = _FakeReader()
        ..result =
            const ResumeReadResult(outcome: ResumeReadOutcome.duplicate);
      final container = ProviderContainer(
        overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
      );
      addTearDown(container.dispose);
      container.read(appLifecycleObserverProvider);
      // Same activation ordering as production (composer watches the draft).
      expect(container.read(composerDraftProvider), isNull);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(container.read(composerDraftProvider), isNull);
    });

    testWidgets('no Toast/SnackBar is ever presented on a draft fill '
        '(the subtle in-composer hint is the whole feedback)', (tester) async {
      final reader = _FakeReader()
        ..result = const ResumeReadResult(
          outcome: ResumeReadOutcome.draftReady,
          sha256: 'hash-2',
          draftText: 'quiet fill',
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [resumeClipReaderProvider.overrideWithValue(reader)],
          child: MaterialApp(
            home: Scaffold(
              body: const _DraftProbe(),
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

      // The draft state did flip (the fill happened) …
      expect(find.text('draft-1'), findsOneWidget);
      // … and still no SnackBar (or any other Toast surface) was shown.
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}

/// Renders a marker when the composer draft is set (probe widget).
class _DraftProbe extends ConsumerWidget {
  const _DraftProbe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(composerDraftProvider);
    return Text(draft == null ? 'no-draft' : 'draft-${draft.sequence}');
  }
}
