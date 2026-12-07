/// File-backed [TransferQueueRepository] — `transfer_queue.json` in the app
/// support dir (same directory as `window_prefs.json`, arch §3.2).
///
/// Defensive by contract: a missing or corrupt file reads as an empty queue
/// and never blocks startup (E9); unknown schema versions read as empty (no
/// migration); bad rows are dropped line-by-line with a log; saves are full
/// rewrites with `flush: true` so "persisted" means fsync'd. The merge key
/// (path + sizeBytes, E2) is enforced on save as a file-format invariant so
/// the queue file can never hold duplicate rows regardless of the caller.
library;

import 'dart:convert';
import 'dart:io';

import 'package:qcopy_app/core/di/debug_log.dart'
    show logPipeline, logPipelineError;
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';

/// Resolves the directory the queue file lives in.
typedef TransferQueueDirResolver = Future<Directory> Function();

class TransferQueueStore implements TransferQueueRepository {
  /// Creates the store; inject the same base-dir resolver as
  /// [WindowPreferences] so both files share the data root.
  TransferQueueStore({required TransferQueueDirResolver resolveBaseDir})
      : _resolveBaseDir = resolveBaseDir;

  static const String _fileName = 'transfer_queue.json';
  static const int _schema = 1;
  static const String _logTag = 'queue.store';

  final TransferQueueDirResolver _resolveBaseDir;

  @override
  Future<List<QueuedTransfer>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        logPipeline(_logTag, 'load: envelope is not a map — treating as empty');
        return const [];
      }
      if (decoded['schema'] != _schema) {
        logPipeline(_logTag,
            'load: unknown schema (${decoded['schema']}) — treating as empty, no migration');
        return const [];
      }
      final rawRows = decoded['rows'];
      if (rawRows is! List) {
        logPipeline(_logTag, 'load: rows is not a list — treating as empty');
        return const [];
      }
      final rows = <QueuedTransfer>[];
      for (final raw in rawRows) {
        final parsed = QueuedTransfer.tryFromJson(raw);
        if (parsed == null) {
          logPipeline(_logTag, 'load: dropped a malformed row');
          continue;
        }
        rows.add(parsed);
      }
      return rows;
    } on Object catch (e, st) {
      logPipelineError(_logTag, e, st);
      return const [];
    }
  }

  @override
  Future<void> save(List<QueuedTransfer> rows) async {
    // E2 file invariant: one row per path+sizeBytes merge key. The first
    // occurrence keeps its list position; later duplicates overwrite its
    // content, so a re-capture refreshes capturedAtMs without adding a row.
    final byKey = <(String, int), QueuedTransfer>{};
    for (final row in rows) {
      byKey[row.mergeKey] = row;
    }
    final deduped = byKey.values.toList();
    try {
      final file = await _file();
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'schema': _schema,
          'rows': <Map<String, dynamic>>[
            for (final row in deduped) row.toJson(),
          ],
        }),
        flush: true,
      );
    } on Object catch (e, st) {
      // The in-memory state lives with the controller; the next change
      // rewrites the file. Never propagate a disk failure to the caller.
      logPipelineError(_logTag, e, st);
    }
  }

  Future<File> _file() async {
    final base = await _resolveBaseDir();
    return File('${base.path}/$_fileName');
  }
}
