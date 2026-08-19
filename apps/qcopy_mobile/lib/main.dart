/// Entry point for the QCopy mobile shell (Android 10+).
///
/// Boot sequence:
/// 1. [WidgetsFlutterBinding] initialization (plugins register later).
/// 2. [ProviderScope] — the single DI graph shared by the widget tree and
///    the resident services (sync session, broadcast service land in T-28+).
/// 3. [QCopyMobileApp] — MaterialApp with the mobile route table, Clay Trust
///    themes and the startup pairing gate.
///
/// T-25 ships the skeleton only; every platform seam resolves to a
/// placeholder until its task lands (see di/platform_providers.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/presentation/app.dart';

// Re-export the root widget so callers importing main.dart can access it.
export 'package:qcopy_mobile/presentation/app.dart' show QCopyMobileApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    const ProviderScope(
      child: QCopyMobileApp(),
    ),
  );
}
