/// Entry point for the QCopy desktop shell (macOS).
///
/// Boot sequence (spec §5):
/// 1. [window_manager] initialization — sizes the default window and ensures
///    it is ready before the Flutter view paints.
/// 2. [ProviderScope] with macOS platform-impl overrides injected via
///    [platformProviders] (AC-T16-1).
/// 3. [QCopyDesktopApp] — MaterialApp with Clay Trust theme + l10n.
///
/// The resident services (ClipboardWatcher / BroadcastHandler /
/// TrayController) are wired in subsequent tasks (T-17 ~ T-19); T-16 only
/// scaffolds the DI graph and the app shell.
library;

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:qcopy_desktop/presentation/app.dart';
import 'package:window_manager/window_manager.dart';

// Re-export the root widget so callers importing main.dart can access it
// (matches the T-01 skeleton's public surface).
export 'package:qcopy_desktop/presentation/app.dart' show QCopyDesktopApp;

/// Default window size for the boot window. Real windows (history popup,
/// settings, pairing) manage their own geometry in later tasks.
const Size _kDefaultWindowSize = Size(480, 320);

Future<void> main() async {
  // Ensure Flutter bindings are initialized before any plugin call.
  WidgetsFlutterBinding.ensureInitialized();

  // window_manager initialization (spec §5). Guarded so that headless test
  // environments (no native window) do not crash — tests call runApp()
  // directly via pumpWidget and bypass main().
  await _initWindow();

  // Windows Toast notifications (T-45): local_notifier requires the app
  // name before the first post. Guarded like _initWindow for headless runs.
  await _initNotifications();

  runApp(
    ProviderScope(
      // platformProviders are the default (macOS) overrides; they are
      // declared at the top level so the entire widget tree + resident
      // services share the same DI graph.
      child: const QCopyDesktopApp(),
    ),
  );
}

/// Initializes the native window via window_manager.
///
/// Called once at startup. Failures are non-fatal: on platforms without
/// window_manager support (unit tests, CI) the call is skipped silently.
/// Closing the window hides to the tray instead of quitting (resident-semantics,
/// UI design §4.2) — quit goes through the tray menu.
Future<void> _initWindow() async {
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

/// Hides the window on close instead of destroying the app.
class _ResidentWindowListener implements WindowListener {
  @override
  void onWindowClose() {
    windowManager.hide();
  }

  // Unused WindowListener hooks — kept empty intentionally.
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

/// Registers the Toast app identity for local_notifier (Windows arm).
Future<void> _initNotifications() async {
  if (!Platform.isWindows) return;
  try {
    await localNotifier.setup(appName: 'QCopy');
  } catch (_) {
    // Headless / plugin unavailable — notifications degrade to no-ops.
  }
}
