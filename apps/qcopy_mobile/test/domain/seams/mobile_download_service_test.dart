// T-31: MobileDownloadService — the abstract download seam the assistant
// page consumes (task contract: download/cancel/states). The fake shipped
// here is the T-31 stand-in; T-35 swaps in the real kernel-backed
// implementation with zero page changes (OCP).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/domain/seams/mobile_download_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _fileItem = RecentItem(
  dedupHash: 'hash-file',
  type: ClipItemType.fileLarge,
  payload: 'report.zip',
  serverTs: 100,
  clientTs: 90,
);

void main() {
  group('AC-T31 download seam (MobileDownloadService)', () {
    test('download emits queued then running ticks on the states stream',
        () async {
      final service = FakeMobileDownloadService();
      final states = <DownloadState>[];
      final sub = service.states.listen(states.add);

      await service.download(_fileItem);
      await Future<void>.delayed(Duration.zero);
      service.emitProgress('hash-file', 0.5);

      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(service.downloadedHashes, ['hash-file']);
      expect(states.map((s) => s.status), contains(DownloadStatus.queued));
      expect(
        states.where((s) => s.status == DownloadStatus.running)
            .map((s) => s.fraction),
        containsAll([null, 0.5]),
      );
    });

    test('cancel records the item and resets its state', () async {
      final service = FakeMobileDownloadService();
      final states = <DownloadState>[];
      final sub = service.states.listen(states.add);

      await service.download(_fileItem);
      await service.cancel(_fileItem);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(service.cancelledHashes, ['hash-file']);
      expect(
        states.last,
        const DownloadState(key: 'hash-file', status: DownloadStatus.idle),
      );
    });

    test('complete and fail drive the terminal badge states', () async {
      final service = FakeMobileDownloadService();
      final states = <DownloadState>[];
      final sub = service.states.listen(states.add);

      await service.download(_fileItem);
      service.emitProgress('hash-file', 0.9);
      service.emitDone('hash-file');
      await service.download(_fileItem);
      service.emitFailed('hash-file');
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(
        states.where((s) => s.status == DownloadStatus.done)
            .map((s) => s.key),
        contains('hash-file'),
      );
      expect(
        states.where((s) => s.status == DownloadStatus.failed)
            .map((s) => s.key),
        contains('hash-file'),
      );
    });
  });
}
