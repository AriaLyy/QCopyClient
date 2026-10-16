// ImagePreviewStore — persistent preview bytes for chat-list image bubbles.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/image_preview_store.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('qcopy_preview_store_test');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  ImagePreviewStore storeOver(Directory dir) =>
      ImagePreviewStore(resolveBaseDir: () async => dir);

  test('write/read round-trips within one instance', () async {
    final store = storeOver(temp);
    await store.write('h1', [1, 2, 3, 4]);

    expect(await store.read('h1'), [1, 2, 3, 4]);
  });

  test('previews persist across store instances (restart-safe)', () async {
    await storeOver(temp).write('h2', [9, 8, 7]);

    expect(await storeOver(temp).read('h2'), [9, 8, 7]);
  });

  test('oversized bytes are refused (previews, not the blob store)',
      () async {
    final store = storeOver(temp);
    await store.write('big', List<int>.filled(
        ImagePreviewStore.kMaxPreviewBytes + 1, 1));

    expect(await store.read('big'), isNull);
  });

  test('an unknown hash reads null; a missing base dir is created lazily',
      () async {
    final store = storeOver(temp);

    expect(await store.read('nope'), isNull);
    // The write created the qcopy_previews directory under the base dir.
    await store.write('later', [1]);
    expect(
      temp
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.endsWith('qcopy_previews')),
      isNotEmpty,
    );
  });
}
