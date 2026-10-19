// T-35 (AC-T35-2 / AC-T35-3): real lazy-download service — lifecycle state
// machine, concurrency (max 2 parallel / same-key serial / cancel) and the
// sandbox cache short-circuit. All transfer goes through fakes (task rule).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'download_service_test_utils.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  test('AC-T35-2 lifecycle: idle → queued → running{n}% → done', () async {
    // 100 bytes over 40-byte pages → 0.4 / 0.8 / EOF.
    final content = List<int>.generate(100, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(
      content: content,
      restChunkBytes: 40,
    );
    addTearDown(h.dispose);

    await h.service.download(fileItem(key));
    await h.flush();

    expect(h.statusesFor(key), containsAllInOrder([
      DownloadStatus.queued,
      DownloadStatus.running,
      DownloadStatus.done,
    ]));
    expect(h.fractionsFor(key), containsAll([0.4, 0.8]));
    expect(h.lastFor(key)!.status, DownloadStatus.done);
    // Completed download is recorded in the sandbox cache (AC-T35-3).
    expect(await h.cache.has(key), isTrue);
    final cached = File(await h.cache.pathFor(key));
    expect(await cached.length(), 100);
  });

  // Regression (2026-10-18 下载失败): a RELAYED clip's dedup hash is the HUB's
  // sha256(device|client_ts|content), not the blob key — the real key rides in
  // the item's file metadata. The service used to fetch the dedup hash and got
  // 410 FILE_MISSING from the hub.
  test('a relayed clip fetches its metadata storage key, not the dedup hash',
      () async {
    final content = List<int>.generate(64, (i) => i);
    final blobKey = await keyOf(content);
    const dedupHash =
        '72393366ba906c2b800c334f465a19de7beb4549cb1aa900887d815169e8f8ca';
    final item = RecentItem(
      dedupHash: dedupHash,
      type: ClipItemType.fileSmall,
      payload: FileMetadata(
        filename: 'clipboard-image',
        mime: 'image/png',
        size: content.length,
        storageKey: blobKey,
      ).encodePayload(),
      serverTs: 100,
      clientTs: 90,
    );
    final h = await DownloadHarness.pump(content: content);
    addTearDown(h.dispose);

    await h.service.download(item);
    await h.flush();

    expect(h.lastFor(dedupHash)!.status, DownloadStatus.done);
    expect(h.http.callsFor(blobKey), isNotEmpty, reason: 'fetched the blob key');
    expect(h.http.callsFor(dedupHash), isEmpty,
        reason: 'the dedup hash is not a blob key — fetching it is the 410');
    // Cached under the BLOB key, and localPath resolves through the same key.
    expect(await h.cache.has(blobKey), isTrue);
    expect(await h.service.localPath(item), await h.cache.pathFor(blobKey));
  });

  test('AC-T35-2 max 2 parallel: third task waits queued, starts on slot '
      'release', () async {
    final contentA = List<int>.generate(60, (i) => i);
    final contentB = List<int>.generate(60, (i) => 100 + i);
    final contentC = List<int>.generate(60, (i) => 200 + i);
    final keyA = await keyOf(contentA);
    final keyB = await keyOf(contentB);
    final keyC = await keyOf(contentC);
    final h = await DownloadHarness.pump(
      restChunkBytes: 30,
    );
    addTearDown(h.dispose);

    // Gate every Range call until the test releases it.
    final gates = <String, Completer<void>>{};
    h.http.handler = (endpoint, start, end) async {
      final key = endpoint.pathSegments[endpoint.pathSegments.length - 2];
      gates.putIfAbsent('$key:$start', () => Completer<void>());
      await gates['$key:$start']!.future;
      final body = {keyA: contentA, keyB: contentB, keyC: contentC}[key]!;
      final to = (end == null ? body.length : end + 1)
          .clamp(start, body.length);
      return RangeResponse(body.sublist(start, to), body.length);
    };

    await h.service.download(fileItem(keyA));
    await h.service.download(fileItem(keyB));
    await h.service.download(fileItem(keyC));
    await h.flush();

    // Two slots → A and B in flight, C still queued.
    expect(h.http.callsFor(keyA), isNotEmpty);
    expect(h.http.callsFor(keyB), isNotEmpty);
    expect(h.http.callsFor(keyC), isEmpty);
    expect(h.statusesFor(keyC), contains(DownloadStatus.queued));
    expect(h.statusesFor(keyC), isNot(contains(DownloadStatus.running)));

    // Release A fully → its task settles → C takes the freed slot.
    gates['$keyA:0']!.complete();
    await h.flush();
    gates['$keyA:30']!.complete();
    await h.flush();

    expect(h.statusesFor(keyA), contains(DownloadStatus.done));
    expect(h.http.callsFor(keyC), isNotEmpty);
    expect(h.statusesFor(keyC), contains(DownloadStatus.running));

    gates['$keyC:0']!.complete();
    await h.flush();
    gates['$keyC:30']!.complete();
    await h.flush();

    // Release B so the harness settles before dispose.
    gates['$keyB:0']!.complete();
    await h.flush();
    gates['$keyB:30']!.complete();
    await h.flush();

    expect(h.lastFor(keyB)!.status, DownloadStatus.done);
    expect(h.lastFor(keyC)!.status, DownloadStatus.done);
  });

  test('AC-T35-2 same-key serial: second download while active is a no-op',
      () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    final gate = Completer<void>();
    h.http.handler = (endpoint, start, end) async {
      await gate.future;
      final to = (end == null ? content.length : end + 1)
          .clamp(start, content.length);
      return RangeResponse(content.sublist(start, to), content.length);
    };

    await h.service.download(fileItem(key));
    await h.flush();
    await h.service.download(fileItem(key)); // second tap — must not re-enter
    await h.flush();

    expect(h.http.callsFor(key).length, 1);
    gate.complete();
    await h.flush();
    expect(h.statusesFor(key).where((s) => s == DownloadStatus.queued).length,
        1);
  });

  test('AC-T35-2 cancel a running download returns it to idle and frees the '
      'slot for the queue', () async {
    final contentA = List<int>.generate(60, (i) => i);
    final contentB = List<int>.generate(60, (i) => 100 + i);
    final contentC = List<int>.generate(60, (i) => 200 + i);
    final keyA = await keyOf(contentA);
    final keyB = await keyOf(contentB);
    final keyC = await keyOf(contentC);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    final gates = <String, Completer<void>>{};
    final bodies = {keyA: contentA, keyB: contentB, keyC: contentC};
    h.http.handler = (endpoint, start, end) async {
      final key = endpoint.pathSegments[endpoint.pathSegments.length - 2];
      gates.putIfAbsent('$key:$start', () => Completer<void>());
      await gates['$key:$start']!.future;
      final body = bodies[key]!;
      final to = (end == null ? body.length : end + 1)
          .clamp(start, body.length);
      return RangeResponse(body.sublist(start, to), body.length);
    };

    await h.service.download(fileItem(keyA));
    await h.service.download(fileItem(keyB));
    await h.flush();
    await h.service.download(fileItem(keyC)); // queued — both slots held
    await h.flush();
    expect(h.http.callsFor(keyC), isEmpty);

    await h.service.cancel(fileItem(keyA));
    await h.flush();

    expect(h.lastFor(keyA)!.status, DownloadStatus.idle);
    // Freed slot dispatches the queued task immediately.
    expect(h.statusesFor(keyC), contains(DownloadStatus.running));
    expect(h.http.callsFor(keyC), isNotEmpty);

    // Release everything: A's in-flight page is dropped (no page 2), B and C
    // complete.
    gates['$keyA:0']!.complete();
    gates['$keyB:0']!.complete();
    gates['$keyC:0']!.complete();
    await h.flush();
    gates['$keyB:30']!.complete();
    gates['$keyC:30']!.complete();
    await h.flush();

    expect(h.http.callsFor(keyA).length, 1); // aborted after page 0
    expect(await h.cache.has(keyA), isFalse);
    expect(h.lastFor(keyB)!.status, DownloadStatus.done);
    expect(h.lastFor(keyC)!.status, DownloadStatus.done);
  });

  test('AC-T35-2 cancel a queued download removes it without transferring',
      () async {
    final content = List<int>.generate(60, (i) => i);
    final keyA = await keyOf(content);
    final contentB = List<int>.generate(60, (i) => 50 + i);
    final keyB = await keyOf(contentB);
    final contentC = List<int>.generate(60, (i) => 90 + i);
    final keyC = await keyOf(contentC);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    final gate = Completer<void>();
    h.http.handler = (endpoint, start, end) async {
      await gate.future;
      return const RangeResponse(<int>[], 0);
    };

    await h.service.download(fileItem(keyA));
    await h.service.download(fileItem(keyB));
    await h.flush();
    await h.service.download(fileItem(keyC)); // queued (both slots held)
    await h.flush();

    await h.service.cancel(fileItem(keyC));
    await h.flush();

    expect(h.lastFor(keyC)!.status, DownloadStatus.idle);
    expect(h.http.callsFor(keyC), isEmpty);

    // Releasing the gates must NOT start C (it was cancelled out of queue).
    gate.complete();
    await h.flush();
    expect(h.http.callsFor(keyC), isEmpty);
  });

  test('AC-T35-3 cache hit: second download short-circuits with zero '
      'network calls', () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(content: content, restChunkBytes: 30);
    addTearDown(h.dispose);

    await h.service.download(fileItem(key));
    await h.flush();
    expect(await h.cache.has(key), isTrue);
    final callsAfterFirst = h.http.calls.length;
    final doneCountAfterFirst =
        h.statusesFor(key).where((s) => s == DownloadStatus.done).length;

    await h.service.download(fileItem(key)); // second click — cache hit
    await h.flush();

    expect(h.http.calls.length, callsAfterFirst); // zero new transfers
    expect(h.lastFor(key)!.status, DownloadStatus.done);
    expect(h.statusesFor(key).where((s) => s == DownloadStatus.done).length,
        doneCountAfterFirst + 1);
  });

  test('AC-T35-3 retry delegates to download (task interface default)',
      () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(content: content, restChunkBytes: 30);
    addTearDown(h.dispose);

    await h.service.retry(fileItem(key));
    await h.flush();

    expect(h.lastFor(key)!.status, DownloadStatus.done);
    expect(h.http.callsFor(key), isNotEmpty);
  });
}
