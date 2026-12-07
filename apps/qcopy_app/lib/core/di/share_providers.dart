// T-29 / M4: DI seams for the share-entry pipeline (US-T03).
//
// Composes the T-29 graph on top of the existing seams:
//   shareReceiverProvider (platform) ─┐
//   syncSessionProvider (T-28) ───────┼─→ ClipSendService → ShareEntryService
//   feedback presentations ───────────┘
//
// PM decision ① split: foreground shares surface in a SnackBar
// ([SnackBarShareFeedback]), cold-start shares surface as progress
// notifications ([NotificationShareFeedback] over the T-27 adapter).
//
// Placeholder pattern (mirroring sync_providers.dart): the REST file
// transport needs the hub host:port from pairing/settings, so
// [shareFileHttpProvider] throws an explicit UnimplementedError until the
// app-startup wiring (T-32/T-36); tests override it. Everything else resolves
// for real.
//
// Localization (PRD §5 国际化 / AC-T25-4): the label set follows the app
// locale — the same [settingsLocaleProvider] the MaterialApp consumes
// (null = system locale, resolved through the platform dispatcher). With no
// BuildContext here, the concrete generated classes (AppLocalizationsZh /
// AppLocalizationsEn) are constructed directly; watching the provider makes
// the labels rebuild when the user switches language. Only zh/en are
// supported, so the language-code switch mirrors the generated lookup.
library;

import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/notification_share_feedback.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart'
    show settingsLocaleProvider;
import 'package:qcopy_app/l10n/generated/app_localizations_en.dart';
import 'package:qcopy_app/l10n/generated/app_localizations_zh.dart';
import 'package:qcopy_app/presentation/shared/share_snackbar_feedback.dart';
import 'package:qcopy_app/services/share_entry_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_sync/data/filetransfer/dio_file_http_transfer.dart';

/// Localized label set driving the share feedback surfaces (locale-aware).
final shareFeedbackLabelsProvider = Provider<ShareFeedbackLabels>((ref) {
  final override = ref.watch(settingsLocaleProvider);
  final locale = override ?? PlatformDispatcher.instance.locale;
  final l10n = locale.languageCode == 'zh'
      ? AppLocalizationsZh()
      : AppLocalizationsEn();
  return ShareFeedbackLabels(
    sending: l10n.shareSending,
    sent: l10n.shareSent,
    duplicate: l10n.shareDuplicate,
    queued: l10n.shareQueued,
    deduped: l10n.shareDeduped,
    failed: l10n.shareFailed,
    syncedItems: l10n.shareSyncedItems,
    retryLabel: l10n.shareRetryAction,
  );
});

/// REST file transport for uploads above the inline shunt threshold.
///
/// T-37 wiring: the kernel's dio-backed [DioFileHttpTransfer] (contract
/// §4.3.1 upload) over the shared [fileHttpDioProvider] client; tests
/// override with a fake. T-37 W7: the dio client pins the paired hub
/// certificate (see [fileHttpDioProvider]).
final shareFileHttpProvider = Provider<FileHttpTransfer>((ref) {
  return DioFileHttpTransfer(ref.watch(fileHttpDioProvider));
});

/// The shared dio client for REST byte transfers.
///
/// One client per container so connection pooling survives across uploads;
/// no base URL — the uploader builds absolute endpoint URIs from the live
/// session config.
///
/// T-37 W7: when the startup bootstrap loaded TLS pinning
/// ([loadedTlsPinningProvider]) the underlying HttpClient is created with
/// the pinned SecurityContext (the paired hub certificate is the ONLY
/// trusted anchor — Android's default chain would reject the self-signed
/// hub). Without pinning the adapter's default client applies.
final fileHttpDioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
    // A large upload streams for a while, but it must not hang forever:
    // without a send budget a stalled body left the send row spinning.
    sendTimeout: const Duration(minutes: 10),
  ));
  final context = ref.watch(loadedTlsPinningProvider)?.securityContext;
  if (context != null) {
    final adapter = dio.httpClientAdapter;
    if (adapter is IOHttpClientAdapter) {
      adapter.createHttpClient = () => HttpClient(context: context);
    }
  }
  return dio;
});

/// The share send pipeline (sha256 → dedup → 512KB shunt → PUSH_CLIP).
///
/// Constructible BEFORE pairing (桌面端允许未配对): the push closure parks
/// unpaired sends into the shared offline queue (sessionPushProvider) and
/// the >512 KB shunt degrades to the upload stub — pairing flips both onto
/// the live endpoints by re-evaluating this provider.
final clipSendServiceProvider = Provider<ClipSendService>((ref) {
  final config = ref.watch(loadedSessionConfigProvider);
  final rest = config?.restEndpoint;
  return ClipSendService(
    push: ref.watch(sessionPushProvider),
    fileRouter: FileRouter(
      uploader: config == null
          ? UnpairedUploader()
          : FileUploader(
              baseRestUri: Uri(
                scheme: rest!.scheme,
                host: rest.host,
                port: rest.port,
              ),
              signer: RestSigner(deviceId: config.deviceId),
              keystore: ref.watch(keystoreProvider),
              http: ref.watch(shareFileHttpProvider),
              onLog: (message) => logPipeline('send.upload', message),
            ),
    ),
    // Placeholder while unpaired — the hub stamps the authenticated device
    // id on every record it persists (gateway bridge.rs:372).
    sourceDevice: config?.deviceId ?? kLocalUnpairedDeviceId,
    dedupGuard: ref.watch(dedupGuardProvider),
    // Own sends land in the ledger (2026-12 分享链路发送记录): the share
    // entry has no mirror of its own and the hub never echoes own pushes
    // back (BR-M04) — without the ledger a shared image never showed in
    // this device's chat/recent list until a manual resync.
    ledger: ref.watch(clipLedgerProvider),
    // Images land in the local content cache BEFORE the hub is contacted.
    contentCache: ref.watch(imagePreviewStoreProvider),
    // Every send boundary (route / cache / upload / push / ACK) on the
    // pipeline log — a send that stalls is now attributable from the console.
    onLog: (message) => logPipeline('send.clip', message),
  );
});

/// ScaffoldMessenger key the foreground feedback shows snackbars through.
///
/// The app shell passes this key to `MaterialApp(scaffoldMessengerKey:)`;
/// keeping it in the DI graph lets the feedback fire from share-intent
/// callbacks where no BuildContext exists.
final scaffoldMessengerKeyProvider =
    Provider<GlobalKey<ScaffoldMessengerState>>((ref) {
  return GlobalKey<ScaffoldMessengerState>();
});

/// Foreground feedback surface (PM decision ①): progress SnackBar → success /
/// fail with a retry action.
final foregroundShareFeedbackProvider = Provider<ShareProgressFeedback>((ref) {
  return SnackBarShareFeedback(
    messengerKey: ref.watch(scaffoldMessengerKeyProvider),
    retryLabel: ref.watch(shareFeedbackLabelsProvider).retryLabel,
  );
});

/// Cold-start feedback surface (PM decision ①): progress notifications over
/// the T-27 adapter (channel `share_progress`, retry action button).
final coldStartShareFeedbackProvider = Provider<ShareProgressFeedback>((ref) {
  return NotificationShareFeedback(
    notifications: ref.watch(mobileNotificationsProvider),
  );
});

/// The share entry orchestrator: receiver stream + cold-start drain → send
/// pipeline → the two feedback surfaces.
final shareEntryServiceProvider = Provider<ShareEntryService>((ref) {
  return ShareEntryService(
    receiver: ref.watch(shareReceiverProvider),
    sender: ref.watch(clipSendServiceProvider),
    labels: ref.watch(shareFeedbackLabelsProvider),
    foregroundFeedback: ref.watch(foregroundShareFeedbackProvider),
    coldStartFeedback: ref.watch(coldStartShareFeedbackProvider),
  );
});
