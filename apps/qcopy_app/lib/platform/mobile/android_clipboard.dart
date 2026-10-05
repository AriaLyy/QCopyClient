/// Android implementation of the kernel clipboard contract (T-26 / M2).
///
/// Design (mobile tech doc §5.2): the kernel [ClipboardInterface] models a
/// desktop pasteboard — a synchronous [read] plus a [changeCount] poll
/// stream. Android has neither property: the Flutter clipboard API is async,
/// and Android forbids background clipboard observation (terminal PRD
/// BR-T04 — no polling, for battery). This adapter therefore satisfies the
/// contract as follows:
///
///   - [writeText] writes the system clipboard through Flutter's [Clipboard]
///     API (US-T04 AC1 / US-T06 AC1 send path).
///   - [read] returns the most recently KNOWN snapshot — the cache updated
///     by [writeText] and [readLatest] — so the synchronous kernel signature
///     stays satisfied without any OS polling.
///   - [changeCount] is a never-emitting stream: no Timer is ever created.
///   - The real read path on Android is the async extension [readLatest]
///     (text only, v1.1 scope A-ARCH-3), used by the foreground
///     instant-read flow (US-T04) and the receive pipeline (US-T06).
///
/// The Flutter Clipboard API is already a platform abstraction (it talks to
/// the `flutter/platform` MethodChannel); wrapping it in another backend
/// seam would add no testability beyond what the channel mock in the
/// contract tests already provides, so this class is intentionally thin.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class AndroidClipboard implements ClipboardInterface {
  /// Creates the Android clipboard adapter.
  AndroidClipboard() : _cached = const ClipboardSnapshot();

  /// Most recent known clipboard snapshot (updated by [writeText] and
  /// [readLatest]); served to the kernel's synchronous [read].
  ClipboardSnapshot _cached;

  @override
  ClipboardSnapshot read() => _cached;

  @override
  void writeText(String text) {
    // Cache first so read() reflects the write immediately (the kernel
    // signature is void and cannot observe the async completion).
    _cached = ClipboardSnapshot(text: text);

    // Fire-and-forget: the kernel contract returns void, so there is no
    // caller to receive an error. Failures are contained to avoid unhandled
    // async zone errors; readLatest() remains the source of truth for what
    // the system clipboard actually holds.
    unawaited(
      Clipboard.setData(ClipboardData(text: text))
          .catchError((Object _) {}),
    );
  }

  /// Asynchronously reads the current system clipboard text (AC-T26-3).
  ///
  /// Returns a text [ClipboardSnapshot], or null when the clipboard holds
  /// no (non-empty) text — image/file content does not surface here in
  /// v1.1 (those enter via the share menu instead, A-ARCH-3).
  ///
  /// Also refreshes the [read] cache with the result.
  Future<ClipboardSnapshot?> readLatest() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) {
      _cached = const ClipboardSnapshot();
      return null;
    }
    final snapshot = ClipboardSnapshot(text: text);
    _cached = snapshot;
    return snapshot;
  }

  @override
  Stream<int> get changeCount => const Stream.empty();
}
