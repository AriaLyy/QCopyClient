/// Instant-read DI wiring — T-30 / M4 (US-T04, tech spec §3 + §4),
/// chat-draft revision (2026-10 assistant redesign).
///
/// Assembles the [ResumeClipReader] from the T-26 clipboard seam
/// (AndroidClipboard.readLatest) and the kernel [LocalStore]; exposes the
/// resident [AppLifecycleObserver]; and publishes the composer draft the
/// chat composer (assistant input bar) fills its text field from.
///
/// The reader never pushes: an accepted clipboard text flows to
/// [composerDraftProvider] and leaves the device only when the user taps
/// send (the chat "draft" pattern — see `resume_clip_reader.dart`).
///
/// App-startup wiring note: [appLifecycleObserverProvider] is armed by the
/// startup bootstrap (`di/app_startup.dart`) on Android, exactly like
/// before the redesign. Tests override every seam.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_clipboard.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_app/services/app_lifecycle_observer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Assembles the US-T04 instant-read use case from the T-26 clipboard seam
/// and the kernel LocalStore (server-latest proxy).
final resumeClipReaderProvider = Provider<ResumeClipReader>((ref) {
  // The cast asserts the mobile arm: readLatest is the Android-only async
  // extension (tech spec §5.2), and on the desktop hosts the resident
  // outbound watcher covers clipboard capture instead. A desktop resolution
  // fails here and the startup applier degrades the observer stage.
  final clipboard = ref.watch(clipboardProvider) as AndroidClipboard;
  return ResumeClipReaderImpl(
    readLatest: clipboard.readLatest,
    localStore: ref.watch(syncLocalStoreProvider),
    dedupGuard: DedupGuard(),
  );
});

/// The resident foreground instant-read observer (US-T04 / M-F02).
///
/// Constructed once per app run; disposes with the container. Throws while
/// the reader seam cannot resolve (non-Android clipboard, store not yet
/// loaded) — consumers that must not crash degrade through
/// [appLifecycleObserverOrNullProvider]; the startup bootstrap arms this
/// provider behind its own try/catch.
final appLifecycleObserverProvider = Provider<AppLifecycleObserver>((ref) {
  final observer =
      AppLifecycleObserver(reader: ref.watch(resumeClipReaderProvider));
  ref.onDispose(observer.dispose);
  return observer;
});

/// [appLifecycleObserverProvider], or `null` while the reader seam cannot
/// resolve.
///
/// Degradation, never a crash: the reader needs the Android clipboard seam
/// (`clipboardProvider as AndroidClipboard`) and the kernel LocalStore, so
/// it only resolves on Android with the T-37 bootstrap store loaded — on
/// desktop (PollingClipboard / no readLatest) and in every "not yet loaded"
/// window this returns `null` and the composer simply never sees drafts
/// (instant read is Android-only by design; app_startup arms the observer
/// behind the same degradation). Watching through this nullable provider
/// keeps the dependency live: when the seam later resolves, the composer
/// rebuilds and drafts start flowing.
final appLifecycleObserverOrNullProvider =
    Provider<AppLifecycleObserver?>((ref) {
  try {
    return ref.watch(appLifecycleObserverProvider);
  } on Object {
    return null;
  }
});

/// One clipboard text accepted as a composer draft (the chat "draft"
/// pattern: fill the input, hint, send only on explicit user action).
class ComposerDraft {
  const ComposerDraft({required this.text, required this.sequence});

  /// The clipboard text to put into the composer's text field.
  final String text;

  /// Monotonic counter so the composer can distinguish two identical drafts
  /// (each fill is a fresh user-visible event).
  final int sequence;

  @override
  String toString() => 'ComposerDraft(text: $text, sequence: $sequence)';
}

/// Holds the latest composer draft for the chat input bar.
///
/// Fed from the observer's [AppLifecycleObserver.drafts] stream; `null`
/// means "nothing to fill". Resolves through
/// [appLifecycleObserverOrNullProvider], so a non-Android or not-yet-loaded
/// container degrades to a permanently-empty draft (never a build error in
/// the composer that listens here).
class ComposerDraftNotifier extends Notifier<ComposerDraft?> {
  int _sequence = 0;

  @override
  ComposerDraft? build() {
    final observer = ref.watch(appLifecycleObserverOrNullProvider);
    if (observer == null) return null;
    final subscription = observer.drafts.listen((text) {
      state = ComposerDraft(text: text, sequence: ++_sequence);
    });
    ref.onDispose(subscription.cancel);
    return null;
  }
}

/// The composer draft flag (consumed by the assistant input bar).
final composerDraftProvider =
    NotifierProvider<ComposerDraftNotifier, ComposerDraft?>(
  ComposerDraftNotifier.new,
);
