// T-15 / T-F10: Server fingerprint persistence.
//
// The server fingerprint (hex(sha256(pubkey))[:16], protocol contract A8) is
// persisted after pairing and compared on every subsequent connection. A
// mismatch means the hub migrated or is being impersonated → the terminal must
// refuse to connect and prompt re-pairing (US-T08 / T-06 / T-14).
//
// Like [LocalStore], this is a DIP seam with an sqflite_common_ffi desktop
// implementation. It holds NO private keys (BR-T05).
library qcopy_sync.data.datasources.fingerprint_store;

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Abstract persistence for the server fingerprint (DIP seam).
abstract class FingerprintStore {
  /// Returns the persisted server fingerprint, or null before first pairing.
  Future<String?> getFingerprint();

  /// Persists [fingerprint] (overwrites the previous value on re-pairing).
  Future<void> setFingerprint(String fingerprint);

  /// Releases underlying resources.
  Future<void> close();
}

/// Desktop [FingerprintStore] backed by sqflite_common_ffi.
class SqfliteFingerprintStore implements FingerprintStore {
  SqfliteFingerprintStore._(this._db);

  final Database _db;

  static const _table = 'fingerprint';
  static const _rowId = 0;

  /// Opens (or creates) the database at [dbPath].
  ///
  /// [factory] defaults to the FFI factory — pass a custom factory for tests.
  static Future<SqfliteFingerprintStore> open({
    required String dbPath,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactoryFfi;
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: _createSchema,
      ),
    );
    return SqfliteFingerprintStore._(db);
  }

  static Future<void> _createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_table (
        id    INTEGER PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  @override
  Future<String?> getFingerprint() async {
    final rows = await _db.query(
      _table,
      where: 'id = ?',
      whereArgs: [_rowId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  @override
  Future<void> setFingerprint(String fingerprint) async {
    await _db.insert(
      _table,
      {'id': _rowId, 'value': fingerprint},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> close() => _db.close();
}
