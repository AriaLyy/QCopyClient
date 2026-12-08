// T-15 / T-F10: Local persistence for non-secret sync state.
//
// Stores cursor (server_ts) + recent clip items so the terminal can resume
// incremental sync and browse history offline. Private keys are NEVER persisted
// here — they go through [KeyStoreInterface] (platform Keychain, BR-T05).
//
// The abstract [LocalStore] is the DIP seam; [SqfliteLocalStore] is the desktop
// implementation backed by sqflite_common_ffi (pure-Dart SQLite, no Flutter
// host required).
//
// Schema v3 (favorites iteration) adds the favorite sync state per row, the
// pending-delete outbox and the delete cursor, exposed through two more
// optional capabilities: [FavoriteStore] and [DeleteOutboxStore].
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

/// Favorite sync state of a row (the `pin_sync` column).
///
/// It doubles as the outbox: every [PinSync.pending] row is one favorite
/// change the hub has not confirmed yet (protocol addendum "favorites" §5).
enum PinSync {
  /// Not a favorite, or no difference with the hub.
  none,
  /// The local state is not confirmed by the hub yet — queued to be sent.
  pending,
  /// Confirmed by the hub.
  synced,
  /// The hub has no such record; the favorite exists on this device only.
  localOnly;

  /// Column value used in SQLite.
  String get columnValue => name;

  /// Parse a column value back into the enum.
  static PinSync fromColumn(String value) => values.byName(value);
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

  /// The favorite state this device wants — applied immediately, sent later.
  final bool pinned;

  /// How [pinned] relates to the hub; see [PinSync].
  final PinSync pinSync;

  const RecentItem({
    required this.dedupHash,
    required this.type,
    required this.serverTs,
    required this.clientTs,
    this.payload,
    this.sourceDevice,
    this.sourceApp,
    this.pinned = false,
    this.pinSync = PinSync.none,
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
    PinSync? pinSync,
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
      pinSync: pinSync ?? this.pinSync,
    );
  }

  @override
  String toString() =>
      'RecentItem(dedupHash: $dedupHash, type: $type, serverTs: $serverTs, '
      'pinned: $pinned, pinSync: $pinSync)';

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
          pinned == other.pinned &&
          pinSync == other.pinSync;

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
        pinSync,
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

  /// The `client_ts` of the landed row keyed [dedupHash], or null when
  /// absent. 2026-12: lets the receive pipelines tell a live re-send
  /// (payload clientTs newer than the landed row → a new message that must
  /// re-materialize) from a §2.6 catch-up replay (same clientTs → silent).
  Future<int?> recentClientTs(String dedupHash);
}

/// Optional capability of a [LocalStore]: bump a row's `client_ts` (2026-12
/// 用户要求「同文再复制提到最新」— re-copying content that is already in the
/// history must float that row to the newest position instead of being
/// silently intercepted). `server_ts` stays hub-authoritative; only the
/// local recency moves.
///
/// A separate capability interface, same rationale as [RecentLookupStore]:
/// callers capability-detect (`store is RecentTouchStore`) so existing fakes
/// stay source-compatible.
abstract class RecentTouchStore {
  /// Sets `client_ts = [clientTs]` on the row keyed [dedupHash] and returns
  /// the updated row, or null when the hash is absent.
  Future<RecentItem?> touchRecent(String dedupHash, int clientTs);
}

/// Optional capability of a [LocalStore]: point lookup of a landed TEXT row
/// by its exact payload content (2026-12 hub 异 key 落地免疫).
///
/// hub 端 `dedup_hash` 是组合摘要 `sha256(device|client_ts|content)`
/// (crates/service/src/sync.rs handle_push),与客户端内容 hash
/// `sha256(content)` 是两个命名空间: 入站内容落地后,捕获管线按内容 hash
/// 点查永远落空,反环守卫必然漏 —— 远端每条内容都会被剪贴板回显重推成
/// 第二行(2026-12-06 19:37 双气泡实证: 入站 0f736a79… vs 回显 70d26d19…)。
/// 内容原文是唯一跨 hash 命名空间稳定的落地证据。
///
/// A separate capability interface, same rationale as [RecentLookupStore]:
/// callers capability-detect (`store is RecentTextLookupStore`) so existing
/// fakes stay source-compatible.
abstract class RecentTextLookupStore {
  /// The newest TEXT row whose payload equals [text] (same
  /// MAX(server_ts, client_ts) ordering the history list displays), or null
  /// when no landed row carries that content.
  Future<RecentItem?> findRecentByText(String text);
}

/// How many favorites a screen loads at most; the rest stays stored and
/// unaffected on the hub (PRD §8 E14).
const int kFavoriteLoadLimit = 1000;

/// Optional capability of a [LocalStore]: the favorite sync state and the
/// "all favorites + most recent unpinned" load (favorites iteration, T-8).
///
/// A SEPARATE interface for the same reason as [QueueSnapshotStore]: callers
/// capability-detect it (`store is FavoriteStore`), so existing fakes stay
/// source-compatible.
abstract class FavoriteStore {
  /// Rows whose favorite change is still waiting for the hub
  /// (`pin_sync = pending`), oldest first — i.e. the outbox.
  Future<List<RecentItem>> getPendingFavorites();

  /// Keys of every locally favorited row, with no cap.
  Future<List<String>> getPinnedKeys();

  /// The row keyed [dedupHash], or null when there is none.
  Future<RecentItem?> getRecentByKey(String dedupHash);

  /// The rows behind [keys] that exist; chunking is the implementation's job.
  Future<List<RecentItem>> getRecentByKeys(Iterable<String> keys);

  /// Writes the sync state of one row; a no-op when the row is absent.
  Future<void> setPinSync(String dedupHash, PinSync state);

  /// Up to [favoriteLimit] favorites plus up to [unpinnedLimit] newest
  /// unpinned rows, merged and ordered by `server_ts` DESC.
  Future<List<RecentItem>> getRecentWithFavorites({
    required int unpinnedLimit,
    int favoriteLimit = kFavoriteLoadLimit,
  });
}

/// Optional capability of a [LocalStore]: the pending-delete outbox and the
/// delete cursor used by reconciliation (protocol addendum "favorites" §5).
///
/// Local rows are hard-deleted, so a delete that still has to reach the hub
/// cannot live on its row — it lives in its own table, written in the SAME
/// transaction as the row (PRD §8 E24).
abstract class DeleteOutboxStore {
  /// In one transaction: hard-delete the row and queue the delete.
  Future<void> deleteAndEnqueue(String dedupHash);

  /// In one transaction: write [item] back as a row and drop the queued
  /// delete of its key. Undo uses it, and so does a clip landing under a key
  /// that is still queued — the delete is withdrawn (PRD §8 E22).
  Future<void> restoreAndDequeue(RecentItem item);

  /// A delete that happened elsewhere: hard-delete the local row if there is
  /// one and drop the queued delete of that key either way. Returns whether a
  /// row was really deleted.
  Future<bool> removeRemote(String dedupHash);

  /// Drops the queued delete of [dedupHash] ONLY — the row (if it re-landed)
  /// is untouched. The outbox flush confirms its own DELETEs with this; the
  /// E5 re-read (user re-copied the content while the frame flew) must never
  /// turn a flush confirmation into a row delete.
  Future<void> dequeue(String dedupHash);

  /// Queued keys in arrival order.
  Future<List<String>> getPendingDeletes();

  /// The delete cursor of the last reconciliation; 0 before the first.
  Future<int> getDeletedCursor();

  /// Saves the delete cursor.
  Future<void> setDeletedCursor(int value);
}

/// Desktop [LocalStore] backed by sqflite_common_ffi (pure-Dart SQLite).
///
/// The database file lives in the application-support directory in production.
/// For tests an in-memory path ([inMemoryDatabasePath]) can be supplied via
/// [factory] + [dbPath].
class SqfliteLocalStore
    implements
        LocalStore,
        QueueSnapshotStore,
        RecentLookupStore,
        RecentTouchStore,
        RecentTextLookupStore,
        FavoriteStore,
        DeleteOutboxStore {
  SqfliteLocalStore._(this._db);

  final Database _db;

  // ---- Schema constants -------------------------------------------------

  static const _tableCursor = 'cursor';
  static const _tableRecent = 'recent_items';

  /// Single-row blob slot for the offline-queue snapshot (T-F09).
  static const _tableQueueSnapshot = 'queue_snapshot';

  /// One row per delete that has not reached the hub yet (schema v3).
  static const _tablePendingDeletes = 'pending_deletes';

  /// Single-row id used for the cursor table (only one cursor per device).
  static const _cursorRowId = 0;

  /// Single-row id used for the queue-snapshot table (one backlog per device).
  static const _queueSnapshotRowId = 0;

  /// SQLite binds a bounded number of variables per statement (999 on older
  /// builds); `IN (...)` lookups are chunked below that.
  static const _keyChunkSize = 500;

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
        // v3: adds pin_sync, pending_deletes and cursor.deleted_cursor.
        version: _schemaVersion,
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
    return SqfliteLocalStore._(db);
  }

  static const _schemaVersion = 3;

  static Future<void> _createSchema(Database db, int version) async {
    final batch = db.batch();
    // Cursor: single-row key-value (id constant = 0).
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_tableCursor (
        id             INTEGER PRIMARY KEY,
        server_ts      INTEGER NOT NULL,
        deleted_cursor INTEGER NOT NULL DEFAULT 0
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
        pinned        INTEGER NOT NULL DEFAULT 0,
        pin_sync      TEXT NOT NULL DEFAULT 'none'
      )
    ''');
    // Index for efficient getRecent(limit ORDER BY server_ts DESC).
    batch.execute('''
      CREATE INDEX IF NOT EXISTS idx_recent_server_ts
        ON $_tableRecent (server_ts DESC)
    ''');
    // Index for the favorites half of getRecentWithFavorites.
    batch.execute('''
      CREATE INDEX IF NOT EXISTS idx_recent_pinned
        ON $_tableRecent (pinned, server_ts DESC)
    ''');
    _createQueueSnapshotTable(batch);
    _createPendingDeletesTable(batch);
    await batch.commit(noResult: true);
  }

  /// v1 → v2: adds the offline-queue snapshot slot to existing databases.
  /// v2 → v3: adds the favorite sync state, the pending-delete table and the
  /// delete cursor. Existing rows keep their data; `pin_sync` takes its
  /// default and nothing is backfilled.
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
    if (oldVersion < 3) {
      final batch = db.batch();
      batch.execute(
        "ALTER TABLE $_tableRecent ADD COLUMN pin_sync TEXT NOT NULL DEFAULT 'none'",
      );
      batch.execute('''
        CREATE INDEX IF NOT EXISTS idx_recent_pinned
          ON $_tableRecent (pinned, server_ts DESC)
      ''');
      _createPendingDeletesTable(batch);
      batch.execute(
        'ALTER TABLE $_tableCursor ADD COLUMN deleted_cursor INTEGER NOT NULL DEFAULT 0',
      );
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

  static void _createPendingDeletesTable(Batch batch) {
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_tablePendingDeletes (
        dedup_hash TEXT PRIMARY KEY NOT NULL,
        queued_at  INTEGER NOT NULL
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
    // An UPDATE, not a REPLACE: replacing the row would reset deleted_cursor.
    final updated = await _db.update(
      _tableCursor,
      {'server_ts': serverTs},
      where: 'id = ?',
      whereArgs: [_cursorRowId],
    );
    if (updated == 0) {
      await _db.insert(
        _tableCursor,
        {'id': _cursorRowId, 'server_ts': serverTs},
      );
    }
  }

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final rows = await _db.query(
      _tableRecent,
      // 2026-12 同文再复制提到最新: MAX(server_ts, client_ts) — a re-copied
      // row (client_ts touched to now) floats above its old server_ts slot;
      // untouched rows keep the plain server_ts order (client_ts <= server_ts
      // for every row the hub authored or the watcher recorded).
      orderBy: 'MAX(server_ts, client_ts) DESC',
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
  Future<int?> recentClientTs(String dedupHash) async {
    final rows = await _db.query(
      _tableRecent,
      columns: ['client_ts'],
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['client_ts'] as int?;
  }

  @override
  Future<RecentItem?> touchRecent(String dedupHash, int clientTs) async {
    final updated = await _db.update(
      _tableRecent,
      {'client_ts': clientTs},
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
    );
    if (updated == 0) return null;
    final rows = await _db.query(
      _tableRecent,
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
      limit: 1,
    );
    return rows.isEmpty ? null : _rowToItem(rows.first);
  }

  @override
  Future<RecentItem?> findRecentByText(String text) async {
    // Same ordering the history list displays (getRecent uses
    // MAX(server_ts, client_ts) DESC): the row found here IS the row the
    // user sees on top, so a touch afterwards keeps exactly one visible row.
    final rows = await _db.query(
      _tableRecent,
      where: 'type = ? AND payload = ?',
      whereArgs: [ClipItemType.text.columnValue, text],
      orderBy: 'MAX(server_ts, client_ts) DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _rowToItem(rows.first);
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

  /// Whether this wrapper and [other] share the same underlying sqflite
  /// [Database] handle.
  ///
  /// `sqflite` defaults to `singleInstance: true`, so opening the same path
  /// twice produces two distinct [SqfliteLocalStore] wrappers backed by one
  /// shared [Database] — closing the second wrapper would silently close the
  /// first one too.
  bool sharesDatabaseWith(Object other) =>
      other is SqfliteLocalStore && identical(_db, other._db);

  @override
  Future<void> close() => _db.close();

  // ---- FavoriteStore implementation -------------------------------------

  @override
  Future<List<RecentItem>> getPendingFavorites() async {
    final rows = await _db.query(
      _tableRecent,
      where: 'pin_sync = ?',
      whereArgs: [PinSync.pending.columnValue],
      orderBy: 'server_ts ASC',
    );
    return rows.map(_rowToItem).toList(growable: false);
  }

  @override
  Future<List<String>> getPinnedKeys() async {
    final rows = await _db.query(
      _tableRecent,
      columns: ['dedup_hash'],
      where: 'pinned = 1',
      orderBy: 'server_ts DESC',
    );
    return rows
        .map((row) => row['dedup_hash'] as String)
        .toList(growable: false);
  }

  @override
  Future<RecentItem?> getRecentByKey(String dedupHash) async {
    final rows = await _db.query(
      _tableRecent,
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
      limit: 1,
    );
    return rows.isEmpty ? null : _rowToItem(rows.first);
  }

  @override
  Future<List<RecentItem>> getRecentByKeys(Iterable<String> keys) async {
    final out = <RecentItem>[];
    var chunk = <String>[];
    for (final key in keys) {
      chunk.add(key);
      if (chunk.length == _keyChunkSize) {
        await _appendRecentByKeys(chunk, out);
        chunk = <String>[];
      }
    }
    if (chunk.isNotEmpty) {
      await _appendRecentByKeys(chunk, out);
    }
    return out;
  }

  Future<void> _appendRecentByKeys(
    List<String> keys,
    List<RecentItem> out,
  ) async {
    final rows = await _db.query(
      _tableRecent,
      where: 'dedup_hash IN (${List.filled(keys.length, '?').join(', ')})',
      whereArgs: keys,
    );
    out.addAll(rows.map(_rowToItem));
  }

  @override
  Future<void> setPinSync(String dedupHash, PinSync state) async {
    await _db.update(
      _tableRecent,
      {'pin_sync': state.columnValue},
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
    );
  }

  @override
  Future<List<RecentItem>> getRecentWithFavorites({
    required int unpinnedLimit,
    int favoriteLimit = kFavoriteLoadLimit,
  }) async {
    final favorites = await _db.query(
      _tableRecent,
      where: 'pinned = 1',
      orderBy: 'server_ts DESC',
      limit: favoriteLimit,
    );
    final unpinned = await _db.query(
      _tableRecent,
      where: 'pinned = 0',
      orderBy: 'server_ts DESC',
      limit: unpinnedLimit,
    );
    return _mergeByServerTsDesc(
      favorites.map(_rowToItem),
      unpinned.map(_rowToItem),
    );
  }

  /// Merges two lists that are each ordered by `server_ts` DESC into one list
  /// ordered the same way; a tie keeps the favorite first. The list sort in
  /// `dart:core` is not guaranteed stable, so this merges by hand.
  static List<RecentItem> _mergeByServerTsDesc(
    Iterable<RecentItem> first,
    Iterable<RecentItem> second,
  ) {
    final a = first.toList(growable: false);
    final b = second.toList(growable: false);
    final out = <RecentItem>[];
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      out.add(a[i].serverTs >= b[j].serverTs ? a[i++] : b[j++]);
    }
    out.addAll(a.skip(i));
    out.addAll(b.skip(j));
    return out;
  }

  // ---- DeleteOutboxStore implementation ---------------------------------

  @override
  Future<void> deleteAndEnqueue(String dedupHash) async {
    await _db.transaction((txn) async {
      await txn.delete(
        _tableRecent,
        where: 'dedup_hash = ?',
        whereArgs: [dedupHash],
      );
      await txn.insert(
        _tablePendingDeletes,
        {
          'dedup_hash': dedupHash,
          'queued_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  @override
  Future<void> restoreAndDequeue(RecentItem item) async {
    await _db.transaction((txn) async {
      await txn.insert(
        _tableRecent,
        _itemToRow(item),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete(
        _tablePendingDeletes,
        where: 'dedup_hash = ?',
        whereArgs: [item.dedupHash],
      );
    });
  }

  @override
  Future<bool> removeRemote(String dedupHash) async {
    return _db.transaction((txn) async {
      final removed = await txn.delete(
        _tableRecent,
        where: 'dedup_hash = ?',
        whereArgs: [dedupHash],
      );
      await txn.delete(
        _tablePendingDeletes,
        where: 'dedup_hash = ?',
        whereArgs: [dedupHash],
      );
      return removed > 0;
    });
  }

  @override
  Future<void> dequeue(String dedupHash) async {
    await _db.delete(
      _tablePendingDeletes,
      where: 'dedup_hash = ?',
      whereArgs: [dedupHash],
    );
  }

  @override
  Future<List<String>> getPendingDeletes() async {
    final rows = await _db.query(
      _tablePendingDeletes,
      columns: ['dedup_hash'],
      // rowid breaks ties between deletes queued in the same millisecond.
      orderBy: 'queued_at ASC, rowid ASC',
    );
    return rows
        .map((row) => row['dedup_hash'] as String)
        .toList(growable: false);
  }

  @override
  Future<int> getDeletedCursor() async {
    final rows = await _db.query(
      _tableCursor,
      columns: ['deleted_cursor'],
      where: 'id = ?',
      whereArgs: [_cursorRowId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return rows.first['deleted_cursor'] as int? ?? 0;
  }

  @override
  Future<void> setDeletedCursor(int value) async {
    final updated = await _db.update(
      _tableCursor,
      {'deleted_cursor': value},
      where: 'id = ?',
      whereArgs: [_cursorRowId],
    );
    if (updated == 0) {
      // No sync cursor yet: the row is created with one of 0, which callers
      // already treat as "never synced" (getCursor() ?? 0).
      await _db.insert(_tableCursor, {
        'id': _cursorRowId,
        'server_ts': 0,
        'deleted_cursor': value,
      });
    }
  }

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
      'pin_sync': item.pinSync.columnValue,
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
      pinSync: PinSync.fromColumn(row['pin_sync'] as String),
    );
  }
}
