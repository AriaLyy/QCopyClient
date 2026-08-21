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
// Localization: labels default to zh (AppLocalizationsZh) — the app is
// zh-first and locale-aware startup wiring is a later integration task; the
// provider is the single override point when it lands.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/data/platform/notification_share_feedback.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/di/sync_providers.dart';
import 'package:qcopy_mobile/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_mobile/domain/usecases/send_clip.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations_zh.dart';
import 'package:qcopy_mobile/presentation/shared/share_snackbar_feedback.dart';
import 'package:qcopy_mobile/services/share_entry_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Localized label set driving the share feedback surfaces (zh default).
final shareFeedbackLabelsProvider = Provider<ShareFeedbackLabels>((ref) {
  final l10n = AppLocalizationsZh();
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

/// One dedup guard shared by every send (one window across the app).
final shareDedupGuardProvider = Provider<DedupGuard>((ref) => DedupGuard());

/// REST file transport for uploads above the inline shunt threshold.
///
/// Placeholder: needs the hub host:port (T-32/T-36) and the dio client lands
/// with the app-startup wiring; tests override with a fake.
final shareFileHttpProvider = Provider<FileHttpTransfer>((ref) {
  throw UnimplementedError(
    'Android: REST file transport lands with the app-startup wiring '
    '(T-32/T-36)',
  );
});

/// The share send pipeline (sha256 → dedup → 512KB shunt → PUSH_CLIP).
final clipSendServiceProvider = Provider<ClipSendService>((ref) {
  final config = ref.watch(syncSessionConfigProvider);
  return ClipSendService(
    push: ref.watch(syncSessionProvider).push,
    fileRouter: FileRouter(
      uploader: FileUploader(
        baseRestUri: Uri(
          scheme: 'https',
          host: config.host,
          port: config.port,
        ),
        signer: RestSigner(deviceId: config.deviceId),
        keystore: ref.watch(keystoreProvider),
        http: ref.watch(shareFileHttpProvider),
      ),
    ),
    sourceDevice: config.deviceId,
    dedupGuard: ref.watch(shareDedupGuardProvider),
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
