// Received image previews (2026-10): the chat bubble has to show the picture,
// not a file row. The bytes of a received image never ride the broadcast, so
// the preview store starts empty — and before this, even a COMPLETED download
// left the bubble on the file card because nothing fed the store.
//
// AC-T35-1 (trigger-only downloads) is the constraint these tests guard: the
// preview path may read what is already local, it may never start a transfer.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// A real (tiny) PNG — the bubble decodes what it is handed.
final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

RecentItem _imageFileItem({String storageKey = 'k1'}) => RecentItem(
      dedupHash: 'i1',
      type: ClipItemType.fileLarge,
      payload: FileMetadata(
        filename: 'screenshot.png',
        mime: 'image/png',
        size: _pngBytes.length,
        storageKey: storageKey,
      ).encodePayload(),
      serverTs: 100,
      clientTs: 100,
      sourceDevice: 'win-pc',
    );

final RecentItem _textItem = RecentItem(
  dedupHash: 't1',
  type: ClipItemType.text,
  payload: 'hello',
  serverTs: 90,
  clientTs: 90,
);

void main() {
  late Directory dir;
  late DownloadCacheStore cache;
  late ImagePreviewStore previews;
  late FakeMobileDownloadService downloads;
  late ProviderContainer container;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qcopy_bubble_preview');
    cache = DownloadCacheStore(resolveBaseDir: () async => dir);
    previews = ImagePreviewStore(resolveBaseDir: () async => dir);
    downloads = FakeMobileDownloadService();
    container = ProviderContainer(overrides: [
      downloadCacheStoreProvider.overrideWithValue(cache),
      imagePreviewStoreProvider.overrideWithValue(previews),
      mobileDownloadServiceProvider.overrideWithValue(downloads),
    ]);
    addTearDown(container.dispose);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> writeCache(String key, List<int> bytes) async {
    await File(await cache.pathFor(key)).writeAsBytes(bytes);
  }

  test('a stored preview is read straight through, no transfer', () async {
    await previews.write('i1', _pngBytes);

    final bytes = await container.read(bubblePreviewProvider(_imageFileItem()).future);

    expect(bytes, _pngBytes);
    expect(downloads.downloadedHashes, isEmpty);
  });

  test('an image already in the download cache becomes a preview', () async {
    // The content is local (a completed download), the store is empty.
    await writeCache('k1', _pngBytes);

    final bytes = await container.read(bubblePreviewProvider(_imageFileItem()).future);

    expect(bytes, _pngBytes);
    expect(downloads.downloadedHashes, isEmpty,
        reason: 'AC-T35-1: reading what is local starts no transfer');
    expect(await previews.read('i1'), _pngBytes,
        reason: 'the hit is persisted, so a restart does not re-read the blob');
  });

  test('a non-image file never reaches the cache', () async {
    await writeCache('k1', _pngBytes);

    final bytes = await container.read(bubblePreviewProvider(_textItem).future);

    expect(bytes, isNull);
    expect(downloads.downloadedHashes, isEmpty);
  });

  test('the preview lands when a user-triggered download completes',
      () async {
    final item = _imageFileItem();
    final pending = container.read(bubblePreviewProvider(item).future);
    // Let the provider attach its states listener before the transfer ends.
    await Future<void>.delayed(const Duration(milliseconds: 10));

    await writeCache('k1', _pngBytes);
    downloads.localPaths['i1'] = await cache.pathFor('k1');
    downloads.emitDone('i1');

    expect(await pending, _pngBytes);
    expect(downloads.downloadedHashes, isEmpty);
  });

  test('a failed download degrades to no preview', () async {
    final item = _imageFileItem();
    final pending = container.read(bubblePreviewProvider(item).future);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    downloads.emitFailed('i1');

    expect(await pending, isNull);
  });
}
