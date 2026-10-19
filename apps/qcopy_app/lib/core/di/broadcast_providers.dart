// T-34 / M5: DI seams for the broadcast receive pipeline (tech spec §4).
//
// Wires MobileBroadcastService from the platform seams (T-26/T-27), the
// session incoming stream (T-28) and the shared dedup guard, and exposes
// the UI-facing derived streams:
//   * missedFilesBannerProvider — the A12 degraded-mode banner state slot
//     (the service feeds it when file receipts degrade)
//   * broadcastToastEventsProvider — foreground clipboard receipts for the
//     light toast (UI §2.4)
//   * notificationTapsProvider — merged notification taps for the assistant
//     deep-link (US-T06 AC2)
//
// Every derived StreamProvider uses an `async*` body so a sync throw from a
// not-yet-landed seam (pre-integration placeholders throw
// UnimplementedError) degrades to an AsyncError state instead of crashing
// the widget tree — same convention as T-28's session seam.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show mobileDownloadServiceProvider;
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The inbound envelope stream the receive pipeline subscribes to.
///
/// Defaults to the live session stream; tests override this seam with a
/// scripted controller instead of driving a whole authenticated transport.
final broadcastIncomingProvider = Provider<Stream<MessageEnvelope>>((ref) {
  return ref.watch(syncSessionProvider).incoming;
});

/// Notification-availability gate for the file-notification path (A12).
///
/// Resolves the T-27 permission surface: granted → notify normally; denied
/// or unknown → the receipts degrade to the in-app banner.
///
/// Desktop hosts are a NO-GATE (`#19`): there is no POST_NOTIFICATIONS
/// runtime prompt, [mobileNotificationsProvider] is iOS-reserved here
/// (reading it throws), and the resident arms are [DesktopNotification] /
/// local_notifier toasts — so the checker answers `true` without ever
/// touching the mobile surface. Android keeps the real permission check.
final broadcastNotificationsEnabledProvider =
    Provider<Future<bool> Function()>((ref) {
  return () async {
    if (Platform.isWindows || Platform.isMacOS) return true;
    final status = await ref.read(mobileNotificationsProvider).permissionStatus();
    return status == NotificationPermissionStatus.granted;
  };
});

/// Re-requests POST_NOTIFICATIONS (A12 banner [去开启] action).
///
/// Best available surface without a system-settings plugin; see T-34 遗留问题
/// for the true "direct to notification settings" deep link.
final requestNotificationsProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    await ref.read(mobileNotificationsProvider).requestPermission();
  };
});

/// The A12 degraded-mode banner state (tech spec §4 StateProvider slot).
///
/// Fed by [mobileBroadcastServiceProvider] when file receipts degrade;
/// rendered by the assistant page the next time the user enters it. The
/// [查看] action acknowledges (clears) it.
final missedFilesBannerProvider =
    StateProvider<MissedFilesBannerState>((ref) => MissedFilesBannerState.empty);

/// Localizable notification copy resolved per flush.
///
/// Defaults to Chinese until the app shell installs ARB-backed labels on
/// its first localized build (see presentation/app.dart).
final broadcastLabelsProvider =
    StateProvider<BroadcastNotificationLabels>((ref) {
  return BroadcastNotificationLabels.defaults();
});

/// The resident receive pipeline (US-T06 + US-T07 AC1).
///
/// Resolving this provider starts the service (the wiring owns the
/// lifecycle); disposing it stops the service. The dedup guard is the SAME
/// instance the session's push path marks seen, so locally-pushed content
/// is suppressed when the hub echoes it back (BR-T02).
final mobileBroadcastServiceProvider = Provider<MobileBroadcastService>((ref) {
  final service = MobileBroadcastService(
    incoming: ref.watch(broadcastIncomingProvider),
    clipboard: ref.watch(clipboardProvider),
    notification: ref.watch(notificationProvider),
    dedupGuard: ref.watch(dedupGuardProvider),
    hasher: const Sha256Hasher(),
    notificationsEnabled: ref.watch(broadcastNotificationsEnabledProvider),
    onFileDegraded: (receipt) {
      ref.read(missedFilesBannerProvider.notifier).update(
            (state) => state.append(MissedFileEntry(
                  filename: receipt.filename,
                  size: receipt.size,
                  storageKey: receipt.storageKey,
                )),
          );
    },
    labels: () => ref.read(broadcastLabelsProvider),
    // Received clips land in the cache + live feed (assistant chat shows
    // them in place, not only after the next resync).
    ledger: ref.watch(clipLedgerProvider),
    // A landed picture is pulled through the shared download engine, so the
    // chat renders the image instead of a file row (the hub's broadcast
    // carries only its storage key). Read lazily: no dependency edge here.
    autoFetchImage: (item) => ref.read(mobileDownloadServiceProvider).download(item),
  );
  unawaited(service.start());
  ref.onDispose(() => unawaited(service.stop()));
  return service;
});

/// Per-clip pipeline results for consumers (assistant list T-33, tests).
final broadcastOutcomesProvider = StreamProvider<BroadcastOutcome>((ref) async* {
  yield* ref.watch(mobileBroadcastServiceProvider).outcomes;
});

/// Foreground clipboard receipts for the light toast (UI §2.4): text/image
/// writes flagged foreground only; background receipts stay silent.
final broadcastToastEventsProvider =
    StreamProvider<BroadcastOutcome>((ref) async* {
  yield* ref.watch(mobileBroadcastServiceProvider).outcomes.where((outcome) {
    return switch (outcome) {
      BroadcastTextWritten(:final foreground) => foreground,
      BroadcastImageReceived(:final foreground) => foreground,
      _ => false,
    };
  });
});

/// Merged notification-tap events (cold-start + foreground) for the
/// assistant deep-link (US-T06 AC2).
final notificationTapsProvider = StreamProvider<NotificationTap>((ref) async* {
  yield* ref.watch(mobileNotificationsProvider).taps;
});
