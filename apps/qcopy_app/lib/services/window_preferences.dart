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
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart'
    show SyncSizeLimit;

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
  static const String _keyPopupHotkey = 'popupHotkey';
  static const String _keySearchHotkey = 'searchHotkey';
  static const String _keySyncSizeLimitMb = 'syncSizeLimitMb';
  static const String _keyCaptureBannerEnabled = 'captureBannerEnabled';
  static const String _keyMobileTab = 'mobileTab';
  static const String _keyGlassBackgroundPreset = 'backgroundPreset';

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

  /// The user's custom popup hotkey (canonical form, e.g. `cmd+shift+p`), or
  /// null when the platform default is in force. A corrupt or unknown value
  /// reads as null — the default must always be armable.
  Future<String?> loadPopupHotkey() => _loadKey(_keyPopupHotkey);

  /// Persists the popup hotkey; null CLEARS the override (back to default).
  Future<void> savePopupHotkey(String? accelerator) =>
      _saveKey(_keyPopupHotkey, accelerator);

  /// The selected mobile bottom-bar tab name (liquid glass T-3, AA-2).
  /// Stored raw; enum validation lives in the shell layer. Missing, corrupt
  /// or unknown values read as null (= default tab).
  Future<String?> loadMobileTabName() => _loadKey(_keyMobileTab);

  /// Persists the selected mobile tab name; null CLEARS (back to default).
  Future<void> saveMobileTabName(String? name) =>
      _saveKey(_keyMobileTab, name);

  /// The user's custom IN-APP search hotkey (canonical form, e.g.
  /// `ctrl+shift+g`), or null when the platform default is in force. A
  /// corrupt or unknown value reads as null.
  Future<String?> loadSearchHotkey() => _loadKey(_keySearchHotkey);

  /// Persists the search hotkey; null CLEARS the override (back to default).
  Future<void> saveSearchHotkey(String? accelerator) =>
      _saveKey(_keySearchHotkey, accelerator);

  /// The file-sync soft limit in MB (2026-12 size-limit iteration, AC-6/7).
  /// Missing, corrupt or type-mismatched values read as the default (5);
  /// out-of-range values clamp on BOTH read and write (E7).
  Future<int> loadSyncSizeLimitMb() async {
    try {
      final file = await _file();
      if (!await file.exists()) return SyncSizeLimit.defaultMb;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return SyncSizeLimit.defaultMb;
      final value = decoded[_keySyncSizeLimitMb];
      if (value is! int) return SyncSizeLimit.defaultMb;
      return SyncSizeLimit.clampMb(value);
    } on Object {
      return SyncSizeLimit.defaultMb;
    }
  }

  /// Persists the sync soft limit; out-of-range values clamp (E7).
  Future<void> saveSyncSizeLimitMb(int limitMb) =>
      _saveKey(_keySyncSizeLimitMb, SyncSizeLimit.clampMb(limitMb));

  /// Whether the oversized-capture banner may show (PRD A-8). Missing,
  /// corrupt or type-mismatched values read as the default (true).
  Future<bool> loadCaptureBannerEnabled() async {
    try {
      final file = await _file();
      if (!await file.exists()) return true;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return true;
      final value = decoded[_keyCaptureBannerEnabled];
      return value is bool ? value : true;
    } on Object {
      return true;
    }
  }

  /// Persists the capture-banner switch.
  Future<void> saveCaptureBannerEnabled(bool value) =>
      _saveKey(_keyCaptureBannerEnabled, value);

  /// The liquid-glass aurora background preset (liquid glass T-2, AA-2).
  /// Missing, corrupt or unknown values read as the default (auroraDawn).
  Future<GlassPreset> loadBackgroundPreset() async {
    try {
      final file = await _file();
      if (!await file.exists()) return GlassPreset.auroraDawn;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return GlassPreset.auroraDawn;
      final value = decoded[_keyGlassBackgroundPreset];
      if (value is! String) return GlassPreset.auroraDawn;
      for (final preset in GlassPreset.values) {
        if (preset.name == value) return preset;
      }
      return GlassPreset.auroraDawn;
    } on Object {
      return GlassPreset.auroraDawn;
    }
  }

  /// Persists the background preset.
  Future<void> saveBackgroundPreset(GlassPreset preset) =>
      _saveKey(_keyGlassBackgroundPreset, preset.name);

  Future<String?> _loadKey(String key) async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final value = decoded[key];
      return value is String && value.trim().isNotEmpty ? value : null;
    } on Object {
      return null;
    }
  }

  Future<void> _saveKey(String key, Object? value) async {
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
      if (value == null) {
        existing.remove(key);
      } else {
        existing[key] = value;
      }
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
