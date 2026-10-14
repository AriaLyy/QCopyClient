// Regression for the desktop "本地数据读取失败" report: the production
// local-store opener passed sqflite's plugin factory unconditionally, but
// sqflite has no Windows/Linux implementation, so opening threw, the startup
// coordinator degraded to unpaired, and every store-backed page rendered the
// load-error state. Desktop must use the kernel's FFI factory.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// Points path_provider at [dir] for the duration of the test.
Directory _useDocumentsDir() {
  final dir = Directory.systemTemp.createTempSync('qcopy_store_opener');
  addTearDown(() => dir.deleteSync(recursive: true));
  final previous = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _FakePathProvider(dir.path);
  addTearDown(() => PathProviderPlatform.instance = previous);
  return dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('opener returns a usable store on the host platform', () async {
    final dir = _useDocumentsDir();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final store = await container.read(localStoreOpenerProvider)();
    addTearDown(store.close);

    await store.setCursor(1722672000000);
    expect(await store.getCursor(), 1722672000000);
    expect(
      File('${dir.path}${Platform.pathSeparator}qcopy_sync.db').existsSync(),
      isTrue,
    );
  });

  test('localStoreProvider resolves the bootstrap store, not a throw',
      () async {
    _useDocumentsDir();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Nothing loaded yet → the T-37 cause surfaces, not the old "must be
    // overridden" wiring gap.
    expect(() => container.read(localStoreProvider), throwsStateError);

    container.read(loadedLocalStoreProvider.notifier).state =
        await container.read(localStoreOpenerProvider)();
    addTearDown(container.read(localStoreProvider).close);

    expect(container.read(localStoreProvider), isNotNull);
    expect(container.read(fileListLocalStoreProvider),
        same(container.read(localStoreProvider)));
  });
}
