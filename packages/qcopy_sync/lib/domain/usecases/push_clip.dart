// T-11 / T-F09: PUSH_CLIP send + ACK handling.
// Tech spec §8 T-11 / §3.10 / contract §2.4 (PUSH_CLIP) / §2.5 (ACK) /
// §5.2 (DUP_PUSH / QUOTA_EXCEEDED / SCHEMA_INVALID).
//
// Flow:
//   1. Build a PUSH_CLIP envelope and send it over the transport.
//   2. Await the matching response (ACK or ERROR), skipping unrelated
//      messages (PING/BROADCAST/...) that arrive on the shared stream.
//   3. ACK{accepted=true} → advance the sync cursor to server_ts, mark the
//      dedup hash so the inbound BROADCAST of our own content is suppressed,
//      and return a success result.
//   4. ACK{accepted=false, code=DUP_PUSH} (BR-M03 / BR-T07) → the hub
//      already has this record under the same device_id+client_ts. Discard
//      it (still advance the cursor with the original server_ts the hub
//      returns, still mark dedup) and surface a duplicate result — NOT an
//      error.
//   5. ACK{accepted=false, code=QUOTA_EXCEEDED | SCHEMA_INVALID | …} →
//      surface a PushClipException so the UI layer can prompt the user. Do
//      NOT advance the cursor or mark dedup (the record was not persisted).
//   6. ERROR{code} → surface a PushClipException (e.g. MSG_TOO_LARGE).
//   7. Stream closing before a response arrives → PushClipException.
//
// Reply correlation (protocol addendum "favorites" §1): the hub echoes the
// request `ts` of every reply and never the `msg_id`, so the ts is the
// correlation key. Only an ACK, or a non-fatal ERROR, whose ts equals this
// push's is taken as its reply; anything else answers another request (a
// favorite's ACK can land while a push is waiting) and is skipped.
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';
import 'dart:math';

import '../../data/models/messages/ack_payload.dart';
import '../../data/models/messages/error_payload.dart';
import '../../data/models/messages/message_envelope.dart';
import '../../data/models/messages/message_type.dart';
import '../../data/models/messages/push_clip_payload.dart';
import '../../data/sync/dedup_guard.dart';
import '../../data/transport/transport.dart';

/// Wire code returned by the hub for a duplicate push (contract §5.2 / BR-M03).
const String kDupPushCode = 'DUP_PUSH';

/// Cursor-advance callback injected by the caller (DIP): the use case does
/// not depend on [LocalStore] directly — it only signals "advance to ts".
typedef AdvanceCursor = void Function(int serverTs);

/// Exception surfaced when the hub rejects a PUSH_CLIP with a non-recoverable
/// business code (QUOTA_EXCEEDED, SCHEMA_INVALID, MSG_TOO_LARGE, …) or when
/// the transport stream dies mid-await.
class PushClipException implements Exception {
  const PushClipException({required this.code});

  /// Contract error code (§5.2) or an internal sentinel (e.g. STREAM_CLOSED).
  final String code;

  @override
  String toString() => 'PushClipException(code: $code)';
}

/// Outcome of a successful (accepted or duplicate) [PushClipUseCase.push].
class PushClipResult {
  const PushClipResult({
    required this.accepted,
    required this.duplicate,
    required this.serverTs,
    this.storageKey,
    this.code,
  });

  /// Whether the hub persisted the record (ACK `accepted` field).
  final bool accepted;

  /// Whether the hub reported a benign duplicate (ACK `accepted=false,
  /// code=DUP_PUSH`). True duplicates are NOT errors — the data is already
  /// on the hub — they are surfaced so the caller can decide whether to
  /// notify the user.
  final bool duplicate;

  /// The authoritative server timestamp from the ACK (contract §2.5).
  final int serverTs;

  /// Content-addressed storage key when the record was persisted.
  final String? storageKey;

  /// Business code present when `accepted=false` (e.g. DUP_PUSH).
  final String? code;

  @override
  String toString() =>
      'PushClipResult(accepted: $accepted, duplicate: $duplicate, '
      'serverTs: $serverTs, storageKey: $storageKey, code: $code)';
}

/// Sends PUSH_CLIP and translates the hub's ACK/ERROR into a result or a
/// typed exception (tech spec §8 T-11 / contract §2.4 + §2.5).
///
/// Depends only on abstractions (DIP): [Transport] for the wire,
/// [DedupGuard] for broadcast-loop suppression, and an [AdvanceCursor]
/// callback for cursor persistence — keeping the use case framework-free and
/// unit-testable with a fake transport.
class PushClipUseCase {
  /// Creates a push-clip use case.
  ///
  /// [transport] must already be connected and authenticated. [dedupGuard]
  /// is marked for each accepted/duplicate push so the inbound BROADCAST of
  /// the same content is suppressed (BR-T02). [advanceCursor] is invoked
  /// with the ACK's server_ts for accepted and DUP_PUSH outcomes.
  PushClipUseCase({
    required Transport transport,
    required DedupGuard dedupGuard,
    required AdvanceCursor advanceCursor,
    Random? random,
    this.ackTimeout = kDefaultAckTimeout,
  })  : _transport = transport,
        _dedupGuard = dedupGuard,
        _advanceCursor = advanceCursor,
        _random = random ?? Random.secure();

  /// How long the hub may take to answer a PUSH_CLIP.
  ///
  /// Without this the ACK wait was an unbounded `await moveNext()`: a hub
  /// that accepted the bytes but never answered left the caller's future
  /// pending forever — the UI's sending row spun indefinitely (the reported
  /// "sending a large file freezes it" symptom).
  static const Duration kDefaultAckTimeout = Duration(seconds: 30);

  /// The ACK/ERROR wait budget ([kDefaultAckTimeout] unless overridden).
  final Duration ackTimeout;

  final Transport _transport;
  final DedupGuard _dedupGuard;
  final AdvanceCursor _advanceCursor;
  final Random _random;

  /// Sends [payload] as a PUSH_CLIP and resolves the hub's response.
  ///
  /// See the file-level doc for the full ACK/ERROR dispatch table. Throws
  /// [PushClipException] on quota / schema / transport failures; returns a
  /// [PushClipResult] for accepted and duplicate outcomes.
  Future<PushClipResult> push(PushClipPayload payload) async {
    final envelope = MessageEnvelope(
      proto: 'v1',
      type: MessageType.pushClip,
      msgId: _generateMsgId(),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );

    final iter = StreamIterator<MessageEnvelope>(_transport.incoming);
    try {
      _transport.send(envelope);

      final response = await _awaitResponse(iter, envelope.ts);
      if (response == null) {
        throw const PushClipException(code: 'STREAM_CLOSED');
      }

      if (response.type == MessageType.error) {
        final error = response.payload as ErrorPayload;
        throw PushClipException(code: error.code);
      }

      if (response.type != MessageType.ack) {
        // Defensive: _awaitResponse filters, but guard against unexpected
        // message types all the same.
        throw const PushClipException(code: 'UNEXPECTED_MESSAGE');
      }

      final ack = response.payload as AckPayload;

      if (ack.accepted) {
        _markDedup(payload);
        _advanceCursor(ack.serverTs);
        return PushClipResult(
          accepted: true,
          duplicate: false,
          serverTs: ack.serverTs,
          storageKey: ack.storageKey,
        );
      }

      // accepted == false.
      if (ack.code == kDupPushCode) {
        // BR-T07: duplicate is benign — the hub already has this record
        // under the same device_id+client_ts. Advance the cursor with the
        // original server_ts and suppress the broadcast loop, but do NOT
        // throw.
        _markDedup(payload);
        _advanceCursor(ack.serverTs);
        return PushClipResult(
          accepted: false,
          duplicate: true,
          serverTs: ack.serverTs,
          code: kDupPushCode,
        );
      }

      // QUOTA_EXCEEDED / SCHEMA_INVALID / unknown business failure: the
      // record was not persisted, so do not advance the cursor or mark
      // dedup; surface the code to the caller.
      throw PushClipException(code: ack.code ?? 'UNKNOWN');
    } finally {
      await iter.cancel();
    }
  }

  /// Reads messages from the stream until this push's reply arrives.
  ///
  /// Unrelated messages (PING, BROADCAST_CLIP, …) arriving during the await
  /// are skipped — they are consumed by their own dedicated listeners on the
  /// broadcast stream (Heartbeat, BroadcastHandler). So is a reply to another
  /// request: the hub echoes the request `ts` (protocol addendum §1), hence
  /// only an ACK or a non-fatal ERROR carrying [requestTs] is this push's. A
  /// fatal ERROR is taken whatever ts it carries — it ends the session
  /// whichever request it answers. Returns null when the stream closes before
  /// a relevant response is delivered.
  ///
  /// Throws [PushClipException]('ACK_TIMEOUT') when the hub stays silent for
  /// [ackTimeout]; the caller's `finally` cancels the iterator either way.
  Future<MessageEnvelope?> _awaitResponse(
    StreamIterator<MessageEnvelope> iter,
    int requestTs,
  ) async {
    while (true) {
      final bool hasMore;
      try {
        hasMore = await iter.moveNext().timeout(ackTimeout);
      } on TimeoutException {
        throw const PushClipException(code: 'ACK_TIMEOUT');
      }
      if (!hasMore) return null;
      final msg = iter.current;
      final isReply = msg.type == MessageType.ack ||
          msg.type == MessageType.error;
      if (isReply && (msg.ts == requestTs || _isFatal(msg))) {
        return msg;
      }
      // Skip heartbeat / broadcast / other requests' replies.
    }
  }

  static bool _isFatal(MessageEnvelope msg) =>
      msg.type == MessageType.error && (msg.payload as ErrorPayload).fatal;

  /// Marks the payload's dedup hash (if any) so the inbound BROADCAST of our
  /// own push is suppressed within the dedup window (BR-T02).
  void _markDedup(PushClipPayload payload) {
    final hash = payload.dedupHash;
    if (hash != null && hash.isNotEmpty) {
      _dedupGuard.markSeen(hash);
    }
  }

  /// Generates a v4-style UUID for the `msg_id` field (contract §2.1).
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
