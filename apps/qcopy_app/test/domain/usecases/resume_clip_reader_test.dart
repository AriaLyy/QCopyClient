// T-30 (chat-draft revision, 2026-10 assistant redesign): tests for
// ResumeClipReaderImpl — the US-T04 instant-read use case ("开 App 即读").
//
// Seam under test: ResumeClipReader.readDraft() (the public use-case
// interface). All collaborators are injected abstractions (DIP): the async
// clipboard read (bound to AndroidClipboard.readLatest in production), the
// kernel LocalStore (server-latest proxy) and the kernel DedupGuard.
//
// Covers:
//   * AC-T30-2 — sha256 comparison against the server latest (local most
//     recent item): same hash → duplicate (no draft), new hash → DRAFT;
//     empty clipboard → nothing happens; DedupGuard window skip.
//   * The draft contract: the reader NEVER pushes and NEVER writes — a
//     fresh text is returned as draftText and leaves the device only when
//     the user taps send in the composer (填充到输入框, not auto-send).
//     The dedup guard stays unmarked and the store untouched until that
//     explicit send.
//   * v1.1 text-only scope (A-ARCH-3) — non-text snapshots are skipped.
//   * AC exception: clipboard read failure surfaces as a value.
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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
  _Harness({DedupGuard? dedupGuard}) : dedupGuard = dedupGuard ?? DedupGuard();

  /// Clipboard text reported by the read seam; null = empty clipboard.
  String? systemText;

  /// When set, the clipboard read throws (AC exception: read failure).
  Object? readError;

  final localStore = _FakeLocalStore();
  final DedupGuard dedupGuard;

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
      dedupGuard: dedupGuard,
    );
  }
}

void main() {
  group('ResumeClipReaderImpl', () {
    test('implements the ResumeClipReader interface (DI contract)', () {
      expect(_Harness().build(), isA<ResumeClipReader>());
    });

    group('AC-T30-2: sha256 dedup against server latest then DRAFT', () {
      test('drafts new content when the hash differs from the latest item',
          () async {
        final h = _Harness();
        await h.localStore.upsert(const RecentItem(
          dedupHash: 'older-hash',
          type: ClipItemType.text,
          payload: 'older',
          serverTs: 10,
          clientTs: 10,
        ));
        h.systemText = 'fresh mobile text';

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.draftReady);
        expect(result.draftText, 'fresh mobile text');
        // dedup_hash must be the real sha256 of the utf8 text (contract
        // §4.3.1) — computed independently here as the expected literal
        // source of truth.
        final expectedHash = await const Sha256Hasher()
            .hashBytes('fresh mobile text'.codeUnits);
        expect(result.sha256, expectedHash);
      });

      test('does not draft when the hash equals the latest item (same '
          'hash not re-surfaced)', () async {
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

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.duplicate);
        expect(result.sha256, hash);
        expect(result.draftText, isNull);
      });

      test('does nothing when the clipboard is empty (empty clipboard not '
          'moved)', () async {
        final h = _Harness()..systemText = null;

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.emptyClipboard);
        expect(result.draftText, isNull);
        expect(h.localStore.items, isEmpty);
      });

      test('does nothing for an empty-string clipboard (boundary)', () async {
        final h = _Harness()..systemText = '';

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.emptyClipboard);
      });

      test('drafts when the local list is empty (boundary: first item ever)',
          () async {
        final h = _Harness()..systemText = 'the very first clip';

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.draftReady);
        expect(result.draftText, 'the very first clip');
      });

      test('skips when the hash is inside the DedupGuard window '
          '(anti-loop, BR-T02)', () async {
        final h = _Harness()..systemText = 'loop guarded';
        final hash =
            await const Sha256Hasher().hashBytes('loop guarded'.codeUnits);
        h.dedupGuard.markSeen(hash);

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.duplicate);
        expect(result.draftText, isNull);
      });

      test('re-reading the same text drafts again (fill-not-send: the '
          'reader never marks the guard, the composer owns re-fill policy)',
          () async {
        final h = _Harness()..systemText = 'read me twice';
        final reader = h.build();

        final first = await reader.readDraft();
        expect(first.outcome, ResumeReadOutcome.draftReady);

        // Nothing was recorded, so the second foreground return re-offers
        // the same draft; the composer ignores it unless its field is empty.
        final second = await reader.readDraft();
        expect(second.outcome, ResumeReadOutcome.draftReady);
        expect(second.draftText, 'read me twice');
      });
    });

    group('AC-T30-2: v1.1 text-only scope (A-ARCH-3)', () {
      test('skips a non-text snapshot without drafting', () async {
        final reader = ResumeClipReaderImpl(
          readLatest: () async =>
              const ClipboardSnapshot(imageBytes: [1, 2, 3]),
          localStore: _FakeLocalStore(),
          dedupGuard: DedupGuard(),
        );

        final result = await reader.readDraft();

        expect(result.outcome, ResumeReadOutcome.unsupportedContent);
        expect(result.draftText, isNull);
      });
    });

    group('AC exception: clipboard read failure', () {
      test('surfaces readFailed and drafts nothing', () async {
        final h = _Harness()..readError = Exception('clipboard read failed');

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.readFailed);
        expect(result.reason, isNotNull);
        expect(result.draftText, isNull);
        expect(h.localStore.items, isEmpty);
      });
    });

    group('draft contract: reading has no side effects', () {
      test('a draftReady result leaves the store and the dedup guard '
          'untouched (the hub and the local list only see an explicit send)',
          () async {
        final h = _Harness()..systemText = 'not sent yet';
        final hash =
            await const Sha256Hasher().hashBytes('not sent yet'.codeUnits);

        final result = await h.build().readDraft();

        expect(result.outcome, ResumeReadOutcome.draftReady);
        expect(h.localStore.items, isEmpty);
        // The guard stays unmarked — the ANTI-LOOP suppression is only for
        // content that actually went through the pipe (send / receive).
        expect(h.dedupGuard.shouldSkip(hash), isFalse);
      });

      test('every outcome is a value — readDraft never throws', () async {
        final h = _Harness()..readError = StateError('platform channel died');
        // No expectation — the call above in the readFailed test already
        // proved the shape; here we prove the never-throw contract holds
        // for the raw await too (the lifecycle caller has no recovery path).
        await expectLater(h.build().readDraft(), completes);
      });
    });
  });
}
