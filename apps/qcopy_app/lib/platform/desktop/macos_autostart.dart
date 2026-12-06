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

import 'login_launch.dart' show kAutostartLaunchSwitch;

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

  /// Reads the file at [path], or null when it is absent.
  Future<String?> readString(String path);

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

  /// Writes the LaunchAgent plist so QCopy launches at login — silently: the
  /// argument list carries the login switch (2026-12), which the app (and the
  /// runner) key off to keep the window off screen.
  ///
  /// [executablePath] is the absolute path to the app executable placed first
  /// in the plist's `ProgramArguments`.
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

  /// 自启已开启时，把指向当前 exe 的旧 plist 补成带登录开关的版本
  /// (2026-12 登录静默启动)。
  ///
  /// 2026-12 之前写下的 plist 只有可执行文件，launchd 拉起的进程无从判断
  /// 这是登录启动。只升级本来就写着这个可执行文件的条目 —— 写着别的 exe
  /// 的一律不碰，否则调试包一跑就会把登录项改写成它自己。只在内容不同的
  /// 时候重写；自启关着或已是现状时不动。返回是否改写。
  Future<bool> ensureCurrentCommand({required String executablePath}) async {
    final path = await _store.plistPath(_label);
    try {
      if (!await _store.exists(path)) return false;
      final registered = await _store.readString(path);
      if (registered == null) return false;
      final current = buildPlist(label: _label, executablePath: executablePath);
      if (registered == current) return false;
      // The executable is the first ProgramArguments entry, verbatim.
      if (!registered.contains('<string>$executablePath</string>')) {
        return false;
      }
    } catch (e) {
      throw AutostartException(
        'Failed to read the auto-start plist ($path).',
        cause: e,
      );
    }
    // The rewrite goes through enable(): it owns the write-error wrapping.
    await enable(executablePath: executablePath);
    return true;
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
  ///
  /// `ProgramArguments` is the executable followed by [kAutostartLaunchSwitch]
  /// — launchd hands the list to the process verbatim, which is what lets a
  /// login launch be told apart from a manual one.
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
        <string>$kAutostartLaunchSwitch</string>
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
  Future<String?> readString(String path) async {
    final file = File(path);
    return await file.exists() ? file.readAsString() : null;
  }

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
