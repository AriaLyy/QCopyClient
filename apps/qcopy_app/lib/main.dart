/// Entry point for the QCopy unified client (T-95/T-104).
///
/// Boot sequence:
/// 1. Flutter bindings.
/// 2. Desktop hosts: window_manager init (resident semantics — close hides
///    to tray) and the local_notifier handshake (macOS + Windows toasts).
///    Mobile: no extra host init.
/// 3. [QCopyApp] — unified route table; the startup gate drives pairing /
///    bootstrap per platform (desktop uses the same mobile composition root
///    with the desktop platform arms from `desktop_providers`).
library;

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/router/app.dart';

/// Default window size for the boot window. Real surfaces (history popup,
/// settings, files) manage their own geometry.
const Size _kDefaultWindowSize = Size(480, 320);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final isDesktop = Platform.isWindows || Platform.isMacOS;
  if (isDesktop) {
    await _initDesktopWindow();
    await _initDesktopNotifier();
  }

  // Open the local clipboard store before the first frame: history and files
  // read it synchronously through [localStoreProvider] in their first build.
  // A failure here must not blank the app — those surfaces degrade to their
  // own error states instead.
  LocalStore? localStore;
  if (isDesktop) {
    try {
      final support = await getApplicationSupportDirectory();
      localStore = await SqfliteLocalStore.open(
        dbPath: '${support.path}${Platform.pathSeparator}qcopy.db',
      );
    } catch (_) {
      // Leave the provider unoverridden: surfaces render their error state.
    }
  }

  runApp(ProviderScope(
    overrides: [
      if (localStore != null) localStoreProvider.overrideWithValue(localStore),
    ],
    child: const QCopyApp(),
  ));
}

/// Resident window semantics (UI design §4.2): close hides to tray; quit
/// goes through the tray menu.
Future<void> _initDesktopWindow() async {
  try {
    await windowManager.ensureInitialized();
    await windowManager.setSize(_kDefaultWindowSize);
    await windowManager.setTitle('QCopy');
    await windowManager.setPreventClose(true);
    windowManager.addListener(_ResidentWindowListener());
  } catch (_) {
    // Headless / unsupported environment — skip window setup.
  }
}

/// Initializes local_notifier for the desktop notification arm (T-18 / T-45).
///
/// Windows needs the setup handshake before the first Toast; on macOS the
/// plugin resolves to a local flag, so the same call keeps both hosts on one
/// code path.
Future<void> _initDesktopNotifier() async {
  try {
    await localNotifier.setup(appName: 'QCopy');
  } catch (_) {
    // Headless / plugin unavailable — notifications degrade to no-ops.
  }
}

/// Hides the window on close instead of destroying the app.
class _ResidentWindowListener implements WindowListener {
  @override
  void onWindowClose() {
    windowManager.hide();
  }

  @override
  void onWindowFocus() {}

  @override
  void onWindowBlur() {}

  @override
  void onWindowMaximize() {}

  @override
  void onWindowUnmaximize() {}

  @override
  void onWindowMinimize() {}

  @override
  void onWindowRestore() {}

  @override
  void onWindowResize() {}

  @override
  void onWindowResized() {}

  @override
  void onWindowMove() {}

  @override
  void onWindowMoved() {}

  @override
  void onWindowEnterFullScreen() {}

  @override
  void onWindowLeaveFullScreen() {}

  @override
  void onWindowEvent(String eventName) {}

  @override
  void onWindowDocked() {}

  @override
  void onWindowUndocked() {}
}
