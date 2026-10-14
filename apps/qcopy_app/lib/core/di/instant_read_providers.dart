/// Instant-read DI wiring — T-30 / M4 (US-T04, tech spec §3 + §4).
///
/// Assembles the [ResumeClipReader] from the T-26 clipboard seam
/// (AndroidClipboard.readLatest), the T-28 session (MobileSyncSession.push)
/// and the kernel [LocalStore]; exposes the resident
/// [AppLifecycleObserver]; and publishes the A10 staggered-entrance hint
/// the assistant list (T-31) animates on.
///
/// App-startup wiring note: [appLifecycleObserverProvider] resolves only
/// after the session config / persistence placeholders in
/// `di/sync_providers.dart` land (T-32/T-36) — the shell then constructs the
/// observer once at startup, exactly like [connectionStatusOverrides] is
/// applied there. Tests override every seam.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_clipboard.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_app/services/app_lifecycle_observer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// `source_app` reported on instant-read pushes (contract §2.4 field).
const String kInstantReadSourceApp = 'qcopy-mobile';

/// Assembles the US-T04 instant-read use case from the T-26/T-28 seams.
final resumeClipReaderProvider = Provider<ResumeClipReader>((ref) {
  // The cast asserts the mobile arm: readLatest is the Android-only async
  // extension (tech spec §5.2), and on the desktop hosts the resident
  // outbound watcher covers clipboard capture instead. A desktop resolution
  // fails here and the startup applier degrades the observer stage.
  final clipboard = ref.watch(clipboardProvider) as AndroidClipboard;
  return ResumeClipReaderImpl(
    readLatest: clipboard.readLatest,
    localStore: ref.watch(syncLocalStoreProvider),
    push: ref.watch(syncSessionProvider).push,
    dedupGuard: DedupGuard(),
    deviceId: ref.watch(syncSessionConfigProvider).deviceId,
    sourceApp: kInstantReadSourceApp,
  );
});

/// The resident foreground instant-read observer (US-T04 / M-F02).
///
/// Constructed once per app run; disposes with the container.
final appLifecycleObserverProvider = Provider<AppLifecycleObserver>((ref) {
  final observer =
      AppLifecycleObserver(reader: ref.watch(resumeClipReaderProvider));
  ref.onDispose(observer.dispose);
  return observer;
});

/// One accepted instant-read item flagged for the assistant-list staggered
/// entrance (UI design §2.5 / A10 — list animation, never a Toast).
class InstantReadHint {
  const InstantReadHint({required this.item, required this.sequence});

  /// The item inserted by the accepted push.
  final RecentItem item;

  /// Monotonic counter so the list can distinguish two entrances even when
  /// the underlying items compare equal.
  final int sequence;

  @override
  String toString() =>
      'InstantReadHint(item: $item, sequence: $sequence)';
}

/// Holds the latest staggered-entrance hint for the assistant list (A10).
///
/// Fed from the observer's [AppLifecycleObserver.newItems] stream; `null`
/// means "nothing new to animate".
class InstantReadHintNotifier extends Notifier<InstantReadHint?> {
  int _sequence = 0;

  @override
  InstantReadHint? build() {
    final observer = ref.watch(appLifecycleObserverProvider);
    final subscription = observer.newItems.listen((item) {
      state = InstantReadHint(item: item, sequence: ++_sequence);
    });
    ref.onDispose(subscription.cancel);
    return null;
  }
}

/// The assistant-list animation flag (consumed by the list UI, T-31).
final instantReadHintProvider =
    NotifierProvider<InstantReadHintNotifier, InstantReadHint?>(
  InstantReadHintNotifier.new,
);
