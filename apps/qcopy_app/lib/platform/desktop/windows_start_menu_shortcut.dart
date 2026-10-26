/// Windows Start-Menu shortcut freshness guard (Toast / taskbar identity).
///
/// Win11 resolves the taskbar button icon and the Toast identity through the
/// AppUserModelID that local_notifier sets on this process (`SetCurrentProcess
/// ExplicitAppUserModelID("QCopy")`) to the Start-Menu shortcut carrying that
/// AUMID as its `System.AppUserModel.ID` property — per the Windows shell docs
/// (Application User Model IDs → Where to Assign), the shortcut's command
/// line, icon and text then become the taskbar button's identity.
///
/// The plugin's `ShortcutPolicy.requireCreate` only validates the shortcut's
/// AUMID PROPERTY; it never revisits a stale TARGET. A shortcut authored for
/// an older exe location therefore survives project renames and keeps serving
/// a dead path: the taskbar button falls back to the generic window glyph and
/// the Start-Menu entry fails to launch.
///
/// This guard runs before `localNotifier.setup`: when the recorded exe path
/// differs from the running one — or no run was recorded yet and a shortcut
/// exists — the .lnk is deleted, so the plugin recreates it against the
/// current exe within the same boot (its `createShellLinkHelper` uses
/// `GetModuleFileName`, i.e. the RUNNING exe, and the button icon follows the
/// target). Pure dart:io; every failure degrades to a no-op so the guard can
/// never block boot — the worst case is a stale shortcut for one more run.
library;

import 'dart:convert';
import 'dart:io';

/// Resolves the directory the guard's state file lives in.
typedef ShortcutStateDirResolver = Future<Directory> Function();

/// Deletes the app's Start-Menu .lnk when it cannot be for the current exe.
class WindowsStartMenuShortcut {
  /// Creates the guard. [appDataDir] overrides %APPDATA% (tests); production
  /// resolves it from the process environment.
  WindowsStartMenuShortcut({
    required this.appName,
    required this.currentExePath,
    required this.resolveBaseDir,
    String? appDataDir,
  }) : _appDataDir = appDataDir;

  final String appName;
  final String currentExePath;
  final ShortcutStateDirResolver resolveBaseDir;
  final String? _appDataDir;

  static const String _stateFileName = 'win_shortcut_state.json';
  static const String _keyExePath = 'exePath';

  /// Mirrors WinToast's `%APPDATA%\Microsoft\Windows\Start Menu\Programs\`.
  static const String _kShellLinksSubPath =
      r'\Microsoft\Windows\Start Menu\Programs';

  /// Reconciles the shortcut with the running exe. Idempotent.
  Future<void> ensureTargetsCurrentExe() async {
    try {
      // Resolve state first: a broken base dir must no-op the whole guard,
      // not delete-without-record (that would churn the lnk every boot).
      final state = await _stateFile();
      final recorded = _readExePath(state);
      final link = File(_linkPath());
      if (recorded != currentExePath && await link.exists()) {
        await link.delete();
      }
      await _writeExePath(state, currentExePath);
    } on Object {
      // Never block boot on the guard — retried on the next start.
    }
  }

  String _linkPath() {
    final appData = _appDataDir ?? Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) {
      throw StateError('APPDATA is not set; cannot locate Start Menu.');
    }
    return '$appData$_kShellLinksSubPath\\$appName.lnk';
  }

  /// Missing or corrupt state reads as "unknown" → reconcile.
  String? _readExePath(File file) {
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        final value = decoded[_keyExePath];
        if (value is String) return value;
      }
    } on Object {
      return null;
    }
    return null;
  }

  Future<void> _writeExePath(File file, String exePath) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode(<String, String>{_keyExePath: exePath}),
      flush: true,
    );
  }

  Future<File> _stateFile() async {
    final base = await resolveBaseDir();
    return File('${base.path}/$_stateFileName');
  }
}
