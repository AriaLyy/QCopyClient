// Desktop outbound pipeline lifecycle (2026-12 用户报告「无法监听剪切板」).
//
// `desktopClipboardWatcherProvider` watches the session-config slot, so EVERY
// config write (apply 的 REST 自愈热替换 / rearm 重配) rebuilds the provider:
// the old watcher is disposed (stopped) and a NEW instance is constructed —
// and the startup applier's `.start()` ran exactly ONCE, long ago. Nobody
// starts the replacement, so the clipboard watch dies silently until the
// process restarts (rearm restarts the tray and the broadcast handler but
// NOT the watcher — app_startup.dart step 5).
//
// Gated contract: a rebuilt watcher MUST be live (auto-armed on construction;
// start() is idempotent, so the startup .start() calls stay harmless).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/desktop_outbound.dart';
import 'package:qcopy_app/core/di/platform_providers.dart' as host_di;
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _FakeClipboard implements ClipboardInterface {
  final StreamController<int> _controller = StreamController<int>.broadcast();
  ClipboardSnapshot _snapshot = const ClipboardSnapshot();
  int _count = 0;

  void emitChange(ClipboardSnapshot snapshot) {
    _snapshot = snapshot;
    _controller.add(++_count);
  }

  @override
  ClipboardSnapshot read() => _snapshot;

  @override
  void writeText(String text) {}

  @override
  Stream<int> get changeCount => _controller.stream;
}

class _RecordingPush {
  final calls = <PushClipPayload>[];

  Future<PushClipResult> call(PushClipPayload payload) async {
    calls.add(payload);
    return PushClipResult(accepted: true, duplicate: false, serverTs: 1);
  }
}

/// Store fake that satisfies the watcher chain's read seams.
class _FakeStore implements LocalStore, RecentLookupStore {
  final landed = <String>{};

  @override
  Future<void> close() async {}

  @override
  Future<void> delete(String dedupHash) async => landed.remove(dedupHash);

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<List<RecentItem>> getRecent(int limit) async => const [];

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<void> upsert(RecentItem record) async => landed.add(record.dedupHash);

  @override
  Future<bool> hasRecent(String dedupHash) async => landed.contains(dedupHash);

  @override
  Future<int?> recentClientTs(String dedupHash) async => null;
}

void main() {
  testWidgets('a config-slot rebuild leaves a LIVE watcher (auto-armed)',
      (tester) async {
    final clipboard = _FakeClipboard();
    final push = _RecordingPush();
    final store = _FakeStore();

    final container = ProviderContainer(overrides: [
      host_di.clipboardProvider.overrideWithValue(clipboard),
      sessionPushProvider.overrideWithValue(push.call),
      offlineQueueProvider.overrideWithValue(OfflineQueue()),
      clipLedgerProvider.overrideWithValue(ClipLedger(store: store)),
      imagePreviewStoreProvider.overrideWithValue(
        ImagePreviewStore(resolveBaseDir: () async => Directory.systemTemp),
      ),
      loadedSessionConfigProvider.overrideWith((ref) => null),
    ]);
    addTearDown(container.dispose);

    // The startup applier's one-shot start (what apply() does).
    container.read(desktopClipboardWatcherProvider).start();

    clipboard.emitChange(ClipboardSnapshot(text: 'before rebuild'));
    await tester.pumpAndSettle();
    expect(push.calls, hasLength(1));

    // A config write (REST self-heal / rearm) marks the provider dirty; the
    // next read rebuilds it (Riverpod rebuilds lazily — exactly what rearm's
    // explicit re-read does). The replacement watcher must come up listening
    // with NO second .start() call.
    container.read(loadedSessionConfigProvider.notifier).state =
        const SyncSessionConfig(deviceId: 'd', host: 'h', port: 1);
    container.read(desktopClipboardWatcherProvider);

    clipboard.emitChange(ClipboardSnapshot(text: 'after rebuild'));
    await tester.pumpAndSettle();

    expect(push.calls, hasLength(2),
        reason: '重建出的 watcher 必须构造即监听 —— 否则剪贴板监听在配置'
            '重建后静默死亡(rearm 只重启托盘和广播处理器,漏了这里)');
  });
}
