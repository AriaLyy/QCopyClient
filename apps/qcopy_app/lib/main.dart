/// Entry point for the QCopy mobile shell (Android 10+).
///
/// Boot sequence:
/// 1. [WidgetsFlutterBinding] initialization (plugins register later).
/// 2. [ProviderScope] — the single DI graph shared by the widget tree and
///    the resident services, with [connectionStatusOverrides] replacing the
///    kernel connection-status placeholder with the live session stream
///    (T-37 wiring; tech spec §5.1 decision 1).
/// 3. [QCopyApp] — MaterialApp with the unified route table, Clay Trust
///    themes and the startup pairing gate (which applies the bootstrap).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/router/app.dart';

// Re-export the root widget so callers importing main.dart can access it.
export 'package:qcopy_app/core/router/app.dart' show QCopyApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    ProviderScope(
      overrides: connectionStatusOverrides(),
      child: const QCopyApp(),
    ),
  );
}
