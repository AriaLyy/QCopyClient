// T-36-ext (2026-10 scheme E, 需求 8): the settings page drops its top status
// bar on the desktop / tablet shell — tab switching lives in the left rail, so
// an in-page back affordance would be a dead end. The phone band (no shell)
// keeps the AppBar untouched (AC5 zero regression).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

Future<void> _pumpSettingsInShell(
  WidgetTester tester, {
  required QCopyShellMode? mode,
  required double width,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: QCopyTheme.lightTheme,
      home: mode == null
          ? const SettingsPage()
          : QCopyShellScope(mode: mode, child: const SettingsPage()),
    ),
  ));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the desktop shell drops the settings AppBar (需求 8)',
      (tester) async {
    await _pumpSettingsInShell(
      tester,
      mode: QCopyShellMode.desktop,
      width: 1200,
    );

    expect(find.byType(AppBar), findsNothing,
        reason: '需求 8: no in-page back / title bar on the desktop shell');
    // 2026-12 方案 B: the pane gains an in-page TITLE ROW (no back
    // affordance — the rail still owns navigation), so the title text is
    // expected now.
    expect(find.text('Settings'), findsOneWidget);
    // The page body is untouched — the status card still leads it.
    // The band (merged connection section) still leads the pane.
    expect(find.byKey(const Key('connection_status_band')), findsOneWidget);
  });

  testWidgets('the tablet shell drops the settings AppBar too',
      (tester) async {
    await _pumpSettingsInShell(
      tester,
      mode: QCopyShellMode.tablet,
      width: 800,
    );

    expect(find.byType(AppBar), findsNothing);
    // The band (merged connection section) still leads the pane.
    expect(find.byKey(const Key('connection_status_band')), findsOneWidget);
  });

  testWidgets('the phone band keeps the AppBar (AC5 zero regression)',
      (tester) async {
    await _pumpSettingsInShell(tester, mode: null, width: 400);

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });
}
