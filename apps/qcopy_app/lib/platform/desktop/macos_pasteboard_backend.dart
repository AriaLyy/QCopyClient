// UNVERIFIED-ON-MACOS: authored on a Windows host — the MethodChannel logic
// is contract-tested against a fake channel here, but the live NSPasteboard
// round-trip needs a real macOS build (see README 平台能力 / T-17 checklist).
//
// macOS pasteboard backend (T-17 / D-F01): [PasteboardBackend] implemented
// over a MethodChannel to native Swift (`macos/Runner/MacosPasteboardChannel.swift`).
//
// This is the macOS counterpart of [WinPasteboardBackend]: same abstract
// interface, different transport — Win32 FFI there, one MethodChannel here
// (hand-rolled dart:ffi against Objective-C NSPasteboard is not worth it
// while a Swift runner file already exists).
//
// Channel contract (`com.qcopy.desktop/pasteboard`, StandardMethodCodec):
//   sequenceNumber  → int                  (NSPasteboard changeCount)
//   readText        → String?              (string(forType: .string))
//   writeText       : String   → bool      (clearContents + setString)
//   readImage       → Uint8List?           (PNG bytes; TIFF re-encoded natively)
//   writeImage      : Uint8List → bool     (PNG bytes via setData(.png))
//   readFilePaths   → List<String>?        (file URLs as POSIX paths)
//   writeFilePaths  : List<String> → bool  (file URL references)
//
// Sync-vs-async note: [PasteboardBackend] is intentionally synchronous
// (NSPasteboard reads are synchronous NATIVELY), but a MethodChannel
// round-trip is asynchronous from Dart. The bridge is a snapshot cache:
//   * the sync getters return the last refreshed snapshot and schedule a
//     coalesced refresh for the next read, so [PollingClipboard]'s 500 ms
//     tick sees each pasteboard change on the following tick (one extra
//     tick of latency vs. a native sync read — accepted for T-17);
//   * the constructor primes the cache so [PollingClipboard.start]'s
//     baseline capture reads the real changeCount, not 0;
//   * [refresh] re-fetches the content payload only when the sequence
//     number moved, keeping an idle poll at one cheap channel call.
// When the native handler is missing (Swift side not compiled in), every
// refresh fails with MissingPluginException, which is logged ONCE; the
// snapshot stays empty and the getters keep answering — degrade with a log,
// never a crash.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'pasteboard_backend.dart';

/// MethodChannel name shared with `macos/Runner/MacosPasteboardChannel.swift`.
const String kPasteboardChannelName = 'com.qcopy.desktop/pasteboard';

/// Immutable NSPasteboard snapshot delivered by one [MacosPasteboardBackend]
/// refresh cycle.
@immutable
class _PasteboardSnapshot {
  const _PasteboardSnapshot({
    this.sequenceNumber = 0,
    this.text,
    this.imagePng,
    this.paths = const <String>[],
  });

  final int sequenceNumber;
  final String? text;
  final Uint8List? imagePng;
  final List<String> paths;
}

/// Production macOS pasteboard backend over the `T-17` MethodChannel.
///
/// The [channel] is an injectable seam (mirrors how `bonsoir_mdns.dart`
/// injects its browser): production passes nothing and gets the real
/// `com.qcopy.desktop/pasteboard` channel; tests subclass [MethodChannel]
/// and override [MethodChannel.invokeMethod] to run the contract on the
/// host VM without any platform messenger.
class MacosPasteboardBackend implements PasteboardBackend {
  /// Channel name mirror of [kPasteboardChannelName] (class-scoped alias the
  /// contract tests use to build their fake channel).
  static const String channelName = kPasteboardChannelName;

  /// Creates the backend. [channel] defaults to the production channel.
  ///
  /// The constructor primes the snapshot cache asynchronously (see the
  /// sync-vs-async note in the library docs); a priming failure (e.g. the
  /// native handler is not registered) is swallowed and logged once.
  MacosPasteboardBackend({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(kPasteboardChannelName) {
    unawaited(refresh());
  }

  final MethodChannel _channel;

  /// Last snapshot delivered by [refresh]; the sync getters answer from it.
  _PasteboardSnapshot _snapshot = const _PasteboardSnapshot();

  /// In-flight refresh (coalescing guard) — getters share one round-trip.
  Future<void>? _refreshing;

  /// Set after the first channel failure so the degrade log is emitted once,
  /// not on every 500 ms poll tick.
  bool _loggedChannelFailure = false;

  // -------------------------------------------------------------------------
  // Async contract surface — 1:1 with the native channel methods
  // -------------------------------------------------------------------------

  /// NSPasteboard changeCount (`sequenceNumber` channel method).
  Future<int> fetchSequenceNumber() async =>
      await _invoke<int>('sequenceNumber') ?? 0;

  /// Plain-text pasteboard content (`readText`), null when absent.
  Future<String?> fetchText() => _invoke<String?>('readText');

  /// PNG image bytes (`readImage`), null when the pasteboard holds no image.
  Future<Uint8List?> fetchImagePng() => _invoke<Uint8List?>('readImage');

  /// File paths of the pasted file references (`readFilePaths`).
  Future<List<String>?> fetchFilePaths() async {
    final raw = await _invoke<List<Object?>>('readFilePaths');
    return raw?.cast<String>();
  }

  /// Replaces the pasteboard with [value] as plain text (`writeText`).
  ///
  /// Returns the native success flag; on success the snapshot is refreshed
  /// because the app's own write bumps the NSPasteboard changeCount.
  Future<bool> pushText(String value) async {
    final ok = await _invoke<bool>('writeText', value) ?? false;
    if (ok) await refresh();
    return ok;
  }

  /// Replaces the pasteboard with [png] image bytes (`writeImage`).
  Future<bool> pushImagePng(Uint8List png) =>
      _invoke<bool>('writeImage', png).then((ok) => ok ?? false);

  /// Replaces the pasteboard with file references for [paths]
  /// (`writeFilePaths`).
  Future<bool> pushFilePaths(List<String> paths) =>
      _invoke<bool>('writeFilePaths', paths).then((ok) => ok ?? false);

  /// Fetches the current pasteboard state into the snapshot cache.
  ///
  /// Cheap when nothing changed (one `sequenceNumber` call). Errors —
  /// including MissingPluginException when the Swift handler is absent —
  /// are swallowed and logged once; the previous snapshot is kept.
  Future<void> refresh() async {
    try {
      final count = await _invoke<int>('sequenceNumber');
      if (count == null || count == _snapshot.sequenceNumber) return;
      final text = await _invoke<String?>('readText');
      final image = await _invoke<Uint8List?>('readImage');
      final paths = await _invoke<List<Object?>>('readFilePaths');
      _snapshot = _PasteboardSnapshot(
        sequenceNumber: count,
        text: text,
        imagePng: image,
        paths: paths?.cast<String>() ?? const <String>[],
      );
    } on Object catch (error) {
      _logChannelFailure(error);
    }
  }

  // -------------------------------------------------------------------------
  // PasteboardBackend — synchronous facade over the snapshot cache
  // -------------------------------------------------------------------------

  @override
  int get changeCount {
    _scheduleRefresh();
    return _snapshot.sequenceNumber;
  }

  @override
  String? get text {
    _scheduleRefresh();
    return _snapshot.text;
  }

  @override
  List<int>? get imageBytes {
    _scheduleRefresh();
    return _snapshot.imagePng;
  }

  @override
  String? get filePath {
    _scheduleRefresh();
    return _snapshot.paths.isEmpty ? null : _snapshot.paths.first;
  }

  @override
  void writeText(String value) {
    // Sync facade: the push is fire-and-forget, so a channel failure (e.g.
    // native handler missing) must be swallowed + logged here — an unawaited
    // error would otherwise escape into the caller's error zone.
    unawaited(pushText(value).catchError((Object error) {
      _logChannelFailure(error);
      return false;
    }));
  }

  @override
  bool writeImage(List<int> image) => false; // Image writes ride [pushImage]'s
  // async channel surface (issue #202 keeps the sync [PasteboardBackend]
  // contract text-only on macOS); callers use the AutoPaste arm there.

  // -------------------------------------------------------------------------

  /// Types a channel round-trip. Payload-type errors surface on the returned
  /// future and are handled by the caller ([refresh] swallows+logs; the async
  /// contract surface propagates them).
  Future<T?> _invoke<T>(String method, [Object? arguments]) =>
      _channel.invokeMethod<T>(method, arguments);

  /// Starts a refresh unless one is already in flight (coalescing).
  void _scheduleRefresh() {
    _refreshing ??= refresh().whenComplete(() => _refreshing = null);
  }

  /// One-line degrade log for the first channel failure only (the 500 ms
  /// poll would otherwise spam the pipeline log when the native side is
  /// missing).
  void _logChannelFailure(Object error) {
    if (_loggedChannelFailure) return;
    _loggedChannelFailure = true;
    debugPrint(
      'MacosPasteboardBackend: channel "$kPasteboardChannelName" failed '
      '(native handler missing? see MainFlutterWindow.awakeFromNib) — '
      'degrading to empty snapshots: $error',
    );
  }
}
