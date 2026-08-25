/// PIN/UNPIN use case — T-31 / M-F09 (US-T09).
///
/// Toggling a pin is a two-step write (tech spec T-31):
///   1. send the hub `PIN{record_id, pinned}` control message through the
///      [PinChannel] seam (contract §2.3), then
///   2. mirror the new state into the kernel [LocalStore] so the pinned
///      section and the filter-chip count update immediately (US-T09 AC2).
///
/// A channel failure aborts BEFORE the local write — a pin the hub never
/// received must not surface as pinned locally (the BROADCAST_PIN echo is
/// the authoritative confirmation for other-device pins).
///
/// `record_id` convention: [RecentItem.dedupHash] — the local store's
/// primary key and the hub's dedup identity for the same clip, so both
/// sides address the same record.
///
/// Pure Dart (zero Flutter dependency); every collaborator is injected.
library;

import 'dart:math';

import 'package:qcopy_sync/qcopy_sync.dart';

/// Outbound PIN-message transport (DIP seam over the sync session).
///
/// Production binds this to the session's raw envelope send once the
/// app-startup wiring exposes it (see `assistant_providers.dart`); tests
/// inject a recording fake (AC-T31-4 verification).
abstract class PinChannel {
  /// Sends one control envelope over the authenticated channel.
  Future<void> send(MessageEnvelope envelope);
}

/// How one pin toggle ended.
enum PinOutcome {
  /// The hub message went out and the local store was updated.
  applied,

  /// The channel rejected the send; nothing changed locally.
  channelFailed,
}

/// Result of one [PinItem.toggle] attempt.
class PinItemResult {
  /// Creates a result.
  const PinItemResult({required this.outcome, this.item});

  /// Terminal classification.
  final PinOutcome outcome;

  /// The locally persisted item for [PinOutcome.applied].
  final RecentItem? item;
}

/// Applies pin toggles through the hub PIN message + local sync.
class PinItem {
  /// Creates the use case.
  PinItem({
    required PinChannel channel,
    required LocalStore localStore,
  })  : _channel = channel,
        _localStore = localStore;

  final PinChannel _channel;
  final LocalStore _localStore;
  final Random _random = Random.secure();

  /// Toggles [item]'s pin state (hub message first, then local mirror).
  Future<PinItemResult> toggle(RecentItem item) {
    return apply(recordId: item.dedupHash, pinned: !item.pinned);
  }

  /// Applies an explicit pin state for [recordId].
  Future<PinItemResult> apply({
    required String recordId,
    required bool pinned,
  }) async {
    final envelope = MessageEnvelope(
      proto: 'v1',
      type: MessageType.pin,
      msgId: _newMsgId(),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: PinPayload(recordId: recordId, pinned: pinned),
    );
    try {
      await _channel.send(envelope);
    } on Object {
      return const PinItemResult(outcome: PinOutcome.channelFailed);
    }
    final updated = await _mirrorLocally(recordId, pinned);
    return PinItemResult(outcome: PinOutcome.applied, item: updated);
  }

  /// Flips the pinned flag of the stored record, preserving every other
  /// field. Returns null when the record is no longer cached locally (it
  /// still exists hub-side; the SYNC replay re-materializes it).
  Future<RecentItem?> _mirrorLocally(String recordId, bool pinned) async {
    final recent = await _localStore.getRecent(kMirrorLookupLimit);
    final index = recent.indexWhere((i) => i.dedupHash == recordId);
    if (index < 0) return null;
    final updated = recent[index].copyWith(pinned: pinned);
    await _localStore.upsert(updated);
    return updated;
  }

  /// How many cached records the mirror lookup scans (bounded so a huge
  /// cache cannot turn one pin toggle into a table scan).
  static const int kMirrorLookupLimit = 200;

  /// Random hex correlation id (the kernel does not export its uuid helper).
  String _newMsgId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
