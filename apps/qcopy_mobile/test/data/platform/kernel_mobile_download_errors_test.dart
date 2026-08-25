// T-35 (AC-T35-4 / AC-T35-5): failure triage and transport strategy of the
// real lazy-download service — the four FileHttpTransfer error classes map
// to distinguishable failed states, NOT_FOUND/QUOTA are non-retryable,
// sha256 mismatch auto-cleans, network failures keep the partial for a
// Range resume, and WS-unavailable transfers fall back to REST.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'download_service_test_utils.dart';
import 'package:qcopy_mobile/domain/seams/mobile_download_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  test('AC-T35-4 NOT_FOUND is terminal: failed state, no retry transfer',
      () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    h.http.handler = (endpoint, start, end) async {
      if (start == 0) {
        throw const FileNotFoundException('blob gone');
      }
      return const RangeResponse(<int>[], 0);
    };

    await h.service.download(fileItem(key));
    await h.flush();

    final last = h.lastFor(key)!;
    expect(last.status, DownloadStatus.failed);
    expect(last.errorCode, 'NOT_FOUND');
    expect(h.http.callsFor(key).length, 1);

    // Retry is refused — zero additional network calls.
    await h.service.retry(fileItem(key));
    await h.flush();
    expect(h.http.callsFor(key).length, 1);
    expect(h.lastFor(key)!.status, DownloadStatus.failed);
    expect(h.lastFor(key)!.errorCode, 'NOT_FOUND');
  });

  test('AC-T35-4 QUOTA_EXCEEDED is terminal: failed state, no retry '
      'transfer', () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    h.http.handler = (endpoint, start, end) async {
      throw const QuotaExceededException('quota full');
    };

    await h.service.download(fileItem(key));
    await h.flush();

    final last = h.lastFor(key)!;
    expect(last.status, DownloadStatus.failed);
    expect(last.errorCode, 'QUOTA_EXCEEDED');

    await h.service.retry(fileItem(key));
    await h.flush();
    expect(h.http.callsFor(key).length, 1);
    expect(h.lastFor(key)!.errorCode, 'QUOTA_EXCEEDED');
  });

  test('AC-T35-4 sha256 mismatch: corrupted cleanup + INTEGRITY_FAIL state',
      () async {
    // The served bytes hash to a DIFFERENT key than the requested one.
    final served = List<int>.generate(60, (i) => 9 + i);
    final wrongKey = await keyOf(List<int>.generate(60, (i) => i));
    final h = await DownloadHarness.pump(content: served, restChunkBytes: 30);
    addTearDown(h.dispose);

    await h.service.download(fileItem(wrongKey));
    await h.flush();

    final last = h.lastFor(wrongKey)!;
    expect(last.status, DownloadStatus.failed);
    expect(last.errorCode, 'INTEGRITY_FAIL');
    // Auto-cleanup: neither the final entry nor the staged partial remains.
    expect(await h.cache.has(wrongKey), isFalse);
    expect(File(await h.partPath(wrongKey)).existsSync(), isFalse);
  });

  test('AC-T35-4 network failure is retryable and the retry succeeds',
      () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    h.http.handler = (endpoint, start, end) async {
      final callIndex = h.http.callsFor(key).length; // 1-based current call
      if (callIndex == 2) {
        // Page 0 landed; the follow-up request dies (network drop).
        throw const FileHttpException(503, 'UNAVAILABLE', 'socket reset');
      }
      final to = (end == null ? content.length : end + 1)
          .clamp(start, content.length);
      return RangeResponse(content.sublist(start, to), content.length);
    };

    await h.service.download(fileItem(key));
    await h.flush();

    final failed = h.lastFor(key)!;
    expect(failed.status, DownloadStatus.failed);
    expect(failed.errorCode, 'NETWORK_ERROR');
    // The fetched page stays staged for the resume (AC-T35-5 precondition).
    expect(File(await h.partPath(key)).lengthSync(), 30);
    expect(await h.cache.has(key), isFalse);

    // Retry goes back to the network and completes.
    await h.service.retry(fileItem(key));
    await h.flush();

    expect(h.lastFor(key)!.status, DownloadStatus.done);
    expect(await h.cache.has(key), isTrue);
  });

  test('AC-T35-5 WS unavailable → REST fallback with signed Range paging',
      () async {
    final content = List<int>.generate(60, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(
      content: content,
      transportStatus: TransportStatus.closed,
      restChunkBytes: 30,
    );
    addTearDown(h.dispose);

    await h.service.download(fileItem(key));
    await h.flush();

    expect(h.lastFor(key)!.status, DownloadStatus.done);
    expect(await h.cache.has(key), isTrue);

    // Kernel FileDownloader contract: GET /api/files/:key/download pages
    // with inclusive ranges + the four signed X-QCopy headers.
    final calls = h.http.callsFor(key);
    expect(calls.length, 2);
    expect(calls.first.endpoint.toString(),
        'https://hub.test:8443/api/files/$key/download');
    expect(calls.first.start, 0);
    expect(calls.first.end, 29);
    expect(calls[1].start, 30);
    expect(calls[1].end, 59);
    for (final call in calls) {
      expect(call.headers.keys, containsAll(<String>[
        'X-QCopy-Device',
        'X-QCopy-Ts',
        'X-QCopy-Nonce',
        'X-QCopy-Sig',
      ]));
      expect(call.headers['X-QCopy-Device'], 'device-1');
    }
  });

  test('AC-T35-5 interrupted REST transfer resumes from the partial offset '
      '(Range header assertion)', () async {
    final content = List<int>.generate(90, (i) => i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(restChunkBytes: 30);
    addTearDown(h.dispose);

    h.http.handler = (endpoint, start, end) async {
      final callIndex = h.http.callsFor(key).length; // 1-based current call
      if (callIndex == 2) {
        // Attempt 1: page 0 landed, then the network dies.
        throw const FileHttpException(599, 'IO', 'connection reset');
      }
      // Attempt 2 resumes at 30 and pages through to 90.
      final to = (end == null ? content.length : end + 1)
          .clamp(start, content.length);
      return RangeResponse(content.sublist(start, to), content.length);
    };

    await h.service.download(fileItem(key));
    await h.flush();
    expect(h.lastFor(key)!.errorCode, 'NETWORK_ERROR');
    expect(File(await h.partPath(key)).lengthSync(), 30);

    await h.service.retry(fileItem(key));
    await h.flush();

    final calls = h.http.callsFor(key);
    expect(calls.length, 4);
    // The retry's FIRST request resumes at byte 30, not 0 (Range header).
    expect(calls[1].start, 30);
    expect(calls[1].end, 59);
    expect(calls[2].start, 30);
    expect(calls[2].end, 59);
    expect(calls[3].start, 60);
    expect(calls[3].end, 89);

    expect(h.lastFor(key)!.status, DownloadStatus.done);
    expect(File(await h.cache.pathFor(key)).lengthSync(), 90);
    expect(File(await h.partPath(key)).existsSync(), isFalse);
  });

  test('AC-T35-5 WS path: connected transport downloads via FileDownloader '
      'without touching REST', () async {
    final content = List<int>.generate(60, (i) => 3 + i);
    final key = await keyOf(content);
    final h = await DownloadHarness.pump(
      transportStatus: TransportStatus.connected,
    );
    addTearDown(h.dispose);
    h.transport.wsContent = content;

    await h.service.download(fileItem(key));
    await h.flush();

    expect(h.lastFor(key)!.status, DownloadStatus.done);
    expect(await h.cache.has(key), isTrue);
    expect(File(await h.cache.pathFor(key)).readAsBytesSync(), content);

    // WS primary: one DOWNLOAD_FILE envelope, zero REST range calls.
    expect(
      h.transport.sent.where((m) => m.type == MessageType.downloadFile).length,
      1,
    );
    expect(h.http.calls, isEmpty);
  });
}
