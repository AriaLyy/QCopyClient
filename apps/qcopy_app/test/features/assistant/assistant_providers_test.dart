// #8: AssistantNotifier.deleteItem — the hub DELETE envelope must go out
// only after the 3s undo window expires (never for an undone delete), riding
// the same PIN-channel seam (fail-fast when offline), with local optimistic
// delete + undo semantics untouched.
//
// The undo window is injected ([assistantUndoWindowProvider]) so these tests
// run in milliseconds instead of real seconds.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// -- Fakes -------------------------------------------------------------------

class FakeLocalStore implements LocalStore {
  FakeLocalStore([List<RecentItem>? seed]) : items = [...?seed];

  final List<RecentItem> items;

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [...items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> upsert(RecentItem record) async {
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

// -- Harness -----------------------------------------------------------------

RecentItem _item(String hash, {String text = 'hello'}) => RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: text,
      serverTs: hash.hashCode & 0xFFFF,
      clientTs: 1,
    );

ProviderContainer _container({
  required FakeLocalStore store,
  required RecordingPinChannel channel,
  Duration undoWindow = const Duration(milliseconds: 40),
}) {
  return ProviderContainer(overrides: [
    syncLocalStoreProvider.overrideWithValue(store),
    pinChannelProvider.overrideWithValue(channel),
    assistantUndoWindowProvider.overrideWithValue(undoWindow),
  ]);
}

Future<AssistantState> _read(ProviderContainer container) async {
  container.read(assistantNotifierProvider.notifier);
  await Future<void>.delayed(Duration.zero);
  return container.read(assistantNotifierProvider).requireValue;
}

/// Lets the undo timer fire and the fire-and-forget envelope settle.
Future<void> _pastUndoWindow() =>
    Future<void>.delayed(const Duration(milliseconds: 120));

void main() {
  group('#8 assistant delete → hub DELETE after the undo window', () {
    test('sends the DELETE envelope only after the window expires', () async {
      final store = FakeLocalStore([_item('a'), _item('b')]);
      final channel = RecordingPinChannel();
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);

      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await _read(container);

      await notifier
          .deleteItem(state.items.firstWhere((i) => i.dedupHash == 'a'));

      // Inside the window: deleted locally, hub untouched yet.
      expect(channel.sent, isEmpty, reason: 'the undo window is still open');
      expect(store.items.map((i) => i.dedupHash), ['b']);

      await _pastUndoWindow();

      // Window closed: exactly one DELETE{record_id:"a"} went out.
      expect(channel.sent, hasLength(1));
      final env = channel.sent.single;
      expect(env.type, MessageType.delete);
      expect(env.proto, 'v1');
      expect((env.payload as DeletePayload).recordId, 'a');
      expect(store.items.map((i) => i.dedupHash), ['b'],
          reason: 'the local delete stays');
    });

    test('an undone delete never reaches the hub', () async {
      final store = FakeLocalStore([_item('a')]);
      final channel = RecordingPinChannel();
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);

      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.deleteItem(state.items.single);
      await notifier.undoDelete(); // inside the window

      await _pastUndoWindow();

      expect(channel.sent, isEmpty,
          reason: 'undo cancels the pending remote delete');
      expect(store.items.single.dedupHash, 'a',
          reason: 'the item is restored locally');
      expect(
        container
            .read(assistantNotifierProvider)
            .requireValue
            .items
            .single
            .dedupHash,
        'a',
      );
    });

    test('an offline channel keeps the local delete, sends nothing', () async {
      final store = FakeLocalStore([_item('a')]);
      final channel =
          RecordingPinChannel(failWith: PushClipException(code: 'OFFLINE'));
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);

      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.deleteItem(state.items.single);
      await _pastUndoWindow();

      expect(channel.sent, isEmpty, reason: 'fail-fast, nothing queued');
      expect(store.items, isEmpty, reason: 'the local delete stands');
      // The failed send must not have thrown into the notifier state.
      expect(container.read(assistantNotifierProvider).hasValue, isTrue);
    });

    test('a delete superseded by a newer one goes out at supersede time',
        () async {
      final store = FakeLocalStore([_item('a'), _item('b')]);
      final channel = RecordingPinChannel();
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);

      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await _read(container);

      await notifier
          .deleteItem(state.items.firstWhere((i) => i.dedupHash == 'a'));
      // Supersede A's undo window with a newer delete before it expires:
      // A was NOT undone, so its DELETE must not be lost.
      await notifier
          .deleteItem(state.items.firstWhere((i) => i.dedupHash == 'b'));
      await Future<void>.delayed(Duration.zero);

      expect(
          channel.sent.map((e) => (e.payload as DeletePayload).recordId), ['a'],
          reason: 'the superseded delete is final immediately');

      await _pastUndoWindow();

      expect(channel.sent.map((e) => (e.payload as DeletePayload).recordId),
          ['a', 'b'],
          reason: 'the newest delete still waits out its own window');
    });
  });
}
