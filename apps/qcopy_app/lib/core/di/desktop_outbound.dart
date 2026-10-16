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
import 'package:qcopy_app/services/clipboard_watcher.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// REST uploader bound to the loaded session coordinates. Reads the config
/// lazily — providers here are first read from the startup applier AFTER
/// bootstrap has loaded the config (pairing coordinates), so the non-null
/// assertion reflects the guaranteed sequence.
final desktopFileUploaderProvider = Provider<FileUploader>((ref) {
  final coords = ref.watch(loadedSessionConfigProvider);
  if (coords == null) {
    throw StateError('desktop outbound read the config before bootstrap');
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

/// The desktop clipboard watcher: poll → dedup → route → session push,
/// sharing the session's offline queue and dedup guard instances.
final desktopClipboardWatcherProvider = Provider<ClipboardWatcher>((ref) {
  final session = ref.watch(syncSessionProvider);
  final coords = ref.watch(loadedSessionConfigProvider);
  if (coords == null) {
    throw StateError('desktop outbound read the config before bootstrap');
  }
  return ClipboardWatcher(
    clipboard: ref.watch(host_di.clipboardProvider),
    hasher: const Sha256Hasher(),
    dedupGuard: session.dedupGuard,
    fileRouter: ref.watch(desktopFileRouterProvider),
    push: session.push,
    offlineQueue: session.offlineQueue,
    sourceDevice: coords.deviceId,
    sourceApp: 'qcopy_app',
    // Accepted copies land in the local cache + live feed so the assistant
    // chat shows what this device copied without a resync (BR-M04).
    ledger: ref.watch(clipLedgerProvider),
    // Copied images are cached locally BEFORE the push.
    contentCache: ref.watch(imagePreviewStoreProvider),
  );
});
