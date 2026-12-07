// TransferQueueStore — persisted oversized-capture queue (transfer_queue.json).
//
// Guards the persistence contract of the 2026-12 size-limit iteration:
// corrupt/missing files degrade to an empty queue (E9), rows are validated
// line-by-line, unknown schema versions read as empty (no migration), and
// re-saving the same path+sizeBytes merge key refreshes the row in place
// (E2) instead of duplicating it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/services/transfer_queue_store.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('qcopy_transfer_queue_test');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  TransferQueueStore storeOver(Directory dir) =>
      TransferQueueStore(resolveBaseDir: () async => dir);

  QueuedTransfer row({
    String id = 'id-1',
    String path = 'D:/tmp/file.zip',
    String name = 'file.zip',
    int sizeBytes = 19329000,
    int capturedAtMs = 1765000000000,
    QueuedTransferStatus status = QueuedTransferStatus.pending,
    String? failCode,
  }) =>
      QueuedTransfer(
        id: id,
        path: path,
        name: name,
        sizeBytes: sizeBytes,
        capturedAtMs: capturedAtMs,
        status: status,
        failCode: failCode,
      );

  test('a missing queue file loads as an empty queue', () async {
    expect(await storeOver(temp).load(), isEmpty);
  });

  test('save + fresh-instance load restores rows unchanged (AC-T1-3)',
      () async {
    final rows = [
      row(
        id: 'a',
        path: 'D:/a/one.zip',
        name: 'one.zip',
        sizeBytes: 1000,
        capturedAtMs: 111,
      ),
      row(
        id: 'b',
        path: 'D:/b/two.png',
        name: 'two.png',
        sizeBytes: 2000,
        capturedAtMs: 222,
      ),
      row(
        id: 'c',
        path: 'D:/c/three.docx',
        name: 'three.docx',
        sizeBytes: 3000,
        capturedAtMs: 333,
        status: QueuedTransferStatus.failed,
        failCode: 'OFFLINE',
      ),
    ];

    await storeOver(temp).save(rows);

    final loaded = await storeOver(temp).load();
    expect(loaded.length, 3);
    expect(loaded[0].id, 'a');
    expect(loaded[0].path, 'D:/a/one.zip');
    expect(loaded[0].name, 'one.zip');
    expect(loaded[0].sizeBytes, 1000);
    expect(loaded[0].capturedAtMs, 111);
    expect(loaded[0].status, QueuedTransferStatus.pending);
    expect(loaded[1].id, 'b');
    expect(loaded[2].status, QueuedTransferStatus.failed);
    expect(loaded[2].failCode, 'OFFLINE');
  });

  test('a corrupt queue file degrades to an empty queue (E9)', () async {
    File('${temp.path}/transfer_queue.json')
        .writeAsStringSync('{not json at all');

    expect(await storeOver(temp).load(), isEmpty);
  });

  test('a non-map envelope reads as an empty queue', () async {
    File('${temp.path}/transfer_queue.json').writeAsStringSync('[]');

    expect(await storeOver(temp).load(), isEmpty);
  });

  test('an unknown schema reads as an empty queue, no migration (E9)',
      () async {
    final raw = row().toJson();
    File('${temp.path}/transfer_queue.json').writeAsStringSync(
      jsonEncode({'schema': 99, 'rows': [raw]}),
    );

    expect(await storeOver(temp).load(), isEmpty);
  });

  test('bad rows are dropped line-by-line; good rows survive (E9)', () async {
    File('${temp.path}/transfer_queue.json').writeAsStringSync(jsonEncode({
      'schema': 1,
      'rows': [
        row(id: 'good-1').toJson(),
        'not-a-row',
        {'id': 'missing-name', 'path': 'D:/x', 'sizeBytes': 1, 'capturedAtMs': 1, 'status': 'pending'},
        {
          'id': 'bad-size',
          'path': 'D:/x',
          'name': 'x',
          'sizeBytes': 'not-an-int',
          'capturedAtMs': 1,
          'status': 'pending',
        },
        {
          'id': 'bad-status',
          'path': 'D:/x',
          'name': 'x',
          'sizeBytes': 1,
          'capturedAtMs': 1,
          'status': 'uploading',
        },
        row(id: 'good-2', path: 'D:/y/other.zip').toJson(),
      ],
    }));

    final loaded = await storeOver(temp).load();
    expect(loaded.map((r) => r.id), ['good-1', 'good-2']);
  });

  test('E2 merge: re-saving the same path+size refreshes the row in place',
      () async {
    final store = storeOver(temp);
    await store.save([row(id: 'old', capturedAtMs: 1000)]);

    // Same path + sizeBytes (merge key), new id + newer timestamp.
    await store.save([
      row(id: 'old', capturedAtMs: 1000),
      row(id: 'new', capturedAtMs: 2000),
    ]);

    final loaded = await storeOver(temp).load();
    expect(loaded.length, 1);
    expect(loaded.single.id, 'new');
    expect(loaded.single.capturedAtMs, 2000);
  });

  test('E2 merge also collapses duplicates within a single save call',
      () async {
    await storeOver(temp).save([
      row(id: 'first', capturedAtMs: 1000),
      row(id: 'second', capturedAtMs: 2000),
    ]);

    final loaded = await storeOver(temp).load();
    expect(loaded.length, 1);
    expect(loaded.single.id, 'second');
    expect(loaded.single.capturedAtMs, 2000);
  });

  test('merge key is path + sizeBytes — neighbours stay separate rows (E2)',
      () async {
    final loaded = await storeOver(temp)
        .load(); // sanity: empty store loads fine before writes
    expect(loaded, isEmpty);

    await storeOver(temp).save([
      row(id: 'same-path-diff-size', path: 'D:/x/f.zip', sizeBytes: 1),
      row(id: 'same-path-other-size', path: 'D:/x/f.zip', sizeBytes: 2),
      row(id: 'diff-path-same-size', path: 'D:/y/f.zip', sizeBytes: 1),
    ]);

    final saved = await storeOver(temp).load();
    expect(saved.length, 3);
  });

  test('failCode persists only on failed rows', () async {
    await storeOver(temp).save([
      row(id: 'failed', status: QueuedTransferStatus.failed, failCode: 'OFFLINE'),
      row(
        id: 'pending-with-stray-code',
        path: 'D:/z/other.bin',
        failCode: 'SHOULD-NOT-SURVIVE',
      ),
      row(
        id: 'failed-no-code',
        path: 'D:/z/no-code.bin',
        status: QueuedTransferStatus.failed,
      ),
    ]);

    final loaded = await storeOver(temp).load();
    final byId = {for (final r in loaded) r.id: r};
    expect(byId['failed']!.failCode, 'OFFLINE');
    expect(byId['pending-with-stray-code']!.failCode, isNull);
    expect(byId['failed-no-code']!.failCode, isNull);
  });

  test('the persisted envelope carries schema 1 and a rows list', () async {
    await storeOver(temp).save([row()]);

    final decoded =
        jsonDecode(File('${temp.path}/transfer_queue.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(decoded['schema'], 1);
    expect(decoded['rows'], isA<List<dynamic>>());
  });
}
