// T-30 RED: tests for ResumeClipReaderImpl — the US-T04 instant-read use
// case ("开 App 即读").
//
// Seam under test: ResumeClipReader.readAndPush() (the public use-case
// interface). All collaborators are injected abstractions (DIP): the async
// clipboard read (bound to AndroidClipboard.readLatest in production), the
// kernel LocalStore (server-latest proxy + local list insertion), the push
// function (bound to MobileSyncSession.push) and the kernel DedupGuard.
//
// Covers:
//   * AC-T30-2 — sha256 comparison against the server latest (local most
//     recent item): same hash → no send, new hash → PUSH, empty clipboard →
//     nothing happens; DedupGuard window skip; offline → payload enqueued.
//   * AC-T30-3 (data half) — an accepted push yields the inserted
//     RecentItem for the assistant-list staggered entrance (A10); a
//     duplicate yields none.
//   * v1.1 text-only scope (A-ARCH-3) — non-text snapshots are skipped.
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_mobile/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Minimal KeyStoreInterface double (never used — the session is never
/// started in these tests).
class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> generateKeyPair() async => 'pub';

  @override
  Future<String?> getPublicKey() async => null;

  @override
  Future<String> sign(List<int> challenge) async => 'sig';
}

/// Minimal FingerprintStore double.
class _FakeFingerprintStore implements FingerprintStore {
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

/// In-memory LocalStore double (kernel contract fake).
class _FakeLocalStore implements LocalStore {
  final List<RecentItem> items = [];

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [...items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList(growable: false);
  }

  @override
  Future<void> upsert(RecentItem record) async {
    items.removeWhere((i) => i.dedupHash == record.dedupHash);
    items.add(record);
  }

  @override
  Future<void> delete(String dedupHash) async =>
      items.removeWhere((i) => i.dedupHash == dedupHash);

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<void> close() async {}
}

/// Scriptable test double for one instant-read pipeline.
class _Harness {
  _Harness({this.now = _fixedNow, DedupGuard? dedupGuard})
      : dedupGuard = dedupGuard ?? DedupGuard(now: now);

  static DateTime _fixedNow() => DateTime.fromMillisecondsSinceEpoch(0);

  /// Injectable wall clock shared by the reader's dedup guard.
  DateTime Function() now;

  /// Clipboard text reported by the read seam; null = empty clipboard.
  String? systemText;

  /// When set, the clipboard read throws (AC exception: read failure).
  Object? readError;

  /// Pushed payloads, in call order.
  final pushedPayloads = <PushClipPayload>[];

  /// Scripted push outcome; when it throws, that exception surfaces.
  Object Function()? pushScript = () =>
      const PushClipResult(accepted: true, duplicate: false, serverTs: 42);

  final localStore = _FakeLocalStore();
  final DedupGuard dedupGuard;
  int clientTs = 1700000000000;

  ResumeClipReaderImpl build() {
    return ResumeClipReaderImpl(
      readLatest: () async {
        final error = readError;
        if (error != null) throw error;
        final text = systemText;
        if (text == null) return null;
        return ClipboardSnapshot(text: text);
      },
      localStore: localStore,
      push: (payload) async {
        pushedPayloads.add(payload);
        final script = pushScript!;
        final outcome = script();
        if (outcome is PushClipResult) return outcome;
        throw outcome as PushClipException;
      },
      dedupGuard: dedupGuard,
      deviceId: 'device-1',
      sourceApp: 'qcopy-mobile',
      nowEpochMs: () => clientTs,
    );
  }
}

void main() {
  group('ResumeClipReaderImpl', () {
    test('implements the ResumeClipReader interface (DI contract)', () {
      expect(_Harness().build(), isA<ResumeClipReader>());
    });

    group('AC-T30-2: sha256 dedup against server latest then PUSH', () {
      test('pushes new content when the hash differs from the latest item',
          () async {
        final h = _Harness();
        h.localStore.upsert(const RecentItem(
          dedupHash: 'older-hash',
          type: ClipItemType.text,
          payload: 'older',
          serverTs: 10,
          clientTs: 10,
        ));
        h.systemText = 'fresh mobile text';

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.pushed);
        expect(h.pushedPayloads, hasLength(1));
        final payload = h.pushedPayloads.single;
        expect(payload.type, ClipType.text);
        expect(payload.body.text, 'fresh mobile text');
        expect(payload.sourceDevice, 'device-1');
        expect(payload.sourceApp, 'qcopy-mobile');
        expect(payload.clientTs, 1700000000000);
        // dedup_hash must be the real sha256 of the utf8 text (contract
        // §4.3.1) — computed independently here as the expected literal
        // source of truth.
        final expectedHash = await const Sha256Hasher()
            .hashBytes('fresh mobile text'.codeUnits);
        expect(payload.dedupHash, expectedHash);
        expect(result.sha256, expectedHash);
      });

      test('does not send when the hash equals the latest item (same hash '
          'not sent)', () async {
        final h = _Harness();
        final hash = await const Sha256Hasher()
            .hashBytes('already synced'.codeUnits);
        await h.localStore.upsert(RecentItem(
          dedupHash: hash,
          type: ClipItemType.text,
          payload: 'already synced',
          serverTs: 10,
          clientTs: 10,
        ));
        h.systemText = 'already synced';

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.duplicate);
        expect(result.sha256, hash);
        expect(h.pushedPayloads, isEmpty);
      });

      test('does nothing when the clipboard is empty (empty clipboard not '
          'moved)', () async {
        final h = _Harness()..systemText = null;

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.emptyClipboard);
        expect(h.pushedPayloads, isEmpty);
        expect(h.localStore.items, isEmpty);
      });

      test('does nothing for an empty-string clipboard (boundary)', () async {
        final h = _Harness()..systemText = '';

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.emptyClipboard);
        expect(h.pushedPayloads, isEmpty);
      });

      test('pushes when the local list is empty (boundary: first item ever)',
          () async {
        final h = _Harness()..systemText = 'the very first clip';

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.pushed);
        expect(h.pushedPayloads, hasLength(1));
      });

      test('skips when the hash is inside the DedupGuard window '
          '(anti-loop, BR-T02)', () async {
        final h = _Harness()..systemText = 'loop guarded';
        final hash =
            await const Sha256Hasher().hashBytes('loop guarded'.codeUnits);
        h.dedupGuard.markSeen(hash);

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.duplicate);
        expect(h.pushedPayloads, isEmpty);
      });

      test('second read of the same text after a push is a duplicate '
          '(steady-state dedup)', () async {
        final h = _Harness()..systemText = 'read me twice';
        final reader = h.build();

        final first = await reader.readAndPush();
        expect(first.outcome, ResumeReadOutcome.pushed);

        final second = await reader.readAndPush();
        expect(second.outcome, ResumeReadOutcome.duplicate);
        expect(h.pushedPayloads, hasLength(1));
      });

      test('a duplicate is skipped again after the dedup window expires',
          () async {
        var clock = DateTime.fromMillisecondsSinceEpoch(0);
        final h = _Harness(now: () => clock)..systemText = 'window passes';
        final reader = h.build();

        expect((await reader.readAndPush()).outcome, ResumeReadOutcome.pushed);
        clock = clock.add(const Duration(seconds: 30));

        // The local latest now holds the item, so even past the guard window
        // the duplicate is caught by the hash comparison.
        final second = await reader.readAndPush();
        expect(second.outcome, ResumeReadOutcome.duplicate);
        expect(h.pushedPayloads, hasLength(1));
      });
    });

    group('AC-T30-2: v1.1 text-only scope (A-ARCH-3)', () {
      test('skips a non-text snapshot without pushing', () async {
        final reader = ResumeClipReaderImpl(
          readLatest: () async =>
              const ClipboardSnapshot(imageBytes: [1, 2, 3]),
          localStore: _FakeLocalStore(),
          push: (p) async => throw 'must not be called',
          dedupGuard: DedupGuard(),
          deviceId: 'device-1',
          sourceApp: 'qcopy-mobile',
        );

        final result = await reader.readAndPush();

        expect(result.outcome, ResumeReadOutcome.unsupportedContent);
      });
    });

    group('AC exception: clipboard read failure', () {
      test('surfaces readFailed and pushes nothing', () async {
        final h = _Harness()..readError = Exception('clipboard read failed');

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.readFailed);
        expect(h.pushedPayloads, isEmpty);
        expect(h.localStore.items, isEmpty);
      });
    });

    group('AC-T30-2 exception: offline at instant-read time (queued)', () {
      test('reports queuedOffline and does not touch the local list',
          () async {
        final h = _Harness()..systemText = 'offline clip';
        h.pushScript = () => throw const PushClipException(code: 'OFFLINE');

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.queuedOffline);
        expect(result.sha256, isNotNull);
        expect(h.localStore.items, isEmpty);
      });

      test('treats a mid-push stream close the same as offline '
          '(STREAM_CLOSED, BR-T07)', () async {
        final h = _Harness()..systemText = 'dying connection';
        h.pushScript =
            () => throw const PushClipException(code: 'STREAM_CLOSED');

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.queuedOffline);
      });

      test('end-to-end with a real offline MobileSyncSession: the payload '
          'lands in the session offline queue', () async {
        final session = MobileSyncSession(
          transportFactory: () => throw StateError('never started'),
          keystore: _FakeKeystore(),
          fingerprintStore: _FakeFingerprintStore(),
          localStore: _FakeLocalStore(),
          deviceId: 'device-1',
          host: 'hub.local',
          port: 8443,
        );
        final h = _Harness()..systemText = 'queued while offline';
        final reader = ResumeClipReaderImpl(
          readLatest: () async => const ClipboardSnapshot(text: 'queued '
              'while offline'),
          localStore: h.localStore,
          push: session.push,
          dedupGuard: DedupGuard(),
          deviceId: 'device-1',
          sourceApp: 'qcopy-mobile',
        );

        final result = await reader.readAndPush();

        expect(result.outcome, ResumeReadOutcome.queuedOffline);
        expect(session.pendingQueueLength, 1);
        expect(h.localStore.items, isEmpty);
      });

      test('collapses a rapid re-read of the same text inside the dedup '
          'window (no duplicate queueing)', () async {
        final h = _Harness()..systemText = 'toggled fast';
        h.pushScript = () => throw const PushClipException(code: 'OFFLINE');

        final reader = h.build();
        await reader.readAndPush();
        final second = await reader.readAndPush();

        expect(second.outcome, ResumeReadOutcome.duplicate);
        expect(h.pushedPayloads, hasLength(1));
      });
    });

    group('AC exception: business rejection from the hub', () {
      test('surfaces pushRejected for QUOTA_EXCEEDED without queueing',
          () async {
        final h = _Harness()..systemText = 'too much';
        h.pushScript =
            () => throw const PushClipException(code: 'QUOTA_EXCEEDED');

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.pushRejected);
        expect(result.reason, 'QUOTA_EXCEEDED');
        expect(h.localStore.items, isEmpty);
      });
    });

    group('AC-T30-3: new-item data for the assistant list (A10)', () {
      test('an accepted push yields the inserted RecentItem', () async {
        final h = _Harness()..systemText = 'animate me';
        h.pushScript = () => const PushClipResult(
            accepted: true, duplicate: false, serverTs: 4242);

        final result = await h.build().readAndPush();

        final item = result.newItem;
        expect(item, isNotNull);
        expect(item!.type, ClipItemType.text);
        expect(item.payload, 'animate me');
        expect(item.serverTs, 4242);
        expect(item.clientTs, 1700000000000);
        expect(item.sourceDevice, 'device-1');
        expect(item.sourceApp, 'qcopy-mobile');
        // 入列: the item is persisted locally so the next resume dedups
        // against it even across restarts.
        expect(h.localStore.items, contains(item));
      });

      test('a hub DUP_PUSH ack is a duplicate: persisted but no new-item '
          'hint (no animation)', () async {
        final h = _Harness()..systemText = 'hub knows it';
        h.pushScript = () => const PushClipResult(
            accepted: false, duplicate: true, serverTs: 99, code: 'DUP_PUSH');

        final result = await h.build().readAndPush();

        expect(result.outcome, ResumeReadOutcome.duplicate);
        expect(result.newItem, isNull);
        expect(result.pushResult?.duplicate, isTrue);
        expect(h.localStore.items, hasLength(1));
      });

      test('the pushed hash is marked seen for broadcast-loop suppression '
          '(BR-T02)', () async {
        final h = _Harness()..systemText = 'mark me';
        final hash =
            await const Sha256Hasher().hashBytes('mark me'.codeUnits);

        await h.build().readAndPush();

        expect(h.dedupGuard.shouldSkip(hash), isTrue);
      });
    });
  });
}
