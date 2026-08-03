import 'package:flutter/material.dart';

// Barrel reachability gate (AC-T01-2): the desktop app depends on the shared
// core ONLY through its public barrel `package:qcopy_sync/qcopy_sync.dart`,
// never via internal library paths. The barrel has no runtime API yet in this
// T-01 skeleton, so the import itself is the contract assertion. Subsequent
// tasks (T-02 ~ T-15) populate the barrel and consume exported symbols here.
// ignore: unused_import
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  runApp(const QCopyDesktopApp());
}

/// Minimal entry widget for the T-01 skeleton.
///
/// Real UI (theme tokens, l10n, window_manager, platform DI) lands in T-16;
/// this placeholder only proves the app boots and the barrel is reachable.
class QCopyDesktopApp extends StatelessWidget {
  const QCopyDesktopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QCopy',
      theme: ThemeData(useMaterial3: true),
      home: const Scaffold(
        body: Center(
          child: Text('QCopy Desktop — skeleton'),
        ),
      ),
    );
  }
}
