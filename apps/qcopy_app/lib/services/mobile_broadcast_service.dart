// T-34 / M5: MobileBroadcastService — the BROADCAST_CLIP receive pipeline.
//
// The desktop BroadcastHandler is app code (A-ARCH-5); this is the mobile
// counterpart with mobile-only responsibilities: the foreground light toast
// flag (UI §2.4), the offline SYNC_BATCH merged summary notification (A11),
// the notification-permission degradation into the in-app missed-files
// banner (A12 / PM decision 3) and metadata-only file_large receipts with a
// storage-key deep-link (never a download).
//
// Pipeline (per inbound envelope from MobileSyncSession.incoming):
//   BROADCAST_CLIP → resolve hash (wire dedup_hash, else sha256 of content)
//     → DedupGuard.shouldSkip → fully silent skip (BR-T02 / US-T06 AC3)
//     → DedupGuard.markSeen → the instant-read watcher (T-30) will not
//       re-push what we just received
//     → route by ClipType:
//         text    → ClipboardInterface.writeText (silent; BR-T03) +
//                   foreground toast flag (UI §2.4)
//         image   → foreground toast flag only (A-ARCH-4: binary clipboard
//                   writes are outside the v1.1 kernel interface)
//         file_*  → metadata receipt + merge-window notification
//   SYNC_BATCH    → decode every record, replay through the same chain,
//                   then force-flush so a whole offline batch becomes ONE
//                   summary notification 「收到 N 个新文件」(A11)
//
// Anti-loop sharing: the guard is the SAME instance the session's push path
// uses (PushClipUseCase.markSeen), so content this device just pushed is
// suppressed when the hub echoes it back — see di wiring.
//
// DIP: clipboard, notification, dedup, hasher, foreground, permission and
// label resolution are all injected; the service is a pure orchestrator
// (SRP). Its only public surface is start/stop/outcomes (task contract).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Default merge window batching file notifications (desktop-parity 300ms).
///
/// Real-time bursts and quick SYNC pages coalesce inside this window; the
/// batch replay path force-flushes without waiting for it.
@visibleForTesting
const Duration kDefaultFileMergeWindow = Duration(milliseconds: 300);

/// Pending-file count at which the flush emits one merged summary
/// notification instead of individual ones (A11; desktop parity).
@visibleForTesting
const int kDefaultSummaryThreshold = 2;

/// Maximum preview characters carried on clipboard-write outcomes.
///
/// Feedback surfaces (toast, logs, future list rows) never see megabyte
/// strings; the full content still reaches the clipboard untouched.
@visibleForTesting
const int kPreviewMaxLength = 48;

// ---------------------------------------------------------------------------
// Outcomes (the service's observable contract)
// ---------------------------------------------------------------------------

/// Result of routing one BROADCAST_CLIP through the receive pipeline.
///
/// Sealed: consumers switch exhaustively and new variants extend the family
/// without touching existing routing (OCP).
sealed class BroadcastOutcome {
  const BroadcastOutcome({required this.hash});

  /// The resolved dedup sha256 of the received clip.
  final String hash;
}

/// Text content was written to the system clipboard (silent write).
final class BroadcastTextWritten extends BroadcastOutcome {
  const BroadcastTextWritten({
    required super.hash,
    required this.foreground,
    required this.preview,
  });

  /// Whether the app was foregrounded — the light toast shows only then.
  final bool foreground;

  /// Truncated content preview (feedback surfaces, never the full body).
  final String preview;
}

/// An image broadcast was received (A-ARCH-4: no binary clipboard write in
/// v1.1 — the receipt is surfaced as a foreground toast only).
final class BroadcastImageReceived extends BroadcastOutcome {
  const BroadcastImageReceived({
    required super.hash,
    required this.foreground,
  });

  /// Whether the app was foregrounded — the light toast shows only then.
  final bool foreground;
}

/// A file receipt was shown as an individual system notification.
final class BroadcastNotified extends BroadcastOutcome {
  BroadcastNotified({required this.receipt}) : super(hash: receipt.hash);

  /// The metadata the notification was built from.
  final BroadcastFileReceipt receipt;
}

/// A file receipt was folded into a merged summary notification (A11).
final class BroadcastMergedIntoSummary extends BroadcastOutcome {
  BroadcastMergedIntoSummary({
    required this.receipt,
    required this.summaryCount,
  }) : super(hash: receipt.hash);

  /// The metadata of this particular file.
  final BroadcastFileReceipt receipt;

  /// How many files the merged summary covered.
  final int summaryCount;
}

/// A file receipt degraded to the in-app missed-files banner (A12 —
/// notification permission denied).
final class BroadcastBannerDegraded extends BroadcastOutcome {
  BroadcastBannerDegraded({required this.receipt}) : super(hash: receipt.hash);

  /// The metadata handed to the banner.
  final BroadcastFileReceipt receipt;
}

/// Suppressed by the dedup guard — completely silent (BR-T02).
final class BroadcastSkipped extends BroadcastOutcome {
  const BroadcastSkipped({required super.hash});
}

/// Empty or undecodable content — no action taken.
final class BroadcastIgnored extends BroadcastOutcome {
  const BroadcastIgnored({required super.hash});
}

/// An unexpected collaborator error during processing.
final class BroadcastFailed extends BroadcastOutcome {
  const BroadcastFailed({required super.hash, required this.error});

  /// The thrown error, for observability.
  final Object error;
}

// ---------------------------------------------------------------------------
// Receipt + banner state models
// ---------------------------------------------------------------------------

/// Metadata of one received file clip — the notification payload source and
/// the hand-off contract for the assistant list (T-33) and the lazy
/// downloader (T-35).
class BroadcastFileReceipt {
  const BroadcastFileReceipt({
    required this.type,
    required this.filename,
    required this.size,
    required this.mime,
    required this.sourceDevice,
    required this.storageKey,
    required this.hash,
  });

  /// [ClipType.fileSmall] or [ClipType.fileLarge].
  final ClipType type;

  /// Display filename (wire value or a generic fallback).
  final String filename;

  /// Raw byte count from the wire, when known.
  final int? size;

  /// MIME type from the wire, when known.
  final String? mime;

  /// Origin device id (notification "from {device}").
  final String sourceDevice;

  /// Content-addressed key: the wire storage_key for file_large, the content
  /// sha256 for file_small (contract §4.3.1). Carries the tap deep-link and
  /// T-35's lazy-download identity — file content itself is NEVER fetched
  /// here (US-T05 AC2).
  final String? storageKey;

  /// The dedup sha256 resolved for this clip.
  final String hash;

  /// Whether this is a lazy-download (>512KB) receipt.
  bool get isLarge => type == ClipType.fileLarge;
}

/// One entry of the A12 missed-files banner.
class MissedFileEntry {
  const MissedFileEntry({
    required this.filename,
    required this.size,
    this.storageKey,
  });

  /// Display filename.
  final String filename;

  /// Raw byte count, when known.
  final int? size;

  /// Content-addressed key (lazy download / locate).
  final String? storageKey;
}

/// Immutable state of the A12 in-app missed-files banner.
///
/// Fed by the service when file receipts degrade (permission denied);
/// rendered by the assistant page the next time the user enters it. Kept
/// plain-Dart so the service stays Riverpod-free; the provider slot lives in
/// di/broadcast_providers.dart.
class MissedFilesBannerState {
  const MissedFilesBannerState._(this.entries);

  /// No missed files — the banner is hidden.
  static const MissedFilesBannerState empty = MissedFilesBannerState._([]);

  /// All missed entries, oldest first.
  final List<MissedFileEntry> entries;

  /// How many files await the user.
  int get count => entries.length;

  /// Returns a new state with [entry] appended (immutability).
  MissedFilesBannerState append(MissedFileEntry entry) =>
      MissedFilesBannerState._([...entries, entry]);
}

// ---------------------------------------------------------------------------
// Notification copy (localizable)
// ---------------------------------------------------------------------------

/// Localizable notification copy for the receive pipeline.
///
/// The service is plain Dart with no BuildContext; the app shell injects
/// ARB-backed formatters at runtime (see di wiring). Defaults are Chinese
/// until the first localized build installs them (same pattern as the T-27
/// retry action label).
class BroadcastNotificationLabels {
  /// Creates a label set.
  const BroadcastNotificationLabels({
    required this.fileTitle,
    required this.fileBody,
    required this.summaryTitle,
    required this.summaryBody,
  });

  /// Individual receipt heading, e.g. 「QCopy 收到文件」.
  final String fileTitle;

  /// Individual receipt body: (filename, humanizedSize, sourceDevice).
  final String Function(String filename, String humanSize, String sourceDevice)
      fileBody;

  /// Merged summary heading: 「收到 N 个新文件」.
  final String Function(int count) summaryTitle;

  /// Merged summary body from the covered filenames.
  final String Function(Iterable<String> filenames) summaryBody;

  /// Chinese defaults (pre-localization / tests without injected labels).
  static BroadcastNotificationLabels defaults() => BroadcastNotificationLabels(
        fileTitle: 'QCopy 收到文件',
        fileBody: (name, size, device) => '$name · $size · 来自 $device',
        summaryTitle: (count) => '收到 $count 个新文件',
        summaryBody: (names) => names.join('、'),
      );

  @override
  bool operator ==(Object other) =>
      other is BroadcastNotificationLabels &&
      other.fileTitle == fileTitle &&
      other.fileBody == fileBody &&
      other.summaryTitle == summaryTitle &&
      other.summaryBody == summaryBody;

  @override
  int get hashCode =>
      Object.hash(fileTitle, fileBody, summaryTitle, summaryBody);
}

/// Formats a byte count for display ("2 KB", "18 MB").
///
/// Shared by the notification copy and the sending-progress card.
String humanizeByteCount(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024.0;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final rounded = value >= 10 || value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(1);
  return '$rounded ${units[unit]}';
}

/// Truncates [text] to [maxLength] characters, appending an ellipsis.
@visibleForTesting
String truncatePreview(String text, [int maxLength = kPreviewMaxLength]) {
  if (text.length <= maxLength) return text;
  return '${text.substring(0, maxLength)}…';
}

// ---------------------------------------------------------------------------
// Service
// ---------------------------------------------------------------------------

/// Orchestrates the mobile receive pipeline (US-T06 + US-T07 AC1).
///
/// Construct once per app run; [start] subscribes to the injected incoming
/// stream (MobileSyncSession.incoming in production) and [stop] tears the
/// subscription down. Per-clip results surface on [outcomes] for the toast
/// layer, the assistant list and tests.
class MobileBroadcastService {
  /// Creates the service.
  ///
  /// All collaborators are injected (DIP):
  /// * [incoming] — post-auth envelopes (BROADCAST_CLIP / SYNC_BATCH).
  /// * [clipboard] / [notification] — kernel platform contracts (T-26/T-27).
  /// * [dedupGuard] — MUST be the instance shared with the session's push
  ///   path so locally-pushed content is suppressed on echo (BR-T02).
  /// * [isForeground] — drives the light-toast flag (UI §2.4).
  /// * [notificationsEnabled] — gates the file-notification path; `false`
  ///   (including a checker crash) degrades receipts to the banner (A12).
  /// * [onFileDegraded] — sink receiving banner entries.
  /// * [labels] — resolved per flush so locale changes apply live.
  MobileBroadcastService({
    required Stream<MessageEnvelope> incoming,
    required ClipboardInterface clipboard,
    required NotificationInterface notification,
    required DedupGuard dedupGuard,
    required Sha256Hasher hasher,
    bool Function()? isForeground,
    Future<bool> Function()? notificationsEnabled,
    void Function(BroadcastFileReceipt receipt)? onFileDegraded,
    BroadcastNotificationLabels Function()? labels,
    Duration fileMergeWindow = kDefaultFileMergeWindow,
    int summaryThreshold = kDefaultSummaryThreshold,
    ClipLedger? ledger,
    Future<void> Function(RecentItem item)? autoFetchImage,
  })  : _incoming = incoming,
        _clipboard = clipboard,
        _notification = notification,
        _dedupGuard = dedupGuard,
        _hasher = hasher,
        _isForeground = isForeground ?? _defaultIsForeground,
        _notificationsEnabled =
            notificationsEnabled ?? (() async => true),
        _onFileDegraded = onFileDegraded,
        _labels = labels ?? BroadcastNotificationLabels.defaults,
        _fileMergeWindow = fileMergeWindow,
        _summaryThreshold = summaryThreshold,
        _ledger = ledger,
        _autoFetchImage = autoFetchImage;

  final Stream<MessageEnvelope> _incoming;
  final ClipboardInterface _clipboard;
  final NotificationInterface _notification;
  final DedupGuard _dedupGuard;
  final Sha256Hasher _hasher;
  final bool Function() _isForeground;
  final Future<bool> Function() _notificationsEnabled;
  final void Function(BroadcastFileReceipt receipt)? _onFileDegraded;
  final BroadcastNotificationLabels Function() _labels;
  final Duration _fileMergeWindow;
  final int _summaryThreshold;

  /// When set, an accepted broadcast is mirrored into the local cache + live
  /// feed so open surfaces (assistant chat) show the received clip in place.
  final ClipLedger? _ledger;

  /// Pulls the content of a landed image that arrived without inline bytes.
  /// Null (the default) keeps the receive pipeline transfer-free — the chat
  /// then shows the file card until the user taps 下载.
  final Future<void> Function(RecentItem item)? _autoFetchImage;

  late final StreamController<BroadcastOutcome> _outcomesController =
      StreamController<BroadcastOutcome>.broadcast();

  StreamSubscription<MessageEnvelope>? _subscription;
  Timer? _mergeTimer;
  bool _running = false;

  /// File receipts waiting for the merge-window flush.
  final List<BroadcastFileReceipt> _pendingFiles = [];

  /// Per-clip pipeline results (toast layer, assistant list, tests).
  Stream<BroadcastOutcome> get outcomes => _outcomesController.stream;

  /// Starts the receive pipeline. Idempotent.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _subscription = _incoming.listen(
      _onEnvelope,
      // Transport-level stream errors never kill the pipeline; the session
      // owns reconnection.
      onError: (Object _) {},
      cancelOnError: false,
    );
  }

  /// Stops the pipeline, dropping any pending (unnotified) file receipts.
  Future<void> stop() async {
    _running = false;
    await _subscription?.cancel();
    _subscription = null;
    _mergeTimer?.cancel();
    _mergeTimer = null;
    _pendingFiles.clear();
  }

  // -- Inbound routing ------------------------------------------------------

  void _onEnvelope(MessageEnvelope env) {
    switch (env.type) {
      case MessageType.broadcastClip:
        final payload = env.payload;
        if (payload is BroadcastClipPayload) {
          unawaited(_process(payload));
        }
      case MessageType.syncBatch:
        final payload = env.payload;
        if (payload is SyncBatchPayload) {
          unawaited(_replayBatch(payload));
        }
      default:
        // ACK / FILE_CHUNK / … are other consumers' traffic (SRP).
        break;
    }
  }

  /// Replays one offline-recovered batch: every record through the normal
  /// chain, then a forced flush so N files become ONE summary (A11).
  Future<void> _replayBatch(SyncBatchPayload batch) async {
    for (final record in batch.records) {
      final BroadcastClipPayload? parsed = _decodeRecord(record);
      if (parsed == null) {
        _emit(BroadcastIgnored(hash: ''));
        continue;
      }
      await _process(parsed);
    }
    await _flushPending();
  }

  BroadcastClipPayload? _decodeRecord(Map<String, dynamic> record) {
    try {
      return BroadcastClipPayload.fromJson(record);
    } on Object {
      // Tolerate non-clip or malformed records (future record kinds, field
      // shape drift): the codec throws ArgumentError / TypeError /
      // FormatException depending on which field is wrong — any parse
      // failure is the same disposition, ignore the record.
      return null;
    }
  }

  /// Processes one broadcast through dedup → mark-seen → route.
  Future<void> _process(BroadcastClipPayload payload) async {
    try {
      final hash = await _resolveHash(payload);
      // Second, sender-aligned key: the push path hashes `utf8(text)`, while
      // `_resolveHash` prefers the hub's wire hint — and a hub-stamped hint
      // hashes its own canonical form, which does NOT equal the push hash.
      // The measured failure: push e7380746…, echo resolved 92446dff…, so the
      // echo landed as a foreign item. Matching on content as well closes it
      // regardless of what the hub stamps.
      final contentHash = payload.type == ClipType.text
          ? await _hasher.hashBytes(utf8.encode(payload.body.text ?? ''))
          : hash;

      if (_dedupGuard.shouldSkip(hash) ||
          _dedupGuard.shouldSkip(contentHash)) {
        _emit(BroadcastSkipped(hash: hash));
        return;
      }
      // Contract §2.6 掉线补推: the hub replays offline-period records as
      // plain BROADCAST_CLIP frames (at-least-once). A record already landed
      // here stays fully silent for an AS-IS replay (clientTs equal to the
      // landed row) — no clipboard write, toast, notification or image
      // fetch; otherwise a reconnect replay would spam. Both keys are
      // consulted: a receipt stored under the content-hash fallback must
      // still match a replay carrying the hint.
      // 2026-12 用户报告「本地存在 001,远端重新发送 001,左侧看不到」:
      // a payload whose clientTs is NEWER than the landed row is a live
      // re-send — a new message that must re-materialize (write + bump).
      var landedKey = (await _ledger?.hasLanded(hash) ?? false) ? hash : null;
      if (landedKey == null && contentHash != hash) {
        if (await _ledger?.hasLanded(contentHash) ?? false) {
          landedKey = contentHash;
        }
      }
      if (landedKey != null) {
        final recordedAt = await _ledger?.landedClientTs(landedKey);
        final freshResend = recordedAt != null && payload.clientTs > recordedAt;
        if (!freshResend) {
          _emit(BroadcastSkipped(hash: hash));
          return;
        }
        // Fall through: the fresh re-send re-lands under the LANDED key —
        // landing under the wire hint would duplicate the row (异 key 两条).
      }
      // Breaks the loop both ways: a repeated hub broadcast is suppressed,
      // and the instant-read watcher (T-30) will not re-push this content.
      _dedupGuard.markSeen(hash);
      _dedupGuard.markSeen(contentHash);

      var landed = false;
      switch (payload.type) {
        case ClipType.text:
          landed = await _handleText(payload, hash);
        case ClipType.image:
          _handleImage(hash);
          landed = true;
        case ClipType.fileSmall:
        case ClipType.fileLarge:
          _enqueueFile(payload, hash);
          landed = true;
      }
      // A fresh re-send of landed content re-lands under the LANDED key —
      // the wire hint would duplicate the row (异 key 两条).
      if (landed) await _recordLedger(payload, landedKey ?? hash);
    } on Object catch (e) {
      _emit(BroadcastFailed(hash: '', error: e));
    }
  }

  /// Mirrors an accepted broadcast into the ledger (cache + live feed).
  Future<void> _recordLedger(
    BroadcastClipPayload payload,
    String hash,
  ) async {
    final ledger = _ledger;
    if (ledger == null) return;
    final item = RecentItem(
      dedupHash: hash,
      type: switch (payload.type) {
        ClipType.text => ClipItemType.text,
        ClipType.image => ClipItemType.image,
        ClipType.fileSmall => ClipItemType.fileSmall,
        ClipType.fileLarge => ClipItemType.fileLarge,
      },
      payload: FileMetadata.encodeClipPayload(payload.type, payload.body),
      serverTs: payload.serverTs,
      clientTs: payload.clientTs,
      sourceDevice: payload.sourceDevice,
      sourceApp: payload.sourceApp,
      // T-12: a clip the hub already favorited lands favorited (E16).
      pinned: payload.pinned,
      // Hub-authoritative: pinned → synced; unpinned → no difference.
    );
    final preview = imagePreviewOfClip(payload);
    await ledger.record(item, preview: preview);
    _pullImageContent(item, preview, hash);
  }

  /// A landed picture has to be a picture, not a download button.
  ///
  /// The hub keeps file content in a blob and the broadcast carries only its
  /// storage key, so an image clip lands with nothing renderable unless the
  /// sender inlined it. When it did not, hand the record to the shared download
  /// engine — the chat bubble renders the picture as the bytes land.
  /// Fire-and-forget: a slow or refused pull must not stall the receive loop,
  /// and the file card stays as the honest fallback.
  void _pullImageContent(
    RecentItem item,
    List<int>? preview,
    String hash,
  ) {
    final pull = _autoFetchImage;
    if (pull == null || preview != null || !isImageShapedClip(item)) return;
    unawaited(pull(item).catchError((Object error) {
      logPipeline('broadcast.in', 'image auto-fetch failed hash=$hash: $error');
    }));
  }

  /// Handles a text broadcast; `false` when it was empty or the clipboard
  /// write failed (nothing materialized → no ledger record).
  Future<bool> _handleText(BroadcastClipPayload payload, String hash) async {
    final text = payload.body.text;
    if (text == null || text.isEmpty) {
      _emit(BroadcastIgnored(hash: hash));
      return false;
    }
    try {
      _clipboard.writeText(text);
    } on Object catch (e) {
      _emit(BroadcastFailed(hash: hash, error: e));
      return false;
    }
    _emit(BroadcastTextWritten(
      hash: hash,
      foreground: _isForeground(),
      preview: truncatePreview(text),
    ));
    return true;
  }

  void _handleImage(String hash) {
    // A-ARCH-4: the v1.1 ClipboardInterface is text-only, so the image bytes
    // cannot land on the system clipboard. The receipt still marks the hash
    // seen (loop safety, done above) and flags the foreground toast.
    _emit(BroadcastImageReceived(hash: hash, foreground: _isForeground()));
  }

  void _enqueueFile(BroadcastClipPayload payload, String hash) {
    // Metadata only — file content is never fetched, decoded or downloaded
    // here (US-T05 AC2): file_small's inline data stays encoded, file_large
    // is nothing BUT metadata + storage_key.
    final receipt = BroadcastFileReceipt(
      type: payload.type,
      filename: payload.body.filename ?? 'file',
      size: payload.body.size,
      mime: payload.body.mime,
      sourceDevice: payload.sourceDevice,
      storageKey: payload.body.storageKey ?? hash,
      hash: hash,
    );
    _pendingFiles.add(receipt);

    _mergeTimer?.cancel();
    _mergeTimer = Timer(_fileMergeWindow, () {
      unawaited(_flushPending());
    });
  }

  /// Flushes pending file receipts: banner degradation when notifications
  /// are unavailable (A12), one merged summary past the threshold (A11),
  /// individual receipts otherwise.
  Future<void> _flushPending() async {
    _mergeTimer?.cancel();
    _mergeTimer = null;
    if (_pendingFiles.isEmpty) return;

    final files = List<BroadcastFileReceipt>.of(_pendingFiles);
    _pendingFiles.clear();

    var enabled = true;
    try {
      enabled = await _notificationsEnabled();
    } on Object {
      // The permission channel is unavailable → degrade (banner beats loss).
      enabled = false;
    }
    if (!enabled) {
      for (final file in files) {
        _onFileDegraded?.call(file);
        _emit(BroadcastBannerDegraded(receipt: file));
      }
      return;
    }

    final labels = _labels();
    try {
      if (files.length >= _summaryThreshold) {
        await _notification.notifyFile(
          title: labels.summaryTitle(files.length),
          body: labels.summaryBody(files.map((f) => f.filename)),
        );
        for (final file in files) {
          _emit(BroadcastMergedIntoSummary(
              receipt: file, summaryCount: files.length));
        }
      } else {
        for (final file in files) {
          await _notification.notifyFile(
            title: labels.fileTitle,
            body: labels.fileBody(
              file.filename,
              humanizeByteCount(file.size ?? 0),
              file.sourceDevice,
            ),
            storageKey: file.storageKey,
          );
          _emit(BroadcastNotified(receipt: file));
        }
      }
    } on Object catch (e) {
      for (final file in files) {
        _emit(BroadcastFailed(hash: file.hash, error: e));
      }
    }
  }

  /// Resolves the dedup hash: the wire hint when present, else sha256 of the
  /// inline content (so the guard works even without the hint).
  Future<String> _resolveHash(BroadcastClipPayload payload) async {
    final hint = payload.dedupHash;
    if (hint != null && hint.isNotEmpty) return hint;

    switch (payload.type) {
      case ClipType.text:
        return _hasher.hashBytes(utf8.encode(payload.body.text ?? ''));
      case ClipType.image:
        final thumb = payload.body.thumbnailB64;
        if (thumb != null && thumb.isNotEmpty) {
          return _hasher.hashBytes(base64Decode(thumb));
        }
        return payload.body.fullStorageKey ?? payload.recordId;
      case ClipType.fileSmall:
        final data = payload.body.dataB64;
        if (data != null && data.isNotEmpty) {
          return _hasher.hashBytes(base64Decode(data));
        }
        return payload.recordId;
      case ClipType.fileLarge:
        return payload.body.storageKey ?? payload.recordId;
    }
  }

  void _emit(BroadcastOutcome outcome) {
    if (!_outcomesController.isClosed) {
      _outcomesController.add(outcome);
    }
  }

  /// Foreground default: resumed (or pre-first-lifecycle, where a stray
  /// background toast event would be invisible anyway — Flutter renders
  /// nothing in the background).
  static bool _defaultIsForeground() {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }
}
