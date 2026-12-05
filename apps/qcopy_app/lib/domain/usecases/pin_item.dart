/// Control-frame senders for the clip history (#8) — DELETE today; the
/// pre-T-14 hub-first PIN use case (PinItem) is gone: favorites are
/// local-first via ToggleFavorite (favorites iteration, T-9/T-14) and the
/// outbox flush carries their frames.
///
/// record_id convention: [RecentItem.dedupHash] — the local store's
/// primary key and the hub's content key for the same clip.
///
/// Pure Dart (zero Flutter dependency); every collaborator is injected.
library;


import 'dart:math';

import 'package:qcopy_sync/qcopy_sync.dart';

/// Outbound PIN/DELETE-message transport (DIP seam over the sync session).
///
/// Production binds this to the session's raw envelope send once the
/// app-startup wiring exposes it (see `assistant_providers.dart`); tests
/// inject a recording fake (AC-T31-4 verification).
abstract class PinChannel {
  /// Sends one control envelope over the authenticated channel.
  Future<void> send(MessageEnvelope envelope);
}

/// Builds a random hex correlation id (the kernel does not export its uuid
/// helper). Shared by the PIN and DELETE use cases.
String newControlMsgId(Random random) {
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// How one remote delete attempt ended.
enum DeleteOutcome {
  /// The hub DELETE message went out; the hub is now authoritative for the
  /// record's soft deletion.
  sent,

  /// The channel rejected the send (offline / transport failure). The remote
  /// record survives and the LOCAL delete still stands — user-triggered,
  /// failure surfaces immediately instead of silently retrying. (Favorites
  /// iteration: deletes become queued/removable via T-13's RemoveItem.)
  channelFailed,
}

/// Sends the hub DELETE control message (contract §2.3 soft delete) — #8.
///
/// One `DELETE{record_id}` frame through the [PinChannel] seam, `record_id`
/// = [RecentItem.dedupHash] (the hub's content key for the same clip).
/// Send-only by design: the callers own the local optimistic delete (and
/// the assistant's undo window decides WHETHER this use case runs at all),
/// so there is no local mirror here.
class DeleteItem {
  /// Creates the use case.
  DeleteItem({required PinChannel channel}) : _channel = channel;

  final PinChannel _channel;
  final Random _random = Random.secure();

  /// Sends DELETE for [recordId]; never throws (channel failures collapse
  /// into [DeleteOutcome.channelFailed] so fire-and-forget call sites cannot
  /// crash on an unpaired / offline session).
  Future<DeleteOutcome> delete(String recordId) async {
    final envelope = MessageEnvelope(
      proto: 'v1',
      type: MessageType.delete,
      msgId: newControlMsgId(_random),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: DeletePayload(recordId: recordId),
    );
    try {
      await _channel.send(envelope);
    } on Object {
      return DeleteOutcome.channelFailed;
    }
    return DeleteOutcome.sent;
  }
}
