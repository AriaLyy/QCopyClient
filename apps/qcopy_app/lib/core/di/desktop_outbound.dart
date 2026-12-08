/// Desktop outbound pipeline (T-107): clipboard watcher → dedup →
/// FileRouter → session push, sharing the session's offline queue and dedup
/// guard so out-of-band sends drain on the same reconnect loop (BR-T02).
///
/// Resolution order: providers here are first read from the startup applier
/// AFTER bootstrap has loaded the session config (pairing coordinates), so
/// the non-null assertion on the config reflects the guaranteed sequence.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/di/desktop_providers.dart' as desktop_di;
import 'package:qcopy_app/core/di/platform_providers.dart' as host_di;
import 'package:qcopy_app/core/di/share_providers.dart' show shareFileHttpProvider;
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart' as queue_di;
import 'package:qcopy_app/services/clipboard_watcher.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// REST uploader bound to the loaded session coordinates. Reads the config
/// lazily — providers here are first read from the startup applier AFTER
/// bootstrap has loaded the config (pairing coordinates) — EXCEPT while
/// unpaired (桌面端允许未配对), where the stub keeps the watcher
/// constructible: inline content still captures and parks; >512 KB content
/// has no hub to upload to and is dropped until pairing (contract §2.4
/// shunt needs REST).
final desktopFileUploaderProvider = Provider<FileUploader>((ref) {
  final coords = ref.watch(loadedSessionConfigProvider);
  if (coords == null) {
    return UnpairedUploader();
  }
  // REST lives on the endpoint pairing recorded — the gateway port the
  // session dials is a raw-TCP channel that can never answer HTTP.
  final rest = coords.restEndpoint;
  final base = Uri(scheme: rest.scheme, host: rest.host, port: rest.port);
  return FileUploader(
    baseRestUri: base,
    signer: RestSigner(deviceId: coords.deviceId),
    keystore: ref.watch(desktop_di.desktopKeystoreProvider),
    http: ref.watch(shareFileHttpProvider),
    onLog: (message) => logPipeline('desktop.upload', message),
  );
});

/// FileRouter inline-vs-upload routing (contract §2.4 threshold).
final desktopFileRouterProvider = Provider<FileRouter>((ref) {
  return FileRouter(uploader: ref.watch(desktopFileUploaderProvider));
});

/// The desktop clipboard watcher: poll → dedup → route → push, sharing the
/// app-wide dedup guard and offline queue instances.
///
/// Constructible BEFORE pairing (桌面端允许未配对): the config is read
/// tolerantly (null = unpaired → placeholder source device; the hub stamps
/// the authenticated device id on every record it persists), the push
/// closure parks unpaired captures into the shared queue, and the >512 KB
/// upload shunt degrades to the unpaired stub.
final desktopClipboardWatcherProvider = Provider<ClipboardWatcher>((ref) {
  final coords = ref.watch(loadedSessionConfigProvider);
  // Watching the queue controller (a stable non-autodispose provider) gives
  // the watcher its capture sink AND kicks the queue's startup restore — the
  // watcher provider itself is resolved eagerly at startup.
  final queue = ref.watch(queue_di.transferQueueControllerProvider);
  final watcher = ClipboardWatcher(
    clipboard: ref.watch(host_di.clipboardProvider),
    hasher: const Sha256Hasher(),
    dedupGuard: ref.watch(dedupGuardProvider),
    fileRouter: ref.watch(desktopFileRouterProvider),
    push: ref.watch(sessionPushProvider),
    offlineQueue: ref.watch(offlineQueueProvider),
    sourceDevice: coords?.deviceId ?? kLocalUnpairedDeviceId,
    sourceApp: 'qcopy_app',
    // 2026-12 size-limit iteration (T-3 wiring): the soft limit is read LIVE
    // from the in-memory mirror on every file capture — a limit change must
    // never rebuild the watcher (arch §3.2). The value is in MB here and in
    // BYTES at the watcher seam, hence the conversion. The capture closure
    // publishes into the queue controller, which implements the sink
    // isolation itself (never throws into the capture loop, arch §3.7).
    softLimitBytesOf: () =>
        ref.read(queue_di.syncSizeLimitMbProvider) * 1024 * 1024,
    onNeedsConfirmation: queue.capture,
    // Accepted AND parked copies land in the local cache + live feed so the
    // chat shows what this device copied without a resync (BR-M04; offline
    // records converge via the hash-keyed upsert after replay).
    ledger: ref.watch(clipLedgerProvider),
    // Copied images are cached locally BEFORE the push.
    contentCache: ref.watch(imagePreviewStoreProvider),
  );
  // The config slot filling (unpaired → paired) re-evaluates this provider:
  // the OLD watcher must stop listening, or both instances capture every
  // change and the transcript doubles.
  ref.onDispose(watcher.stop);
  // 2026-12 用户报告「无法监听剪切板」: 本 provider watch 配置槽 ——
  // apply 的 REST 自愈热替换、rearm 重配都会重建这里,而 .start() 只在
  // 启动时调过一次,重建出的新实例没人 start,剪贴板监听静默死亡(rearm
  // 的第 5 步只重启托盘和广播处理器)。构造即自复跳(start 幂等),启动
  // 路径的显式 start 成为无害的二次确认。
  watcher.start();
  return watcher;
});
