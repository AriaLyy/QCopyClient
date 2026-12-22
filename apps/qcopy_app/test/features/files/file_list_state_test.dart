// T-24 RED: File list state unit tests (pure Dart, zero Flutter).
//
// Seams under test:
//   - FileMetadata (JSON encode/decode from RecentItem.payload)
//   - FileDownloadState (retryable logic per AC-T24-4)
//   - FileListViewState (filtering, computed views, download state lookup)
//
// AC coverage:
//   AC-T24-1  file_large stored as metadata, not auto-downloaded
//   AC-T24-3  downloaded cached → status downloaded
//   AC-T24-4  error classification: NOT_FOUND / QUOTA / timeout / integrity
//   AC-T24-5  focusKey for notification jump
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/file_view_options.dart'
    show FileCategoryNav;
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

RecentItem _fileLargeItem({
  required String hash,
  String filename = 'report.pdf',
  String mime = 'application/pdf',
  int size = 524288,
  String? storageKey,
  int serverTs = 3000,
  bool pinned = false,
  String? sourceDevice = 'Mac-MBP',
}) {
  final meta = FileMetadata(
    filename: filename,
    mime: mime,
    size: size,
    storageKey: storageKey ?? hash,
  );
  return RecentItem(
    dedupHash: hash,
    type: ClipItemType.fileLarge,
    payload: jsonEncode(meta.toJson()),
    serverTs: serverTs,
    clientTs: serverTs,
    sourceDevice: sourceDevice,
    pinned: pinned,
  );
}

RecentItem _fileSmallItem({
  required String hash,
  String filename = 'notes.txt',
  String mime = 'text/plain',
  int size = 1024,
  int serverTs = 4000,
}) {
  final meta = FileMetadata(
    filename: filename,
    mime: mime,
    size: size,
  );
  return RecentItem(
    dedupHash: hash,
    type: ClipItemType.fileSmall,
    payload: jsonEncode(meta.toJson()),
    serverTs: serverTs,
    clientTs: serverTs,
  );
}

RecentItem _textItem({
  required String hash,
  String text = 'hello',
  int serverTs = 1000,
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: text,
      serverTs: serverTs,
      clientTs: serverTs,
    );

void main() {
  // -----------------------------------------------------------------------
  // FileMetadata
  // -----------------------------------------------------------------------

  group('FileMetadata', () {
    test('toJson / fromJson round-trip preserves all fields', () {
      const meta = FileMetadata(
        filename: 'design.zip',
        mime: 'application/zip',
        size: 12582912,
        storageKey: 'abc123def456',
      );
      final json = meta.toJson();
      final restored = FileMetadata.fromJson(json);

      expect(restored.filename, 'design.zip');
      expect(restored.mime, 'application/zip');
      expect(restored.size, 12582912);
      expect(restored.storageKey, 'abc123def456');
    });

    test('encodePayload produces valid JSON string', () {
      const meta = FileMetadata(
        filename: 'file.pdf',
        mime: 'application/pdf',
        size: 100,
      );
      final encoded = meta.encodePayload();
      expect(() => jsonDecode(encoded), returnsNormally);

      final decoded = FileMetadata.decodePayload(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.filename, 'file.pdf');
    });

    test('decodePayload returns null on invalid JSON', () {
      final result = FileMetadata.decodePayload('not json');
      expect(result, isNull);
    });

    test('decodePayload returns null on plain text (legacy payload)', () {
      final result = FileMetadata.decodePayload('hello world');
      expect(result, isNull);
    });

    test('decodePayload handles missing optional fields', () {
      final encoded = jsonEncode({
        'filename': 'unknown.bin',
        'mime': 'application/octet-stream',
        'size': 0,
      });
      final decoded = FileMetadata.decodePayload(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.filename, 'unknown.bin');
      expect(decoded.storageKey, isNull);
    });
  });

  // -----------------------------------------------------------------------
  // FileDownloadState
  // -----------------------------------------------------------------------

  group('FileDownloadState', () {
    test('notDownloaded factory sets correct status', () {
      final state = FileDownloadState.notDownloaded();
      expect(state.status, DownloadStatus.notDownloaded);
      expect(state.progress, 0.0);
    });

    test('queued factory sets correct status', () {
      final state = FileDownloadState.queued();
      expect(state.status, DownloadStatus.queued);
    });

    test('downloading factory sets progress', () {
      final state = FileDownloadState.downloading(0.47);
      expect(state.status, DownloadStatus.downloading);
      expect(state.progress, closeTo(0.47, 0.001));
    });

    test('downloaded factory sets progress to 1.0', () {
      final state = FileDownloadState.downloaded();
      expect(state.status, DownloadStatus.downloaded);
      expect(state.progress, 1.0);
    });

    test('failed factory preserves error code', () {
      final state = FileDownloadState.failed(
        errorCode: 'NOT_FOUND',
        errorMessage: 'File gone',
      );
      expect(state.status, DownloadStatus.failed);
      expect(state.errorCode, 'NOT_FOUND');
    });

    // AC-T24-4: retryable logic per failure type

    test('isRetryable is false for NOT_FOUND (AC-T24-4)', () {
      final state = FileDownloadState.failed(errorCode: 'NOT_FOUND');
      expect(state.isRetryable, isFalse);
    });

    test('isRetryable is false for QUOTA_EXCEEDED (AC-T24-4)', () {
      final state = FileDownloadState.failed(errorCode: 'QUOTA_EXCEEDED');
      expect(state.isRetryable, isFalse);
    });

    test('isRetryable is false for INTEGRITY_FAIL (AC-T24-4)', () {
      final state = FileDownloadState.failed(errorCode: 'INTEGRITY_FAIL');
      expect(state.isRetryable, isFalse);
    });

    test('isRetryable is true for TIMEOUT (AC-T24-4)', () {
      final state = FileDownloadState.failed(errorCode: 'TIMEOUT');
      expect(state.isRetryable, isTrue);
    });

    test('isRetryable is true for NETWORK_ERROR (AC-T24-4)', () {
      final state = FileDownloadState.failed(errorCode: 'NETWORK_ERROR');
      expect(state.isRetryable, isTrue);
    });

    test('isRetryable is true when errorCode is null (unknown error)', () {
      final state = FileDownloadState.failed();
      expect(state.isRetryable, isTrue);
    });

    test('isRetryable is false when status is not failed', () {
      final state = FileDownloadState.downloaded();
      expect(state.isRetryable, isFalse);
    });

    test('copyWith creates an updated copy', () {
      final original = FileDownloadState.notDownloaded();
      final updated = original.copyWith(
        status: DownloadStatus.downloading,
        progress: 0.5,
      );
      expect(updated.status, DownloadStatus.downloading);
      expect(updated.progress, 0.5);
    });
  });

  // -----------------------------------------------------------------------
  // FileListViewState
  // -----------------------------------------------------------------------

  group('FileListViewState', () {
    test('fileItems filters to file_small + file_large only (AC-T24-1)', () {
      final items = [
        _textItem(hash: 't1'),
        _fileLargeItem(hash: 'f1'),
        _fileSmallItem(hash: 'f2'),
      ];
      final state = FileListViewState(items: items);
      expect(state.fileItems.length, 2);
      expect(
        state.fileItems.map((i) => i.type).toSet(),
        {ClipItemType.fileLarge, ClipItemType.fileSmall},
      );
    });

    test('filteredFileItems returns all files when query is empty', () {
      final items = [
        _fileLargeItem(hash: 'f1', filename: 'alpha.pdf'),
        _fileLargeItem(hash: 'f2', filename: 'beta.zip'),
      ];
      final state = FileListViewState(items: items);
      expect(state.filteredFileItems.length, 2);
    });

    test('filteredFileItems filters by filename query (case-insensitive)', () {
      final items = [
        _fileLargeItem(hash: 'f1', filename: 'Quarterly_Report.pdf'),
        _fileLargeItem(hash: 'f2', filename: 'budget.xlsx'),
      ];
      final state = FileListViewState(items: items, query: 'report');
      expect(state.filteredFileItems.length, 1);
      expect(state.filteredFileItems.first.dedupHash, 'f1');
    });

    test('filteredFileItems filters by sourceDevice', () {
      final items = [
        _fileLargeItem(hash: 'f1', sourceDevice: 'Mac-MBP'),
        _fileLargeItem(hash: 'f2', sourceDevice: 'Win-PC'),
      ];
      final state = FileListViewState(items: items, query: 'mac');
      expect(state.filteredFileItems.length, 1);
      expect(state.filteredFileItems.first.dedupHash, 'f1');
    });

    test('filteredFileItems filters by mime', () {
      final items = [
        _fileLargeItem(hash: 'f1', filename: 'alpha', mime: 'application/pdf'),
        _fileLargeItem(hash: 'f2', filename: 'beta', mime: 'application/zip'),
      ];
      final state = FileListViewState(items: items, query: 'pdf');
      expect(state.filteredFileItems.length, 1);
      expect(state.filteredFileItems.first.dedupHash, 'f1');
    });

    test('filteredFileItems with FileFilterType.document shows document mimes',
        () {
      final items = [
        _fileLargeItem(hash: 'f1', mime: 'application/pdf'),
        _fileLargeItem(hash: 'f2', mime: 'application/zip'),
        _fileLargeItem(hash: 'f3', mime: 'image/png'),
        _fileLargeItem(hash: 'f4', mime: 'application/msword'),
      ];
      final state = FileListViewState(
        items: items,
        filter: FileFilterType.document,
      );
      expect(state.filteredFileItems.length, 2);
      expect(
        state.filteredFileItems.map((i) => i.dedupHash).toSet(),
        {'f1', 'f4'},
      );
    });

    test('filteredFileItems with FileFilterType.image shows image mimes', () {
      final items = [
        _fileLargeItem(hash: 'f1', mime: 'application/pdf'),
        _fileLargeItem(hash: 'f2', mime: 'image/png'),
        _fileLargeItem(hash: 'f3', mime: 'image/jpeg'),
      ];
      final state = FileListViewState(
        items: items,
        filter: FileFilterType.image,
      );
      expect(state.filteredFileItems.length, 2);
    });

    test('filteredFileItems with FileFilterType.archive shows archive mimes',
        () {
      final items = [
        _fileLargeItem(hash: 'f1', mime: 'application/pdf'),
        _fileLargeItem(hash: 'f2', mime: 'application/zip'),
        _fileLargeItem(hash: 'f3', mime: 'application/x-rar-compressed'),
      ];
      final state = FileListViewState(
        items: items,
        filter: FileFilterType.archive,
      );
      expect(state.filteredFileItems.length, 2);
    });

    test('pinnedFileItems separates pinned from recent', () {
      final items = [
        _fileLargeItem(hash: 'f1', pinned: true, serverTs: 1000),
        _fileLargeItem(hash: 'f2', pinned: false, serverTs: 2000),
        _fileLargeItem(hash: 'f3', pinned: true, serverTs: 3000),
      ];
      final state = FileListViewState(items: items);
      expect(state.pinnedFileItems.map((i) => i.dedupHash), ['f3', 'f1']);
      expect(state.recentFileItems.map((i) => i.dedupHash), ['f2']);
    });

    test('a text clip is lowercased once, however often the views are read',
        () {
      // 2026-12-20: visibleItems and every sidebar countFor(category) re-run
      // the match on each read, and the match lowercased the clip's WHOLE
      // payload — with 400k-char text clips in the "all" category every
      // rebuild of the window paid for them again (the file window's twin of
      // the phone's keyboard stall).
      debugSearchHaystackBuilds = 0;
      final items = [
        _textItem(hash: 't1', text: 'FN config'),
        _textItem(hash: 't2', text: 'plain'),
        _fileLargeItem(hash: 'f1', filename: 'fn-notes.pdf'),
      ];
      final state = FileListViewState(items: items, query: 'fn');

      for (var round = 0; round < 3; round++) {
        state.visibleItems;
        for (final category in FileCategoryNav.values) {
          state.countFor(category);
        }
        state.hasNoVisibleItems;
        state.filteredFileItems;
      }

      expect(debugSearchHaystackBuilds, 2, reason: 'once per TEXT clip');
      expect(
        state.visibleItems.map((i) => i.dedupHash),
        containsAll(['t1', 'f1']),
      );
    });

    test('isEmpty is true when no file items', () {
      final state = FileListViewState(items: [_textItem(hash: 't1')]);
      expect(state.isEmpty, isTrue);
    });

    test('isEmpty is false when file items exist', () {
      final state = FileListViewState(items: [_fileLargeItem(hash: 'f1')]);
      expect(state.isEmpty, isFalse);
    });

    test('hasNoResults is true when files exist but filter matches none', () {
      final items = [_fileLargeItem(hash: 'f1', filename: 'alpha.pdf')];
      final state = FileListViewState(items: items, query: 'xyz');
      expect(state.hasNoResults, isTrue);
      expect(state.isEmpty, isFalse);
    });

    test('downloadStateFor returns notDownloaded when no entry exists', () {
      final state = FileListViewState(items: [_fileLargeItem(hash: 'f1')]);
      final dl = state.downloadStateFor('f1');
      expect(dl.status, DownloadStatus.notDownloaded);
    });

    test('downloadStateFor returns the stored state', () {
      final state = FileListViewState(
        items: [_fileLargeItem(hash: 'f1')],
        downloadStates: {
          'f1': FileDownloadState.downloading(0.5),
        },
      );
      final dl = state.downloadStateFor('f1');
      expect(dl.status, DownloadStatus.downloading);
      expect(dl.progress, 0.5);
    });

    test('downloadCount counts active downloads', () {
      final state = FileListViewState(
        items: [
          _fileLargeItem(hash: 'f1'),
          _fileLargeItem(hash: 'f2'),
          _fileLargeItem(hash: 'f3'),
        ],
        downloadStates: {
          'f1': FileDownloadState.downloading(0.5),
          'f2': FileDownloadState.downloading(0.3),
          'f3': FileDownloadState.downloaded(),
        },
      );
      expect(state.activeDownloadCount, 2);
    });

    test('queuedCount counts queued items', () {
      final state = FileListViewState(
        items: [
          _fileLargeItem(hash: 'f1'),
          _fileLargeItem(hash: 'f2'),
        ],
        downloadStates: {
          'f1': FileDownloadState.queued(),
        },
      );
      expect(state.queuedCount, 1);
    });

    test('focusKey is preserved for notification jump (AC-T24-5)', () {
      final state = FileListViewState(
        items: const [],
        focusKey: 'target_hash',
      );
      expect(state.focusKey, 'target_hash');
    });

    test('copyWith updates only specified fields', () {
      final original = FileListViewState(items: const []);
      final updated = original.copyWith(
        query: 'test',
        isOffline: true,
      );
      expect(updated.query, 'test');
      expect(updated.isOffline, isTrue);
      expect(updated.items, isEmpty);
    });

    test('copyWith clearError resets error to null', () {
      final original = FileListViewState(
          items: const [], error: 'boom');
      final updated = original.copyWith(clearError: true);
      expect(updated.error, isNull);
    });
  });

  // Rows written before the metadata codec carried a bare filename in
  // `payload`. They must still name themselves and answer to the type
  // filters — this is what made every row read "file" with a grey icon.
  group('legacy bare-filename payloads', () {
    RecentItem legacy(String name, String hash) => RecentItem(
          dedupHash: hash,
          type: ClipItemType.fileLarge,
          payload: name,
          serverTs: 5000,
          clientTs: 5000,
        );

    final state = FileListViewState(items: [
      legacy('notes.txt', 'a'),
      legacy('holiday.jpg', 'b'),
      legacy('backup.tar.gz', 'c'),
    ]);

    test('the extension decides the category when no mime arrived', () {
      expect(
        state
            .copyWith(filter: FileFilterType.document)
            .filteredFileItems
            .map((i) => i.dedupHash),
        ['a'],
      );
      expect(
        state
            .copyWith(filter: FileFilterType.image)
            .filteredFileItems
            .map((i) => i.dedupHash),
        ['b'],
      );
      expect(
        state
            .copyWith(filter: FileFilterType.archive)
            .filteredFileItems
            .map((i) => i.dedupHash),
        ['c'],
      );
    });

    test('search matches the legacy filename', () {
      expect(
        state.copyWith(query: 'holiday').filteredFileItems.single.dedupHash,
        'b',
      );
    });
  });
}
