// T-5 gate tests: the four core pages ride the glass panel — their scaffolds
// no longer paint an opaque window surface (the panel + aurora behind them
// are the material now, B design). The files preview pane obeys the shell
// band gating wired in T-4 (UA-3).
//
// Widget tests run on the default ProviderContainer: the session-derived
// stream providers degrade to AsyncError by design (app.dart note). Pages
// that need extra seams are skipped here and covered by the T-8 sweep.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/onboarding/onboarding_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/queue/queue_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

Widget _host(Widget page, [List<Override> overrides = const []]) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: QCopyShellScope(
        mode: QCopyShellMode.desktop,
        child: page,
      ),
    ),
  );
}

Future<void> _pumpScaffold(
  WidgetTester tester,
  Widget page, [
  List<Override> overrides = const [],
]) async {
  await tester.pumpWidget(_host(page, overrides));
  // First frame: AsyncNotifier prefs build is in flight; give the page one
  // more frame to settle its scaffold.
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('core pages ride the glass panel (transparent scaffolds)', () {
    testWidgets('chat page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const AssistantPage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('files page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const FileListPage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('favorites page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(
        tester,
        const FileListPage(category: FileCategoryNav.favorite),
      );
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('queue page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const QueuePage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });
  });

  group('files preview pane band gating (wired)', () {
    test('gating helper matches UA-3', () {
      expect(filePreviewVisibleFor(QCopyShellMode.desktop), isTrue);
      expect(filePreviewVisibleFor(QCopyShellMode.narrowDock), isFalse);
    });
  });

  group('remaining pages ride the glass panel (T-6)', () {
    testWidgets('settings page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const SettingsPage(), [
        secureStorageBackendProvider
            .overrideWithValue(_InMemorySecureBackend()),
      ]);
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('pairing guide paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const PairingGuidePage());
      // The page auto-starts LAN discovery (a 5s FakeTimer); flush it past
      // its fire so the test ends with no pending timers.
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('onboarding paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const OnboardingPage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('revoked page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const RevokedPage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });
  });
}

/// In-memory secure storage for the settings page host (same recipe as
/// settings_page_shell_test).
class _InMemorySecureBackend implements SecureStorageBackend {
  final Map<String, String> _values = {};

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async =>
      _values[key] = value;
}
