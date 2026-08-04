// T-09 / T-F04: Cursor-based incremental replay after reconnect.
// Tech spec §3.5 / contract §2.3 (SYNC/SYNC_BATCH) / §5.2 (CURSOR_OUT_OF_TTL).
//
// Flow:
//   1. Send SYNC{last_cursor, limit:100}.
//   2. Await response: SYNC_BATCH or ERROR.
//   3. SYNC_BATCH → collect records (ascending), advance cursor to next_cursor.
//      If has_more → send SYNC{next_cursor, limit:100} and loop.
//      If !has_more → done.
//   4. ERROR{CURSOR_OUT_OF_TTL, fatal:false} → reset cursor to 0, re-fetch all.
//   5. Any other ERROR → failure result (caller decides retry).
//
// Non-replay messages (PING, BROADCAST_CLIP, etc.) arriving on the transport
// stream during replay are silently skipped — they are handled by their own
// components (Heartbeat, BroadcastHandler) that also listen on the broadcast
// stream.
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';
import 'dart:math';

import '../../data/models/messages/error_payload.dart';
import '../../data/models/messages/message_envelope.dart';
import '../../data/models/messages/message_type.dart';
import '../../data/models/messages/sync_payloads.dart';
import '../../data/transport/transport.dart';

/// Wire code returned by the hub when a SYNC cursor is too old (contract §5.2).
const String _cursorOutOfTtlCode = 'CURSOR_OUT_OF_TTL';

/// Outcome of a cursor replay operation.
class CursorReplayResult {
  const CursorReplayResult({
    required this.records,
    required this.finalCursor,
    required this.fullRefetchTriggered,
    required this.success,
  });

  /// All records collected across all batches, in ascending server_ts order
  /// as delivered by the hub (contract §2.3).
  final List<Map<String, dynamic>> records;

  /// The cursor to persist for the next incremental replay (= the last
  /// `next_cursor` received). Zero when no data was fetched.
  final int finalCursor;

  /// Whether a CURSOR_OUT_OF_TTL error forced a full (cursor=0) re-fetch.
  final bool fullRefetchTriggered;

  /// Whether the replay completed successfully. False when the transport
  /// stream closed unexpectedly or an unrecoverable ERROR was received.
  final bool success;

  @override
  String toString() =>
      'CursorReplayResult(records: ${records.length}, finalCursor: '
      '$finalCursor, fullRefetchTriggered: $fullRefetchTriggered, '
      'success: $success)';
}

/// Replays missed clip records after a reconnect (tech spec §3.5).
///
/// One instance is reusable across reconnects; each call to [replay] runs a
/// fresh SYNC exchange on the provided [transport].
///
/// Depends only on the abstract [Transport] (DIP) — tests substitute a fake
/// transport without touching the network.
class CursorReplay {
  /// Creates a cursor replayer. Stateless between calls — safe to share.
  CursorReplay();

  /// Page size requested per SYNC round (contract §2.3: 100/batch).
  static const int defaultPageSize = 100;

  /// Cryptographically-secure RNG for msg_id generation.
  final Random _random = Random.secure();

  /// Replays all records newer than [lastCursor].
  ///
  /// Sends `SYNC{last_cursor, limit:100}` and iterates `SYNC_BATCH` pages
  /// until `has_more == false`. If the hub responds with
  /// `ERROR{CURSOR_OUT_OF_TTL, fatal:false}`, the cursor is reset to 0 and
  /// a full re-fetch is performed.
  ///
  /// Precondition: [transport] is already connected and authenticated.
  Future<CursorReplayResult> replay({
    required Transport transport,
    required int lastCursor,
  }) async {
    var cursor = lastCursor;
    final allRecords = <Map<String, dynamic>>[];
    var fullRefetchTriggered = false;
    var ttlResetDone = false;
    var success = true;

    final iter = StreamIterator<MessageEnvelope>(transport.incoming);

    try {
      while (true) {
        // ── Send SYNC{cursor, limit:100} ───────────────────────────────
        transport.send(_buildSync(cursor));

        // ── Await the response (skip non-replay messages) ──────────────
        final response = await _awaitResponse(iter);
        if (response == null) {
          // Stream closed mid-replay.
          success = false;
          break;
        }

        if (response.type == MessageType.error) {
          final error = response.payload as ErrorPayload;

          if (error.code == _cursorOutOfTtlCode &&
              !error.fatal &&
              !ttlResetDone) {
            // Cursor expired → full re-fetch from the beginning.
            fullRefetchTriggered = true;
            ttlResetDone = true;
            cursor = 0;
            continue;
          }

          // Any other ERROR (or a second TTL error) is a failure.
          success = false;
          break;
        }

        if (response.type != MessageType.syncBatch) {
          // Should not happen — _awaitResponse filters, but guard anyway.
          success = false;
          break;
        }

        // ── Process SYNC_BATCH ─────────────────────────────────────────
        final batch = response.payload as SyncBatchPayload;
        allRecords.addAll(batch.records);
        cursor = batch.nextCursor;

        if (!batch.hasMore) {
          break;
        }
      }
    } finally {
      await iter.cancel();
    }

    return CursorReplayResult(
      records: allRecords,
      finalCursor: cursor,
      fullRefetchTriggered: fullRefetchTriggered,
      success: success,
    );
  }

  /// Reads messages from the stream until a SYNC_BATCH or ERROR arrives.
  ///
  /// Non-replay messages (PING, PONG, BROADCAST_CLIP, …) are skipped — they
  /// are consumed by their dedicated listeners on the broadcast stream.
  /// Returns null when the stream closes before delivering a relevant message.
  Future<MessageEnvelope?> _awaitResponse(
    StreamIterator<MessageEnvelope> iter,
  ) async {
    while (true) {
      final hasMore = await iter.moveNext();
      if (!hasMore) return null;
      final msg = iter.current;
      if (msg.type == MessageType.syncBatch ||
          msg.type == MessageType.error) {
        return msg;
      }
      // Skip heartbeat / broadcast / other messages.
    }
  }

  /// Builds a SYNC request envelope.
  MessageEnvelope _buildSync(int cursor) {
    return MessageEnvelope(
      proto: 'v1',
      type: MessageType.sync,
      msgId: _generateMsgId(),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: SyncPayload(lastCursor: cursor, limit: defaultPageSize),
    );
  }

  /// Generates a v4-style UUID for the `msg_id` field.
  String _generateMsgId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    // Set RFC 4122 v4 version and variant bits.
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}
