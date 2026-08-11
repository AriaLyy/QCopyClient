// T-23 widget tests: SettingsPage (UI design §5, AC-T23-1..5).
//
// Seam under test: SettingsPage widget — renders the 560 x 520 settings window
// with connection status bar, host:port validation + test connection, fingerprint
// management + re-pair, fingerprint mismatch warning, autostart switch, and theme
// selection. Providers are overridden with in-memory fakes.
import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/di/platform_providers.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/settings/settings_page.dart';
import 'package:qcopy_desktop/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_desktop/presentation/pages/settings/settings_state.dart';
import 'package:qcopy_desktop/presentation/pages/settings/widgets/connection_status_bar.dart';
import 'package:qcopy_desktop/presentation/pages/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_desktop/platform/macos_autostart.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test fakes
// ---------------------------------------------------------------------------

class _FakeFingerprintStore implements FingerprintStore {
  _FakeFingerprintStore(this._fp);
  String? _fp;

  @override
  Future<String?> getFingerprint() async => _fp;

  @override
  Future<void> setFingerprint(String fingerprint) async {
    _fp = fingerprint;
  }

  @override
  Future<void> close() async {}
}

class _FakeAutostartStore implements LaunchAgentStore {
  bool _exists = false;
  final List<String> written = [];

  @override
  Future<String> plistPath(String label) async => '/tmp/$label.plist';

  @override
  Future<bool> exists(String path) async => _exists;

  @override
  Future<void> writeString(String path, String content) async {
    _exists = true;
    written.add(content);
  }

  @override
  Future<void> delete(String path) async {
    _exists = false;
  }
}

/// Emits the initial status on a delay so the StreamProvider is subscribed.
Stream<ConnectionStatus> _statusStream(ConnectionStatus initial) {
  final c = StreamController<ConnectionStatus>();
  c.add(initial);
  // Close after emitting so the stream completes cleanly.
  Future.delayed(Duration.zero, c.close);
  return c.stream;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Widget _wrap(
  List<Override> overrides,
  Widget child,
) {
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
      home: Scaffold(body: child),
    ),
  );
}

Future<void> _pumpSettings(
  WidgetTester tester,
  List<Override> overrides, {
  VoidCallback? onRePair,
}) async {
  await tester.pumpWidget(
    _wrap(overrides, SettingsPage(onRePair: onRePair)),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 500));
}

/// Common overrides for tests that need a fake fingerprint and autostart.
List<Override> _baseOverrides({
  required ConnectionStatus status,
  required _FakeFingerprintStore fp,
  required _FakeAutostartStore autoStore,
  ConnectionTester? tester,
  bool mismatch = false,
}) {
  return [
    fingerprintStoreProvider.overrideWithValue(fp),
    settingsConnectionStatusProvider.overrideWith(
      (ref) => _statusStream(status),
    ),
    autostartProvider.overrideWithValue(
      AutostartService(store: autoStore),
    ),
    if (tester != null)
      connectionTesterProvider.overrideWithValue(tester),
    if (mismatch)
      fingerprintMismatchProvider.overrideWith((ref) => true),
  ];
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('SettingsPage (AC-T23-1: status bar)', () {
    testWidgets('shows green dot and Connected text when online',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus(state: ConnectionState.online),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      final bar = tester.widget<ConnectionStatusBar>(
        find.byType(ConnectionStatusBar),
      );
      expect(bar.status.state, ConnectionState.online);
      expect(find.textContaining('Connected'), findsWidgets);
    });

    testWidgets('shows yellow dot and Reconnecting text when reconnecting',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus(
            state: ConnectionState.reconnecting,
            reconnectAttempt: 2,
            secondsToNextRetry: 4,
          ),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      final bar = tester.widget<ConnectionStatusBar>(
        find.byType(ConnectionStatusBar),
      );
      expect(bar.status.state, ConnectionState.reconnecting);
      expect(find.textContaining('Reconnecting'), findsWidgets);
    });

    testWidgets('shows red dot and Disconnected text when offline',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      final bar = tester.widget<ConnectionStatusBar>(
        find.byType(ConnectionStatusBar),
      );
      expect(bar.status.state, ConnectionState.offline);
      expect(find.textContaining('Disconnected'), findsWidgets);
    });
  });

  // -------------------------------------------------------------------------
  // AC-T23-2: host:port validation + test connection Toast
  // -------------------------------------------------------------------------

  group('SettingsPage (AC-T23-2: host:port + test connection)', () {
    testWidgets('invalid host:port shows error text on unfocus',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      await tester.enterText(find.byType(TextField).first, 'invalid');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      expect(find.textContaining('valid host:port'), findsOneWidget);
    });

    testWidgets('valid host:port does not show error on unfocus',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      await tester.enterText(find.byType(TextField).first, '192.168.1.10:8443');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      expect(find.textContaining('valid host:port'), findsNothing);
    });

    testWidgets('test connection success shows success Toast', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
          tester: _SuccessTester(),
        ),
      );

      await tester.enterText(find.byType(TextField).first, '192.168.1.10:8443');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Test connection'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Connection successful'), findsOneWidget);
    });

    testWidgets('test connection failure shows error Toast', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
          tester: _FailTester('Connection refused'),
        ),
      );

      await tester.enterText(find.byType(TextField).first, '192.168.1.10:8443');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Test connection'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Cannot connect'), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  // AC-T23-3: Fingerprint display + re-pair danger button + confirm dialog
  // -------------------------------------------------------------------------

  group('SettingsPage (AC-T23-3: fingerprint + re-pair)', () {
    testWidgets('displays fingerprint first 16 hex chars (8 bytes)',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      expect(find.text('a1b2c3d4 e5f6a7b8'), findsOneWidget);
    });

    testWidgets('shows not-paired message when fingerprint is null',
        (tester) async {
      final fp = _FakeFingerprintStore(null);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      expect(find.textContaining('Not paired'), findsOneWidget);
      expect(find.textContaining('Start pairing'), findsOneWidget);
    });

    testWidgets('re-pair button shows confirmation dialog', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      await tester.tap(find.textContaining('Re-pair'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Re-pair with hub'), findsOneWidget);
      expect(find.textContaining('Continue'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('confirming re-pair dialog calls onRePair', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();
      var rePaired = false;

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
        onRePair: () => rePaired = true,
      );

      await tester.tap(find.textContaining('Re-pair'));
      await tester.pumpAndSettle();

      // Confirm in dialog — the FilledButton labeled "Re-pair".
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(rePaired, isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // AC-T23-4: Fingerprint mismatch warning bar
  // -------------------------------------------------------------------------

  group('SettingsPage (AC-T23-4: fingerprint mismatch warning)', () {
    testWidgets('shows warning bar when fingerprint mismatch is detected',
        (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
          mismatch: true,
        ),
      );

      expect(find.byType(FingerprintWarningBar), findsOneWidget);
      expect(find.textContaining('fingerprint changed'), findsOneWidget);
    });

    testWidgets('hides warning bar when no mismatch', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
          mismatch: false,
        ),
      );

      expect(find.byType(FingerprintWarningBar), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // AC-T23-5: Autostart switch + theme 200ms transition
  // -------------------------------------------------------------------------

  group('SettingsPage (AC-T23-5: autostart + theme)', () {
    testWidgets('autostart switch toggles LaunchAgent', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      final switchFinder = find.byType(Switch);
      expect(switchFinder, findsOneWidget);
      expect(tester.widget<Switch>(switchFinder).value, isFalse);

      await tester.ensureVisible(switchFinder);
      await tester.pumpAndSettle();
      await tester.tap(switchFinder);
      // Extra pumps for the async toggle to complete.
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(switchFinder).value, isTrue);
      expect(autoStore.written, isNotEmpty);
    });

    testWidgets('theme radio cycles through system/light/dark', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      final element = tester.element(find.byType(SettingsPage));
      final container = ProviderScope.containerOf(element);

      expect(container.read(themeModeProvider), ThemeMode.system);

      final chips = find.byType(ChoiceChip);
      expect(chips, findsNWidgets(3));

      await tester.ensureVisible(chips.at(1));
      await tester.pumpAndSettle();

      await tester.tap(chips.at(1));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.light);

      await tester.tap(chips.at(2));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.dark);

      await tester.tap(chips.at(0));
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.system);
    });

    testWidgets('theme transition uses 200ms AnimatedTheme', (tester) async {
      final fp = _FakeFingerprintStore('a1b2c3d4e5f6a7b8' + '0' * 48);
      final autoStore = _FakeAutostartStore();

      await _pumpSettings(
        tester,
        _baseOverrides(
          status: const ConnectionStatus.offline(),
          fp: fp,
          autoStore: autoStore,
        ),
      );

      expect(find.byType(AnimatedTheme), findsWidgets);
      expect(kThemeTransitionDuration, const Duration(milliseconds: 200));
    });
  });
}

// ---------------------------------------------------------------------------
// Fake connection testers
// ---------------------------------------------------------------------------

class _SuccessTester implements ConnectionTester {
  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    return const ConnectionTestResult.success(latencyMs: 42);
  }
}

class _FailTester implements ConnectionTester {
  _FailTester(this.reason);
  final String reason;

  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    return ConnectionTestResult.failure(reason: reason);
  }
}
