/// US-T04 instant-read use case ("开 App 即读") — T-30 / M4, chat-draft
/// revision (2026-10 assistant redesign).
///
/// When the app returns to the foreground the lifecycle observer (see
/// `services/app_lifecycle_observer.dart`) calls [ResumeClipReader
/// .readDraft]. This use case:
///
///   1. reads the system clipboard asynchronously (text only in v1.1,
///      assumption A-ARCH-3 — images/files enter through the composer's
///      image entry);
///   2. hashes the text (contract §4.3.1 sha256) and keeps the ORIGINAL
///      dedup comparison — the kernel [DedupGuard] window (BR-T02
///      anti-loop) and the server latest, proxied by the local most-recent
///      item (AC-T30-2);
///   3. does NOT push anything. When the content is not already the latest
///      known item the text is returned as [ResumeReadResult.draftText]
///      with [ResumeReadOutcome.draftReady]; the composer fills its text
///      field with it (the chat "draft" pattern) and shows the subtle
///      `assistantClipboardDraftHint`.
///
/// WHY FILL, NOT SEND (doc-comment contract note): the pre-redesign
/// behaviour auto-pushed the clipboard on every foreground return, which
/// sent content the user never asked to share — a paste in another app
/// hit the hub the moment they switched back. The user requirement for the
/// chat redesign is 填充到输入框, not auto-send: the clipboard text lands
/// in the composer as a DRAFT and leaves the device only when the user
/// taps send (the regular [sendText] path through `ClipSendService`).
///
/// Every failure mode is a value, never a thrown exception: the caller
/// (lifecycle observer) has no user-facing recovery path, so outcomes like
/// an empty clipboard or a failed read are surfaced through
/// [ResumeReadOutcome] instead.
///
/// Depends only on abstractions (DIP): the async clipboard read, the kernel
/// [LocalStore] and [DedupGuard] are injected, which keeps this class
/// framework-free and unit-testable with fakes.
library;

import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';

/// Async clipboard read seam (bound to `AndroidClipboard.readLatest`, T-26).
///
/// Returns null when the system clipboard holds no usable text.
typedef ReadLatestClipboard = Future<ClipboardSnapshot?> Function();

/// How one instant-read attempt ended.
enum ResumeReadOutcome {
  /// The clipboard holds text that is not the latest known item; the
  /// result's [ResumeReadResult.draftText] is the composer draft to fill.
  draftReady,

  /// The content hash matches the server latest (or the dedup window):
  /// nothing new, no draft.
  duplicate,

  /// The clipboard holds no text at all ("空剪贴板不动").
  emptyClipboard,

  /// The clipboard holds non-text content — out of v1.1 scope (A-ARCH-3).
  unsupportedContent,

  /// The clipboard read itself failed (platform channel error).
  readFailed,
}

/// Result of one [ResumeClipReader.readDraft] attempt.
class ResumeReadResult {
  const ResumeReadResult({
    required this.outcome,
    this.sha256,
    this.reason,
    this.draftText,
  });

  /// How the attempt ended.
  final ResumeReadOutcome outcome;

  /// sha256 hex of the read text (null when nothing was read).
  final String? sha256;

  /// The read error description for [ResumeReadOutcome.readFailed].
  final String? reason;

  /// The clipboard text to fill into the composer when the outcome is
  /// [ResumeReadOutcome.draftReady], else null.
  final String? draftText;

  @override
  String toString() =>
      'ResumeReadResult(outcome: $outcome, sha256: $sha256, reason: $reason, '
      'draftText: $draftText)';
}

/// Instant-read use-case contract (task interface).
///
/// Implemented by [ResumeClipReaderImpl]; the lifecycle observer depends on
/// this abstraction only (LoD).
abstract class ResumeClipReader {
  /// Reads the system clipboard once and classifies it against the dedup
  /// window + the latest known item. Never throws, never pushes — a fresh
  /// text comes back as a composer draft (see the library doc for why the
  /// auto-send behaviour was replaced).
  Future<ResumeReadResult> readDraft();
}

/// Production [ResumeClipReader] assembled from kernel parts and the T-26
/// clipboard seam.
class ResumeClipReaderImpl implements ResumeClipReader {
  /// Creates the use case.
  ///
  /// [readLatest] is the async Android clipboard read; [localStore] proxies
  /// the server latest through its most recent item (AC-T30-2);
  /// [dedupGuard] suppresses re-surfacing content inside the anti-loop
  /// window (BR-T02).
  ResumeClipReaderImpl({
    required ReadLatestClipboard readLatest,
    required LocalStore localStore,
    required DedupGuard dedupGuard,
  })  : _readLatest = readLatest,
        _localStore = localStore,
        _dedupGuard = dedupGuard;

  final ReadLatestClipboard _readLatest;
  final LocalStore _localStore;
  final DedupGuard _dedupGuard;

  @override
  Future<ResumeReadResult> readDraft() async {
    // 1. Read (text only — A-ARCH-3).
    final ClipboardSnapshot? snapshot;
    try {
      snapshot = await _readLatest();
    } catch (e) {
      return ResumeReadResult(
        outcome: ResumeReadOutcome.readFailed,
        reason: e.toString(),
      );
    }
    if (snapshot == null || snapshot.isEmpty) {
      return const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
    }
    final text = snapshot.text;
    if (text == null) {
      // Image / file snapshots never surface via AndroidClipboard.readLatest
      // in v1.1; guard the seam anyway so the scope rule holds structurally.
      return const ResumeReadResult(
        outcome: ResumeReadOutcome.unsupportedContent,
      );
    }
    if (text.isEmpty) {
      return const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
    }

    // 2. Hash + dedup (guard window first — cheapest, then server latest).
    //    Unchanged from the push-era contract: content the hub already has
    //    (or that sits inside the anti-loop window) is never re-surfaced.
    final sha256 = await const Sha256Hasher().hashBytes(utf8.encode(text));
    if (_dedupGuard.shouldSkip(sha256)) {
      return ResumeReadResult(
        outcome: ResumeReadOutcome.duplicate,
        sha256: sha256,
      );
    }
    final latest = await _localStore.getRecent(1);
    if (latest.isNotEmpty && latest.first.dedupHash == sha256) {
      return ResumeReadResult(
        outcome: ResumeReadOutcome.duplicate,
        sha256: sha256,
      );
    }

    // 3. Draft, not push: the composer fills [draftText]; sending happens
    //    only through the user's explicit send action (see the library doc
    //    — 填充到输入框, not auto-send). The guard is deliberately NOT
    //    marked seen and the store is NOT written: until the user sends,
    //    the hub and the local list stay untouched.
    return ResumeReadResult(
      outcome: ResumeReadOutcome.draftReady,
      sha256: sha256,
      draftText: text,
    );
  }
}
