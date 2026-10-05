/// macOS auto-start adapter (D-F05).
///
/// Manages a launchd LaunchAgent that launches QCopy at login. On enable a
/// plist is written to `~/Library/LaunchAgents/com.qcopy.desktop.plist`; on
/// disable the plist is removed. This matches UI design §5.2: the settings
/// "登录时自动启动 QCopy" switch toggles the LaunchAgent on macOS.
///
/// The filesystem / path_provider access is isolated behind the injectable
/// [LaunchAgentStore] seam so the enable / disable / isEnabled lifecycle and
/// the plist XML generation can be unit-tested without a real disk (mirrors
/// the `BonjourBrowser` / `HotkeyRegistrar` seam patterns).
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Default LaunchAgent label (reverse-DNS bundle identifier).
const String kDefaultAutostartLabel = 'com.qcopy.desktop';

/// Wraps a filesystem error raised while writing or removing the LaunchAgent
/// plist. Callers surface this to the settings toggle as a non-fatal failure.
class AutostartException implements Exception {
  /// Human-readable description.
  final String message;

  /// Underlying OS error, kept opaque.
  final Object? cause;

  AutostartException(this.message, {this.cause});

  @override
  String toString() {
    final c = cause;
    return c == null
        ? 'AutostartException: $message'
        : 'AutostartException: $message (cause: $c)';
  }
}

/// Platform-channel-free LaunchAgent filesystem seam.
///
/// The production implementation [PathProviderLaunchAgentStore] resolves the
/// LaunchAgents directory via `path_provider` and writes the plist with
/// `dart:io`; tests inject an in-memory fake so no disk / platform code runs.
abstract class LaunchAgentStore {
  /// Absolute path of the plist for [label], i.e.
  /// `~/Library/LaunchAgents/<label>.plist`.
  Future<String> plistPath(String label);

  /// Whether a file exists at [path].
  Future<bool> exists(String path);

  /// Writes [content] to [path], creating or overwriting it.
  Future<void> writeString(String path, String content);

  /// Deletes the file at [path]. Implementations must be idempotent
  /// (no-op when the file is absent).
  Future<void> delete(String path);
}

/// Manages the QCopy login LaunchAgent (D-F05).
class AutostartService {
  final LaunchAgentStore _store;
  final String _label;

  /// [store] defaults to the real [PathProviderLaunchAgentStore]; tests
  /// inject a fake to avoid disk / platform access. [label] is the
  /// LaunchAgent reverse-DNS identifier.
  AutostartService({LaunchAgentStore? store, String label = kDefaultAutostartLabel})
      : _store = store ?? PathProviderLaunchAgentStore(),
        _label = label;

  /// Whether the LaunchAgent plist currently exists (i.e. auto-start is on).
  Future<bool> isEnabled() async {
    return _store.exists(await _store.plistPath(_label));
  }

  /// Writes the LaunchAgent plist so QCopy launches at login.
  ///
  /// [executablePath] is the absolute path to the app executable placed in
  /// the plist's `ProgramArguments`.
  Future<void> enable({required String executablePath}) async {
    final path = await _store.plistPath(_label);
    final plist = buildPlist(label: _label, executablePath: executablePath);
    try {
      await _store.writeString(path, plist);
    } catch (e) {
      throw AutostartException(
        'Failed to enable auto-start (could not write $path).',
        cause: e,
      );
    }
  }

  /// Removes the LaunchAgent plist. Idempotent: a no-op when auto-start is
  /// already off.
  Future<void> disable() async {
    final path = await _store.plistPath(_label);
    if (!await _store.exists(path)) return;
    try {
      await _store.delete(path);
    } catch (e) {
      throw AutostartException(
        'Failed to disable auto-start (could not delete $path).',
        cause: e,
      );
    }
  }

  /// Builds the LaunchAgent plist XML for [label] and [executablePath].
  ///
  /// Pure and synchronous so it can be unit-tested in isolation. The plist
  /// declares `RunAtLoad` (launch at login) and `KeepAlive=false` (do not
  /// respawn after the user quits — the app respects user intent).
  static String buildPlist({
    required String label,
    required String executablePath,
  }) {
    return '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$label</string>
    <key>ProgramArguments</key>
    <array>
        <string>$executablePath</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>''';
  }
}

/// Production [LaunchAgentStore] backed by `path_provider` + `dart:io`.
///
/// Resolves the user's `~/Library` directory via [getLibraryDirectory] and
/// appends `LaunchAgents/<label>.plist`. File I/O uses [File] / [Directory]
/// from `dart:io`.
class PathProviderLaunchAgentStore implements LaunchAgentStore {
  const PathProviderLaunchAgentStore();

  @override
  Future<String> plistPath(String label) async {
    final libraryDir = await getLibraryDirectory();
    return '${libraryDir.path}/LaunchAgents/$label.plist';
  }

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<void> writeString(String path, String content) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  @override
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
