// T-35-shared: binding of the desktop `/files` download seam
// (`fileDownloadServiceProvider`) to the SHARED REST download engine.
//
// Seam under test: RestEngineFileDownloadService as wired by the provider —
//   * progress fractions are REAL (received / total, 0.0–1.0, ending at 1.0);
//   * offline (pre-pairing deps) settles as a RETRYABLE failure through the
//     FileListNotifier mapping — never a crash;
//   * AC-T35-1 lazy rule: list load triggers nothing; the seam even
//     constructs fault-isolated while unpaired.
//
// All transfer goes through fakes (task rule) — the same doubles the T-35
// kernel download tests use.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show mobileDownloadCacheBaseDirProvider, mobileDownloadDepsProvider;
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/platform/mobile/kernel_mobile_download_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

import '../../platform/download_service_test_utils.dart';

void main() {
  group('fileDownloadServiceProvider → shared REST engine (binding)', () {
    test('delivers real progress fractions (received/total) and ends at 1.0',
        () async {
      // 102400 bytes over 48 KiB pages → 49152 / 98304 / 102400 received.
      final content = List<int>.generate(102400, (i) => i % 251);
      final key = await keyOf(content);
      final baseDir =
          await Directory.systemTemp.createTemp('qcopy_files_binding');
      addTearDown(() async {
        if (await baseDir.exists()) await baseDir.delete(recursive: true);
      });

      final http = FakeDownloadHttp(content: content);
      final container = ProviderContainer(overrides: [
        mobileDownloadDepsProvider.overrideWithValue(MobileDownloadDeps(
          transport: FakeDownloadTransport(status: TransportStatus.closed),
          http: http,
          signer: RestSigner(deviceId: 'device-1'),
          keystore: FakeSignKeyStore(),
          baseRestUri: Uri.parse('https://hub.test:8443'),
        )),
        mobileDownloadCacheBaseDirProvider
            .overrideWithValue(() async => baseDir),
      ]);
      addTearDown(container.dispose);

      final service = container.read(fileDownloadServiceProvider);
      final fractions = <double>[];
      await service.download(storageKey: key, onProgress: fractions.add);

      // Exactly the real page boundaries — no synthetic ticks, strictly
      // increasing, terminal 1.0.
      expect(fractions, hasLength(3));
      expect(fractions[0], closeTo(49152 / 102400, 1e-9)); // 0.48
      expect(fractions[1], closeTo(98304 / 102400, 1e-9)); // 0.96
      expect(fractions.last, 1.0);
      expect(
        fractions,
        containsAllInOrder([closeTo(0.48, 1e-9), closeTo(0.96, 1e-9)]),
      );

      // The engine recorded the verified blob in the shared sandbox cache.
      final cache = DownloadCacheStore(resolveBaseDir: () async => baseDir);
      expect(await cache.has(key), isTrue);
      // Three signed Range pages hit the REST seam (48 KiB + 48 KiB + 4 KiB).
      expect(http.callsFor(key), hasLength(3));
    });

    test(
        'offline (unpaired deps): a download attempt settles as a RETRYABLE '
        'NETWORK_ERROR failure, never a crash', () async {
      final key = await keyOf(List<int>.generate(64, (i) => i));
      final store = _FakeLocalStore([fileItem(key)]);
      // NO overrides of the session deps — the container is pre-pairing.
      final container = ProviderContainer(overrides: [
        fileListLocalStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(container.dispose);

      await container.read(fileListNotifierProvider.future);
      container.read(fileListNotifierProvider.notifier).startDownload(key);
      // Let the async failure path settle.
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      final state = container.read(fileListNotifierProvider).requireValue;
      final dl = state.downloadStateFor(key);
      expect(dl.status, DownloadStatus.failed);
      expect(dl.errorCode, 'NETWORK_ERROR');
      expect(dl.isRetryable, isTrue);
    });

    test(
        'AC-T35-1 lazy rule: list load triggers NO download, and the seam '
        'constructs fault-isolated while unpaired', () async {
      final store = _FakeLocalStore([
        fileItem(await keyOf(List<int>.generate(32, (i) => i))),
        fileItem(await keyOf(List<int>.generate(33, (i) => i))),
      ]);
      final container = ProviderContainer(overrides: [
        fileListLocalStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(container.dispose);

      final state = await container.read(fileListNotifierProvider.future);

      expect(state.fileItems, hasLength(2));
      expect(state.error, isNull);
      // Nothing entered the download lifecycle on load.
      expect(state.downloadStates, isEmpty);

      // Fault-isolated construction: resolving the seam pre-pairing succeeds
      // (deps resolve lazily per attempt, never at provider build).
      expect(
        container.read(fileDownloadServiceProvider),
        isA<FileDownloadService>(),
      );
    });
  });
}

/// In-memory [LocalStore] double (same shape as the notifier tests use).
class _FakeLocalStore implements LocalStore {
  _FakeLocalStore(List<RecentItem> initial) : _items = [...initial];

  final List<RecentItem> _items;

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [..._items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> upsert(RecentItem record) async {
    final idx = _items.indexWhere((i) => i.dedupHash == record.dedupHash);
    if (idx >= 0) {
      _items[idx] = record;
    } else {
      _items.add(record);
    }
  }

  @override
  Future<void> delete(String dedupHash) async {
    _items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}
