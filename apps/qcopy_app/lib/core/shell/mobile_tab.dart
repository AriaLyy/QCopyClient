/// Domain + Riverpod wiring for the mobile bottom tab bar (liquid glass T-3):
/// the four top-level destinations, their persistence store, and the app-wide
/// selected-tab mirror. Read/write failures degrade to chat (default tab).
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/services/window_preferences.dart';

/// The four tabs of the mobile bottom bar, in PRD order (AS-2).
enum MobileTab { chat, files, favorites, queue }

/// Persistence for the selected mobile tab over the app's existing preference
/// store (AA-2); injectable for tests (temp dir).
class MobileTabStore {
  /// Creates the store; [prefs] is injectable for tests.
  MobileTabStore({WindowPreferences? prefs}) : _prefs = prefs;

  final WindowPreferences? _prefs;

  WindowPreferences get _store =>
      _prefs ?? WindowPreferences(resolveBaseDir: defaultResolve);

  /// Used when no override is provided; kept as a typedef target so tests can
  /// construct the real store without the path_provider import here.
  static Future<Directory> defaultResolve() =>
      getApplicationSupportDirectory();

  /// Reads the persisted tab; missing/corrupt/unknown values read as chat.
  Future<MobileTab> read() async {
    final name = await _store.loadMobileTabName();
    if (name == null) return MobileTab.chat;
    for (final tab in MobileTab.values) {
      if (tab.name == name) return tab;
    }
    return MobileTab.chat;
  }

  /// Persists the selected tab.
  Future<void> write(MobileTab tab) => _store.saveMobileTabName(tab.name);
}

/// The mobile tab store binding (overridable in tests).
final mobileTabStoreProvider = Provider<MobileTabStore>((ref) {
  return MobileTabStore();
});

/// App-wide selected-tab mirror: loaded from the store in `build`, updated
/// by the tab bar, read by the shell. AsyncNotifier (Riverpod 2.x) — a
/// StateNotifier desyncs its state from the provider cache (observed 2026-12).
final mobileTabProvider =
    AsyncNotifierProvider<MobileTabController, MobileTab>(
  MobileTabController.new,
);

/// Loads the persisted tab, then serves in-memory updates with write-through.
class MobileTabController extends AsyncNotifier<MobileTab> {
  @override
  Future<MobileTab> build() async {
    try {
      return await ref.watch(mobileTabStoreProvider).read();
    } on Object {
      // Degrade to the default tab.
      return MobileTab.chat;
    }
  }

  /// Switches the tab: mirror first, then write-through to the store.
  Future<void> select(MobileTab tab) async {
    state = AsyncData(tab);
    try {
      await ref.read(mobileTabStoreProvider).write(tab);
    } on Object {
      // Keep the in-memory choice.
    }
  }
}
