// T-31 (AC-T31-4): PinItem — PIN/UNPIN through the hub PIN message plus
// local-store synchronization (M-F09 / US-T09).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/domain/usecases/pin_item.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Records every envelope handed to the channel; optionally fails.
class RecordingPinChannel implements PinChannel {
  RecordingPinChannel({this.failWith});

  final Object? failWith;
  final List<MessageEnvelope> sent = [];

  @override
  Future<void> send(MessageEnvelope envelope) async {
    if (failWith != null) throw failWith!;
    sent.add(envelope);
  }
}

class FakeLocalStore implements LocalStore {
  FakeLocalStore([List<RecentItem>? seed]) : items = [...?seed];

  final List<RecentItem> items;
  int upsertCalls = 0;

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async =>
      List.of(items.take(limit));

  @override
  Future<void> upsert(RecentItem record) async {
    upsertCalls++;
    items
      ..removeWhere((i) => i.dedupHash == record.dedupHash)
      ..insert(0, record);
  }

  @override
  Future<void> delete(String dedupHash) async {
    items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}

const _item = RecentItem(
  dedupHash: 'hash-1',
  type: ClipItemType.text,
  payload: 'hello',
  serverTs: 100,
  clientTs: 90,
  sourceDevice: 'Mac-MBP',
);

void main() {
  group('AC-T31-4 PinItem', () {
    test('toggle sends a PIN envelope with the flipped state and syncs locally',
        () async {
      final channel = RecordingPinChannel();
      final store = FakeLocalStore(const [_item]);
      final pinItem = PinItem(channel: channel, localStore: store);

      final result = await pinItem.toggle(_item);

      expect(result.outcome, PinOutcome.applied);
      // Hub message: MessageType.pin, PinPayload(record_id, pinned=true).
      expect(channel.sent, hasLength(1));
      final env = channel.sent.single;
      expect(env.type, MessageType.pin);
      expect(env.proto, 'v1');
      final payload = env.payload;
      expect(payload, isA<PinPayload>());
      expect((payload as PinPayload).recordId, 'hash-1');
      expect(payload.pinned, isTrue);
      // Local sync: the store now carries the pinned variant.
      expect(store.items.single.pinned, isTrue);
      expect(store.upsertCalls, 1);
    });

    test('toggle unpins an already-pinned item', () async {
      final channel = RecordingPinChannel();
      final pinned = _item.copyWith(pinned: true);
      final store = FakeLocalStore([pinned]);
      final pinItem = PinItem(channel: channel, localStore: store);

      await pinItem.toggle(pinned);

      final payload = channel.sent.single.payload as PinPayload;
      expect(payload.pinned, isFalse);
      expect(store.items.single.pinned, isFalse);
    });

    test('a channel failure reports rejected and leaves the store untouched',
        () async {
      final channel =
          RecordingPinChannel(failWith: StateError('session offline'));
      final store = FakeLocalStore(const [_item]);
      final pinItem = PinItem(channel: channel, localStore: store);

      final result = await pinItem.toggle(_item);

      expect(result.outcome, PinOutcome.channelFailed);
      expect(store.upsertCalls, 0);
      expect(store.items.single.pinned, isFalse);
    });
  });
}
