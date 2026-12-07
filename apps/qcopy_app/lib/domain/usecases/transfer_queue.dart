/// Transfer-queue domain model for the 2026-12 sync-size-limit iteration.
///
/// Pure Dart on purpose (zero Flutter imports): the model of oversized file
/// captures waiting for a user decision must stay testable and
/// UI-independent. Persistence lives behind [TransferQueueRepository]; the
/// JSON file contract is `transfer_queue.json` next to `window_prefs.json`
/// (docs/design/arch-client-size-limit-queue-2026-12.md §3.2).
library;

/// Configurable sync soft-limit constants (PRD A-2).
///
/// The hard cap is deliberately NOT redefined here — the watcher's existing
/// `kClipboardMaxBytes` (50 MB) remains the one hard ceiling (AC-11).
class SyncSizeLimit {
  const SyncSizeLimit._();

  /// Default soft limit in MB (AC-6).
  static const int defaultMb = 5;

  /// Lower clamp for the setting (E7).
  static const int minMb = 1;

  /// Upper clamp for the setting (E7); must stay well under the 50 MB hard cap.
  static const int maxMb = 50;

  /// Clamps a user- or file-supplied limit into [minMb, maxMb].
  static int clampMb(int value) =>
      value < minMb ? minMb : (value > maxMb ? maxMb : value);
}

/// Persisted lifecycle of one queued capture.
///
/// `uploading` / `queued` are runtime refinements of [confirmed] managed by
/// the send pipeline and are deliberately not persistable — the file only
/// ever holds the three states below.
enum QueuedTransferStatus {
  pending('pending'),
  confirmed('confirmed'),
  failed('failed');

  const QueuedTransferStatus(this.wireName);

  /// The exact string persisted in transfer_queue.json.
  final String wireName;

  /// Parses a persisted status; null = unknown value (the row is dropped).
  static QueuedTransferStatus? tryParse(Object? value) {
    if (value is! String) return null;
    for (final status in values) {
      if (status.wireName == value) return status;
    }
    return null;
  }
}

/// One oversized file capture waiting for a user decision (confirm / ignore).
class QueuedTransfer {
  const QueuedTransfer({
    required this.id,
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.capturedAtMs,
    required this.status,
    this.failCode,
  });

  final String id;

  /// Absolute path of the captured source file (merge key part 1).
  final String path;
  final String name;
  final int sizeBytes;
  final int capturedAtMs;
  final QueuedTransferStatus status;

  /// Why the last send attempt failed; only meaningful on failed rows.
  final String? failCode;

  /// Merge identity (E2): re-capturing the same file (same path + size)
  /// refreshes the existing row instead of adding a new one.
  (String, int) get mergeKey => (path, sizeBytes);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'path': path,
        'name': name,
        'sizeBytes': sizeBytes,
        'capturedAtMs': capturedAtMs,
        'status': status.wireName,
        if (failCode != null && status == QueuedTransferStatus.failed)
          'failCode': failCode,
      };

  /// Strict row validation for load: any type or shape mismatch returns
  /// null (the caller drops the row and logs — E9). `failCode` is honoured
  /// only on failed rows; a stray one on pending/confirmed is dropped.
  static QueuedTransfer? tryFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final path = json['path'];
    final name = json['name'];
    final sizeBytes = json['sizeBytes'];
    final capturedAtMs = json['capturedAtMs'];
    final status = QueuedTransferStatus.tryParse(json['status']);
    if (id is! String || id.isEmpty) return null;
    if (path is! String || path.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    if (sizeBytes is! int || sizeBytes < 0) return null;
    if (capturedAtMs is! int || capturedAtMs < 0) return null;
    if (status == null) return null;
    final failCode =
        status == QueuedTransferStatus.failed && json['failCode'] is String
            ? json['failCode'] as String
            : null;
    return QueuedTransfer(
      id: id,
      path: path,
      name: name,
      sizeBytes: sizeBytes,
      capturedAtMs: capturedAtMs,
      status: status,
      failCode: failCode,
    );
  }
}

/// Persistence port for the queue (ISP: exactly what a backend must do — no
/// more). Implementations must degrade to defaults, never throw at callers.
abstract class TransferQueueRepository {
  /// Loads all persisted rows; any corruption degrades to an empty list.
  Future<List<QueuedTransfer>> load();

  /// Persists the full row set as one atomic rewrite. Write-before-notify
  /// (persist first, then update UI) is the caller's discipline.
  Future<void> save(List<QueuedTransfer> rows);
}

/// Write-side port the watcher publishes oversized captures through (arch
/// §3.1: the watcher depends on this seam instead of the controller, which
/// breaks the dependency loop). Implementations must never throw into the
/// watcher's capture loop (arch §3.7).
abstract class TransferQueueSink {
  /// Files one oversized capture into the queue.
  void capture(QueuedTransfer transfer);
}
