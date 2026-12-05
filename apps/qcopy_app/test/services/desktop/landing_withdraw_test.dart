// T-12 rule 13 / E22: landing a clip whose delete is still queued withdraws
// the pending delete — the newest user intent is to keep the clip.
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test('landing_withdraws_a_pending_delete_of_the_same_key', () async {
    final store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final ledger = ClipLedger(store: store);
    final row = RecentItem(
      dedupHash: 'again',
      type: ClipItemType.text,
      payload: 'text:x',
      serverTs: 1,
      clientTs: 1,
    );
    await store.upsert(row);
    await (store as DeleteOutboxStore).deleteAndEnqueue('again');

    // The clip lands again (user re-copied / hub replay) through the ledger.
    await ledger.record(row.copyWith(serverTs: 2));

    expect(await (store as DeleteOutboxStore).getPendingDeletes(), isEmpty);
    expect(await store.hasRecent('again'), isTrue);
    await ledger.dispose();
    await store.close();
  });
}
