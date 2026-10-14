// macOS clipboard adapter — NSPasteboard changeCount polling (T-17 / D-F01).
//
// Implements [ClipboardInterface] for macOS by polling
// NSPasteboard.general.changeCount on a [Timer.periodic]. When the count
// increases the new value is emitted on the [changeCount] stream, signaling
// [ClipboardWatcher] that the user copied something.
//
// The raw NSPasteboard access is delegated to a [PasteboardBackend] (DIP):
// [MacosPasteboardBackend] in production, an in-memory double in
// tests. This keeps the polling + stream + read-priority LOGIC fully unit
// testable under FakeAsync without any platform channels.
//
// Read priority: text > image > file. The macOS pasteboard can hold
// multiple representations simultaneously (e.g. a copied file also has a
// path string); text is the most common copy type and is checked first.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

import 'macos_pasteboard_backend.dart';
import 'pasteboard_backend.dart';

/// Default polling interval for NSPasteboard changeCount.
///
/// 500 ms balances responsiveness (US-T01 NFR < 200 ms from change to PUSH
/// trigger — the poll itself contributes at most 500 ms of latency, but the
/// OS changeCount updates synchronously on copy and the watcher pipeline
/// after the poll completes in single-digit milliseconds for text) against
/// CPU cost (2 wakes/s is negligible for a desktop background service).
@visibleForTesting
const Duration kDefaultClipboardPollInterval = Duration(milliseconds: 500);

/// macOS [ClipboardInterface] implementation backed by NSPasteboard.
///
/// Polls [PasteboardBackend.changeCount] on a timer and emits on the
/// [changeCount] stream only when the count increases (avoiding spurious
/// wakes for unchanged reads). The stream is a broadcast stream controlled
/// internally.
class PollingClipboard implements ClipboardInterface {
  /// Creates the macOS clipboard adapter.
  ///
  /// [backend] provides the raw NSPasteboard access. [pollInterval]
  /// controls the changeCount polling cadence; defaults to
  /// [kDefaultClipboardPollInterval].
  PollingClipboard({
    PasteboardBackend? backend,
    Duration pollInterval = kDefaultClipboardPollInterval,
  })  : _backend = backend ?? MacosPasteboardBackend(),
        _pollInterval = pollInterval;

  final PasteboardBackend _backend;
  final Duration _pollInterval;

  Timer? _timer;
  StreamController<int>? _controller;
  int _lastCount = 0;
  bool _running = false;

  @override
  Stream<int> get changeCount {
    _controller ??= StreamController<int>.broadcast(
      // Subscribing IS the contract for "start monitoring": the watcher only
      // does `.listen()`, so polling must arm itself here. Without this the
      // timer never runs and a copy is never detected (D-F01 regression from
      // the T-104 consolidation, which dropped the old poller start call).
      onListen: () {
        if (!_running) start();
      },
    );
    return _controller!.stream;
  }

  /// Whether polling is currently active.
  bool get isRunning => _running;

  /// Starts polling NSPasteboard changeCount.
  ///
  /// Captures the current changeCount as the baseline (so a copy that
  /// happened before [start] does not fire) and emits on [changeCount]
  /// whenever the count increases. Idempotent: calling [start] while
  /// already running is a no-op.
  void start() {
    if (_running) return;
    _running = true;
    _lastCount = _backend.changeCount;
    _timer = Timer.periodic(_pollInterval, _onTick);
  }

  /// Stops polling.
  ///
  /// After [stop], further pasteboard changes are not detected. Calling
  /// [start] again re-arms polling with a fresh baseline.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _running = false;
  }

  /// Timer tick handler: reads changeCount and emits if it increased.
  void _onTick(Timer _) {
    final current = _backend.changeCount;
    if (current > _lastCount) {
      _lastCount = current;
      _controller?.add(current);
    }
  }

  @override
  ClipboardSnapshot read() {
    // Priority: text > image > file. A pasteboard item may carry multiple
    // representations; text is the most common and cheapest to read.
    final text = _backend.text;
    if (text != null && text.isNotEmpty) {
      return ClipboardSnapshot(text: text);
    }
    final image = _backend.imageBytes;
    if (image != null && image.isNotEmpty) {
      return ClipboardSnapshot(imageBytes: image);
    }
    final file = _backend.filePath;
    if (file != null && file.isNotEmpty) {
      return ClipboardSnapshot(filePath: file);
    }
    return const ClipboardSnapshot();
  }

  @override
  void writeText(String text) {
    _backend.writeText(text);
  }
}
