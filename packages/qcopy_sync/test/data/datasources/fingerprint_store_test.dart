// Unit tests for FingerprintStore (T-15 / AC-T15-3).
//
// Covers server_fingerprint persistence using an in-memory sqflite_common_ffi
// database. The fingerprint is later compared by T-06 (AUTH) and T-14 (pairing)
// to detect a migrated or hijacked hub.
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  sqfliteFfiInit();

  late FingerprintStore store;

  setUp(() async {
    store = await SqfliteFingerprintStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
  });

  tearDown(() async {
    await store.close();
  });

  group('AC-T15-3 server_fingerprint persistence', () {
    test('getFingerprint returns null before any fingerprint is stored',
        () async {
      expect(await store.getFingerprint(), isNull);
    });

    test('setFingerprint then getFingerprint returns the same value',
        () async {
      const fp = 'a1b2c3d4e5f6a7b8';
      await store.setFingerprint(fp);
      expect(await store.getFingerprint(), fp);
    });

    test('setFingerprint overwrites the previous value (re-pairing)',
        () async {
      await store.setFingerprint('first1234567890');
      await store.setFingerprint('second90123456');
      expect(await store.getFingerprint(), 'second90123456');
    });
  });
}
