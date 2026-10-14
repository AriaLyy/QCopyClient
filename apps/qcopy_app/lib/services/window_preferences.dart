/// Desktop window-behaviour preferences (persisted JSON under the app
/// support dir) + the process-wide switch the resident window listener reads.
///
/// `main.dart` builds the window listener BEFORE the ProviderScope exists, so
/// the "minimize to tray" behaviour cannot live in a Riverpod provider — the
/// settings UI and this notifier meet at [minimizeToTraySetting] instead.
/// (Only the notifier touches Flutter; the store itself is pure dart:io.)
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier;

/// Whether clicking the window's CLOSE button tucks it into the tray
/// (hidden; only the tray icon remains, tray menu has 退出) or really quits.
///
/// Process-wide on purpose — see the library doc.
final ValueNotifier<bool> minimizeToTraySetting = ValueNotifier<bool>(true);

/// Resolves the directory the preferences file lives in.
typedef WindowPrefsDirResolver = Future<Directory> Function();

/// Loads/saves window behaviour preferences.
///
/// Pure Dart with an injectable base-dir resolver; every method degrades to
/// the default on failure (a broken prefs file must never block the window).
class WindowPreferences {
  /// Creates the store.
  WindowPreferences({required WindowPrefsDirResolver resolveBaseDir})
      : _resolveBaseDir = resolveBaseDir;

  static const String _fileName = 'window_prefs.json';
  static const String _keyMinimizeToTray = 'minimizeToTray';

  final WindowPrefsDirResolver _resolveBaseDir;

  /// Whether minimize hides to tray. Default TRUE (the tray is the only way
  /// back once the taskbar entry is gone); a missing or corrupt file reads
  /// as the default.
  Future<bool> loadMinimizeToTray() async {
    try {
      final file = await _file();
      if (!await file.exists()) return true;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return true;
      return decoded[_keyMinimizeToTray] is bool
          ? decoded[_keyMinimizeToTray] as bool
          : true;
    } on Object {
      return true;
    }
  }

  /// Persists the minimize-to-tray choice.
  Future<void> saveMinimizeToTray(bool value) async {
    try {
      final file = await _file();
      final existing = await (() async {
        try {
          if (await file.exists()) {
            final decoded = jsonDecode(await file.readAsString());
            if (decoded is Map<String, dynamic>) return decoded;
          }
        } on Object {
          // Corrupt file — start a fresh map.
        }
        return <String, dynamic>{};
      })();
      existing[_keyMinimizeToTray] = value;
      await file.writeAsString(jsonEncode(existing), flush: true);
    } on Object {
      // The in-run notifier still carries the choice.
    }
  }

  Future<File> _file() async {
    final base = await _resolveBaseDir();
    return File('${base.path}/$_fileName');
  }
}
