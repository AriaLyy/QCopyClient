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
import 'package:qcopy_app/core/di/app_startup.dart'
    show startupAppliedProvider;
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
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


/// Records every frame the outbox sends; reply-less by default.
class _RecordingControlTransport implements ControlTransport {
  final List<MessageEnvelope> frames = [];
  bool online = true;

  @override
  bool get isOnline => online;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) async {
    frames.add(envelope);
    return null; // no reply: entries stay pending (E2)
  }
}

void main() {
  group('#8/T-13 assistant delete → outbox flush after the undo window', () {
    late SqfliteLocalStore store;
    late ClipLedger ledger;
    late _RecordingControlTransport transport;
    late ProviderContainer container;

    setUp(() async {
      sqfliteFfiInit();
      store = await SqfliteLocalStore.open(
        dbPath: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      ledger = ClipLedger();
      transport = _RecordingControlTransport();
      container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(store),
        assistantUndoWindowProvider.overrideWithValue(
            const Duration(milliseconds: 40)),
        removeItemProvider.overrideWithValue(
            RemoveItem(localStore: store, ledger: ledger)),
        toggleFavoriteProvider.overrideWithValue(
            ToggleFavorite(localStore: store, ledger: ledger)),
        outboxSyncProvider.overrideWithValue(OutboxSync(
          localStore: store,
          ledger: ledger,
          transport: transport,
          removeItem: RemoveItem(localStore: store, ledger: ledger),
          ackTimeout: const Duration(milliseconds: 200),
        )),
      ]);
    });

    tearDown(() async {
      container.dispose();
      await ledger.dispose();
      await store.close();
    });

    Future<AssistantState> loaded() async {
    final future = container.read(assistantNotifierProvider.future);
    return future;
  }

    test('the queued delete rides the flush only after the window',
        () async {
      await store.upsert(_item('a'));
      await store.upsert(_item('b'));
      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await loaded();

      await notifier
          .deleteItem(state.items.firstWhere((i) => i.dedupHash == 'a'));

      // Inside the window: deleted locally and QUEUED, no frame out.
      expect(transport.frames, isEmpty,
          reason: 'the undo window is still open');
      expect(await (store as DeleteOutboxStore).getPendingDeletes(),
          ['a']);
      expect((await (store as FavoriteStore).getRecentByKey('b')),
          isNotNull);

      await _pastUndoWindow();

      // Window closed: the flush carried exactly one DELETE{a}.
      final deletes = transport.frames
          .where((f) => f.type == MessageType.delete)
          .map((f) => (f.payload as DeletePayload).recordId)
          .toList();
      expect(deletes, ['a']);
      // The recording transport never replies, so the entry stays pending
      // (E2: not retried to death) — the FRAME is the proof it went out.
      expect(await (store as DeleteOutboxStore).getPendingDeletes(),
          ['a']);
      expect(await store.hasRecent('a'), isFalse,
          reason: 'the local delete stays');
    });

    test('an undone delete never reaches the hub', () async {
      await store.upsert(_item('a'));
      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await loaded();

      await notifier
          .deleteItem(state.items.firstWhere((i) => i.dedupHash == 'a'));
      await notifier.undoDelete(); // inside the window

      await _pastUndoWindow();

      expect(transport.frames, isEmpty,
          reason: 'undo withdraws the queued delete (E23)');
      expect(await (store as DeleteOutboxStore).getPendingDeletes(),
          isEmpty);
      expect(await store.hasRecent('a'), isTrue,
          reason: 'the item is restored locally');
    });

    test('an offline transport keeps the queue, flush stops silently',
        () async {
      transport.online = false;
      await store.upsert(_item('a'));
      final notifier = container.read(assistantNotifierProvider.notifier);
      final state = await loaded();

      await notifier
          .deleteItem(state.items.firstWhere((i) => i.dedupHash == 'a'));
      await _pastUndoWindow();

      expect(transport.frames, isEmpty,
          reason: 'offline: nothing sent, nothing lost');
      expect(await (store as DeleteOutboxStore).getPendingDeletes(),
          ['a'],
          reason: 'E24/E6: the queued delete waits for the next flush');
      expect(container.read(assistantNotifierProvider).hasValue, isTrue);
    });
  });

  group('assistantStoreReadyProvider (chat page B1 root fix)', () {
    test('resolves through the store seam when it is loaded', () async {
      final store = FakeLocalStore();
      final container = _container(store: store, channel: RecordingPinChannel());
      addTearDown(container.dispose);

      expect(await container.read(assistantStoreReadyProvider.future),
          same(store));
    });

    test(
        'pends while the bootstrap is in flight (no slot, startup not '
        'applied) — the build stays AsyncLoading instead of pinning an error',
        () async {
      final container = ProviderContainer(overrides: [
        startupAppliedProvider.overrideWith((ref) => false),
      ]);
      addTearDown(container.dispose);

      // The seam still throws (store not loaded) and no slot is set: the
      // ready future must stay pending — only a rebuild can end it.
      expect(container.read(assistantStoreReadyProvider.future),
          doesNotComplete);
    });

    test(
        'errors honestly once startup applied WITHOUT a store (unpaired / '
        'opener failure)',
        () async {
      final container = ProviderContainer(overrides: [
        startupAppliedProvider.overrideWith((ref) => true),
      ]);
      addTearDown(container.dispose);

      // Typed + flagged: the chat page branches on `unpaired` to show the
      // pairing CTA (桌面端允许未配对) instead of the cache-error copy.
      await expectLater(
        container.read(assistantStoreReadyProvider.future),
        throwsA(isA<StoreUnavailableError>()
            .having((e) => e.unpaired, 'unpaired', isTrue)),
      );
    });
  });
}
