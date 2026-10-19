// T-15 / T-F10: Local persistence for non-secret sync state.
//
// Stores cursor (server_ts) + recent clip items so the terminal can resume
// incremental sync and browse history offline. Private keys are NEVER persisted
// here — they go through [KeyStoreInterface] (platform Keychain, BR-T05).
//
// The abstract [LocalStore] is the DIP seam; [SqfliteLocalStore] is the desktop
// implementation backed by sqflite_common_ffi (pure-Dart SQLite, no Flutter
// host required).
library qcopy_sync.data.datasources.local_store;

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Clip content type persisted alongside a recent item.
///
/// Mirrors the `type` field of PushClipPayload (protocol contract §2.4).
/// Defined here for the persistence layer; a future domain-entity task may
/// promote it — the string values MUST stay aligned with the contract.
enum ClipItemType {
  text,
  image,
  fileSmall,
  fileLarge;

  /// Column value used in SQLite.
  String get columnValue {
    switch (this) {
      case ClipItemType.text:
        return 'text';
      case ClipItemType.image:
        return 'image';
      case ClipItemType.fileSmall:
        return 'file_small';
      case ClipItemType.fileLarge:
        return 'file_large';
    }
  }

  /// Parse a column value back into the enum.
  static ClipItemType fromColumn(String value) {
    switch (value) {
      case 'text':
        return ClipItemType.text;
      case 'image':
        return ClipItemType.image;
      case 'file_small':
        return ClipItemType.fileSmall;
      case 'file_large':
        return ClipItemType.fileLarge;
      default:
        throw ArgumentError('Unknown ClipItemType column value: $value');
    }
  }
}

/// A recent clip record persisted for offline browsing and dedup.
///
/// [dedupHash] is the primary key (sha256 hex of the raw content) enabling
/// idempotent upsert. [serverTs] drives LWW ordering and cursor advancement.
/// `payload` holds the inline content for text/image/file_small or the
/// `storage_key` reference for file_large (protocol §2.4).
class RecentItem {
  final String dedupHash;
  final ClipItemType type;
  final String? payload;
  final int serverTs;
  final int clientTs;
  final String? sourceDevice;
  final String? sourceApp;
  final bool pinned;

  const RecentItem({
    required this.dedupHash,
    required this.type,
    required this.serverTs,
    required this.clientTs,
    this.payload,
    this.sourceDevice,
    this.sourceApp,
    this.pinned = false,
  });

  /// Copy with partial overrides (immutable update).
  RecentItem copyWith({
    String? dedupHash,
    ClipItemType? type,
    String? payload,
    int? serverTs,
    int? clientTs,
    String? sourceDevice,
    String? sourceApp,
    bool? pinned,
  }) {
    return RecentItem(
      dedupHash: dedupHash ?? this.dedupHash,
      type: type ?? this.type,
      payload: payload ?? this.payload,
      serverTs: serverTs ?? this.serverTs,
      clientTs: clientTs ?? this.clientTs,
      sourceDevice: sourceDevice ?? this.sourceDevice,
      sourceApp: sourceApp ?? this.sourceApp,
      pinned: pinned ?? this.pinned,
    );
  }

  @override
  String toString() =>
      'RecentItem(dedupHash: $dedupHash, type: $type, serverTs: $serverTs, '
      'pinned: $pinned)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecentItem &&
          dedupHash == other.dedupHash &&
          type == other.type &&
          payload == other.payload &&
          serverTs == other.serverTs &&
          clientTs == other.clientTs &&
          sourceDevice == other.sourceDevice &&
          sourceApp == other.sourceApp &&
          pinned == other.pinned;

  @override
  int get hashCode => Object.hash(
        dedupHash,
        type,
        payload,
        serverTs,
        clientTs,
        sourceDevice,
        sourceApp,
        pinned,
      );
}

/// Abstract local persistence for non-secret sync state (DIP seam).
///
/// Implementations MUST NOT persist private keys (BR-T05) — those go through
/// [KeyStoreInterface]. This store holds cursor, recent items, and (via
/// [FingerprintStore]) the server fingerprint.
abstract class LocalStore {
  /// Returns the last synced server_ts cursor, or null if never synced.
  Future<int?> getCursor();

  /// Advances (or initialises) the cursor to [serverTs].
  Future<void> setCursor(int serverTs);

  /// Returns up to [limit] recent items ordered by server_ts DESC.
  Future<List<RecentItem>> getRecent(int limit);

  /// Inserts or updates [record] keyed by its dedupHash (idempotent upsert).
  Future<void> upsert(RecentItem record);

  /// Removes the recent item identified by [dedupHash]. No-op if absent.
  Future<void> delete(String dedupHash);

  /// Releases underlying resources (database handle).
  Future<void> close();
}

/// Optional capability of a [LocalStore]: a raw JSON slot persisting the
/// offline-queue snapshot (T-F09「待发消息持久化」).
///
/// Kept as a SEPARATE interface so existing [LocalStore] implementations
/// (and their test fakes) stay source-compatible — the sync session
/// capability-detects it (`store is QueueSnapshotStore`) and only then
/// wires the [OfflineQueue] persistence seams. [SqfliteLocalStore]
/// implements it; the blob is opaque to the store and a blob the queue
/// cannot decode degrades to an empty backlog (fail-open).
abstract class QueueSnapshotStore {
  /// Returns the persisted offline-queue snapshot blob (compact JSON list),
  /// or null when nothing is persisted.
  Future<String?> getQueueSnapshot();

  /// Persists [json] as the offline-queue snapshot; null clears the slot.
  Future<void> setQueueSnapshot(String? json);
}

/// Optional capability of a [LocalStore]: point lookup of a landed clip by
/// dedup_hash (contract §2.6 掉线补推 — replayed BROADCAST_CLIP frames must
/// not re-materialize on records this device already holds).
///
/// Kept as a SEPARATE interface for the same reason as [QueueSnapshotStore]:
/// the receive pipelines capability-detect it (`store is RecentLookupStore`)
/// and only then consult it, so existing fakes stay source-compatible.
abstract class RecentLookupStore {
  /// Whether a recent item keyed [dedupHash] is already persisted.
  Future<bool> hasRecent(String dedupHash);
}

/// Desktop [LocalStore] backed by sqflite_common_ffi (pure-Dart SQLite).
///
/// The database file lives in the application-support directory in production.
/// For tests an in-memory path ([inMemoryDatabasePath]) can be supplied via
/// [factory] + [dbPath].
class SqfliteLocalStore implements LocalStore, QueueSnapshotStore, RecentLookupStore {
  SqfliteLocalStore._(this._db);

  final Database _db;

  // ---- Schema constants -------------------------------------------------

  static const _tableCursor = 'cursor';
  static const _tableRecent = 'recent_items';

  /// Single-row blob slot for the offline-queue snapshot (T-F09).
  static const _tableQueueSnapshot = 'queue_snapshot';

  /// Single-row id used for the cursor table (only one cursor per device).
  static const _cursorRowId = 0;

  /// Single-row id used for the queue-snapshot table (one backlog per device).
  static const _queueSnapshotRowId = 0;

  /// Opens (or creates) the database at [dbPath] and initialises the schema.
  ///
  /// [factory] defaults to the FFI factory — pass a custom factory for tests.
  /// [dbPath] should be a filesystem path in production or
  /// [inMemoryDatabasePath] in tests.
  static Future<SqfliteLocalStore> open({
    required String dbPath,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactoryFfi;
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        // v2: adds queue_snapshot (T-F09 offline-backlog persistence).
        version: 2,
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
    return SqfliteLocalStore._(db);
  }

  static Future<void> _createSchema(Database db, int version) async {
    final batch = db.batch();
    // Cursor: single-row key-value (id constant = 0).
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_tableCursor (
        id INTEGER PRIMARY KEY,
        server_ts INTEGER NOT NULL
      )
    ''');
    // Recent items: dedup_hash is the natural primary key.
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_tableRecent (
        dedup_hash    TEXT PRIMARY KEY,
        type          TEXT NOT NULL,
        payload       TEXT,
        server_ts     INTEGER NOT NULL,
        client_ts     INTEGER NOT NULL,
        source_device TEXT,
        source_app    TEXT,
        pinned        INTEGER NOT NULL DEFAULT 0
      )
    ''');
    // Index for efficient getRecent(limit ORDER BY server_ts DESC).
    batch.execute('''
      CREATE INDEX IF NOT EXISTS idx_recent_server_ts
        ON $_tableRecent (server_ts DESC)
    ''');
    _createQueueSnapshotTable(batch);
    await batch.commit(noResult: true);
  }

  /// v1 → v2: adds the offline-queue snapshot slot to existing databases.
  static Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      final batch = db.batch();
      _createQueueSnapshotTable(batch);
      await batch.commit(noResult: true);
    }
  }

  static void _createQueueSnapshotTable(Batch batch) {
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_tableQueueSnapshot (
        id   INTEGER PRIMARY KEY,
        json TEXT
      )
    ''');
  }

  // ---- LocalStore implementation ---------------------------------------

  @override
  Future<int?> getCursor() async {
    final rows = await _db.query(
      _tableCursor,
      where: 'id = ?',
      whereArgs: [_cursorRowId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['server_ts'] as int?;
  }

  @override
  Future<void> setCursor(int serverTs) async {
    await _db.insert(
      _tableCursor,
      {'id': _cursorRowId, 'server_ts': serverTs},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final rows = await _db.query(
      _tableRecent,
      orderBy: 'server_ts DESC',
      limit: limit,
    );
    return rows.map(_rowToItem).toList(growable: false);
  }

  @override
  Future<void> upsert(RecentItem record) async {
    await _db.insert(
      _tableRecent,
      _itemToRow(record),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> delete(String dedupHash) async {
    await _db.delete(
      _tableRecent,
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
    );
  }

  @override
  Future<bool> hasRecent(String dedupHash) async {
    final rows = await _db.query(
      _tableRecent,
      columns: ['dedup_hash'],
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<String?> getQueueSnapshot() async {
    final rows = await _db.query(
      _tableQueueSnapshot,
      where: 'id = ?',
      whereArgs: [_queueSnapshotRowId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['json'] as String?;
  }

  @override
  Future<void> setQueueSnapshot(String? json) async {
    await _db.insert(
      _tableQueueSnapshot,
      {'id': _queueSnapshotRowId, 'json': json},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> close() => _db.close();

  // ---- Row mapping ------------------------------------------------------

  static Map<String, Object?> _itemToRow(RecentItem item) {
    return {
      'dedup_hash': item.dedupHash,
      'type': item.type.columnValue,
      'payload': item.payload,
      'server_ts': item.serverTs,
      'client_ts': item.clientTs,
      'source_device': item.sourceDevice,
      'source_app': item.sourceApp,
      'pinned': item.pinned ? 1 : 0,
    };
  }

  static RecentItem _rowToItem(Map<String, Object?> row) {
    return RecentItem(
      dedupHash: row['dedup_hash'] as String,
      type: ClipItemType.fromColumn(row['type'] as String),
      payload: row['payload'] as String?,
      serverTs: row['server_ts'] as int,
      clientTs: row['client_ts'] as int,
      sourceDevice: row['source_device'] as String?,
      sourceApp: row['source_app'] as String?,
      pinned: (row['pinned'] as int) == 1,
    );
  }
}
