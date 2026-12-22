// T-36 (UI design §6): widget tests for the mobile settings page — six
// groups with instant-apply semantics, driven through fake overrides of the
// connection probe, trust store, notification permission surface and session
// event stream.
//
// AC-T36-1 — hub group: host:port live validation (red border) + test
//            connection success/failure SnackBars via a fake ConnectionTester.
// AC-T36-5 — a fingerprintMismatch session event raises the top warning
//            banner whose re-pair entry reuses the danger-dialog policy.
library;

import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/core/di/hub_info_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/features/settings/widgets/about_section.dart'
    show kSettingsAppVersion;
import 'package:qcopy_app/features/settings/widgets/appearance_section.dart';
import 'package:qcopy_app/features/settings/widgets/language_section.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Channel-free connection probe double (AC-T36-1).
class _ScriptedTester implements ConnectionTester {
  _ScriptedTester(this.result);

  final ConnectionTestResult result;
  int calls = 0;

  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    calls++;
    return result;
  }
}

/// Channel-free notification double: construction of [AndroidNotifications]
/// is pure, so overriding the two permission methods gives the settings row
/// a host-VM-safe status surface (AC-T36-3).
class _FakeNotifications extends AndroidNotifications {
  _FakeNotifications({required this.status, this.afterRequest});

  NotificationPermissionStatus status;
  final NotificationPermissionStatus? afterRequest;
  int requests = 0;

  @override
  Future<NotificationPermissionStatus> permissionStatus() async => status;

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    requests++;
    if (afterRequest != null) status = afterRequest!;
    return status;
  }
}

/// In-memory secure-storage double shared by the trust-store seeding and the
/// container's secureStorageBackendProvider override.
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

/// In-memory clipboard double (same pattern as the pairing page tests).
void installFakeClipboard() {
  String? content;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    switch (call.method) {
      case 'Clipboard.setData':
        content = (call.arguments as Map?)?['text'] as String?;
        return null;
      case 'Clipboard.getData':
        return content == null ? null : <String, Object?>{'text': content};
      default:
        return null;
    }
  });
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

class _Harness extends ConsumerWidget {
  const _Harness({this.disableAnimations = false});

  final bool disableAnimations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: QCopyTheme.lightTheme,
      darkTheme: QCopyTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      locale: ref.watch(settingsLocaleProvider),
      routes: {
        Routes.pairingGuide: (_) =>
            const Scaffold(key: Key('pairing-route-target')),
      },
      home: disableAnimations
          ? MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: const SettingsPage(),
            )
          : const SettingsPage(),
    );
  }
}

/// Pumps the settings page inside a shell mirroring the app.dart wiring
/// (themeMode + locale watched from the providers the page mutates).
Future<ProviderContainer> _pumpSettings(
  WidgetTester tester, {
  ConnectionTester? connectionTester,
  _FakeNotifications? notifications,
  StreamController<SessionEvent>? events,
  String? fingerprint,
  String? hubAddress,
  String? hubVersion,
  bool disableAnimations = false,
}) async {
  final backend = _InMemoryBackend();
  if (fingerprint != null) {
    // Seed through the public API so the test stays key-agnostic.
    await SecureTrustStore(backend: backend)
        .fingerprintStore
        .setFingerprint(fingerprint);
  }
  if (hubAddress != null) {
    // Seed the persisted LAN GATEWAY address (contract v1.2.1 §6) the
    // settings draft pre-loads from.
    await SecureTrustStore(backend: backend).hubAddressStore.write(hubAddress);
  }

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
    if (connectionTester != null)
      connectionTesterProvider.overrideWithValue(connectionTester),
    if (notifications != null)
      mobileNotificationsProvider.overrideWithValue(notifications),
    if (events != null)
      sessionEventsProvider.overrideWith((ref) => events.stream),
    if (hubVersion != null)
      hubVersionProvider.overrideWith((ref) async => hubVersion),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: _Harness(disableAnimations: disableAnimations),
  ));
  await tester.pump();
  return container;
}

/// Scrolls a lazily-built ListView child into view before interacting.
/// (Sections below the fold are not built until scrolled to.) A negative
/// [delta] scrolls back up, for a row the list has already dropped.
Future<void> _show(
  WidgetTester tester,
  Finder finder, {
  double delta = 200,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    // The anchor chip row owns the first Scrollable in traversal order;
    // the list scroller is the first VERTICAL one.
    scrollable: find
        .byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)
        .first,
  );
  await tester.pumpAndSettle();
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(SettingsPage)))!;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

// ---------------------------------------------------------------------------
// AC-T36-1: hub group
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeClipboard();

  testWidgets('AC-T36-1 an invalid host:port raises the red-border error',
      (tester) async {
    await _pumpSettings(tester);
    final l10n = _l10n(tester);

    await tester.enterText(find.byType(TextField), 'not-a-host');
    await tester.pump();

    expect(find.text(l10n.settingsHostError), findsOneWidget);
  });

  testWidgets('AC-T36-1 the error clears once the input becomes valid',
      (tester) async {
    await _pumpSettings(tester);
    final l10n = _l10n(tester);

    await tester.enterText(find.byType(TextField), 'not-a-host');
    await tester.pump();
    expect(find.text(l10n.settingsHostError), findsOneWidget);

    await tester.enterText(find.byType(TextField), '192.168.1.10:8443');
    await tester.pump();

    expect(find.text(l10n.settingsHostError), findsNothing);
  });

  testWidgets('AC-T36-1 a successful probe shows the latency SnackBar',
      (tester) async {
    await _pumpSettings(
      tester,
      connectionTester: _ScriptedTester(
        const ConnectionTestResult.success(latencyMs: 42),
      ),
    );
    final l10n = _l10n(tester);

    await tester.enterText(find.byType(TextField), '192.168.1.10:8443');
    await tester.pump();
    await tester.tap(find.text(l10n.settingsTestConnection));
    await _settle(tester);

    expect(find.text(l10n.settingsTestSuccess(42)), findsOneWidget);
    // Let the SnackBar's auto-dismiss timer finish cleanly.
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('AC-T36-1 a failed probe shows the failure reason SnackBar',
      (tester) async {
    await _pumpSettings(
      tester,
      connectionTester: _ScriptedTester(
        const ConnectionTestResult.failure(reason: 'timeout'),
      ),
    );
    final l10n = _l10n(tester);

    await tester.enterText(find.byType(TextField), '192.168.1.10:8443');
    await tester.pump();
    await tester.tap(find.text(l10n.settingsTestConnection));
    await _settle(tester);

    expect(find.text(l10n.settingsTestFail('timeout')), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets(
      'AC-T36-1 the field pre-loads the persisted hub address and focus loss '
      'persists an edited one', (tester) async {
    final container =
        await _pumpSettings(tester, hubAddress: '192.168.1.10:9443');
    await tester.pumpAndSettle();

    // Pre-load (PRD §2 配置中枢地址): the draft echoes the persisted gateway.
    expect(find.widgetWithText(TextField, '192.168.1.10:9443'), findsOneWidget);

    // Edit, then drop focus (no save button — immediate effect on blur).
    await tester.enterText(find.byType(TextField), '10.0.0.5:8443');
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    expect(
      await container.read(secureTrustStoreProvider).hubAddressStore.read(),
      '10.0.0.5:8443',
      reason: 'a valid changed address persists on focus loss',
    );
  });

  // -------------------------------------------------------------------------
  // AC-T36-2: fingerprint & trust group
  // -------------------------------------------------------------------------

  testWidgets(
      'AC-T36-2 paired state echoes the first 8 bytes with a copy action and '
      'the re-pair entry', (tester) async {
    await _pumpSettings(tester,
        fingerprint: 'a1b2c3d4e5f6a7b8aabbccddeeff0011');
    final l10n = _l10n(tester);

    expect(find.text(l10n.settingsFingerprintLabel), findsOneWidget);
    expect(find.text('a1b2c3d4 e5f6a7b8'), findsOneWidget);
    expect(find.text(l10n.settingsRePair), findsOneWidget);
    expect(find.text(l10n.settingsFingerprintNone), findsNothing);
  });

  testWidgets('AC-T36-2 copy action puts the display string on the clipboard',
      (tester) async {
    await _pumpSettings(tester,
        fingerprint: 'a1b2c3d4e5f6a7b8aabbccddeeff0011');
    final l10n = _l10n(tester);

    final copyButton = find.byIcon(Icons.copy);
    await _show(tester, copyButton);
    await tester.tap(copyButton);
    await _settle(tester);

    final data = await Clipboard.getData('text/plain');
    expect(
      data?.text,
      'a1b2c3d4e5f6a7b8aabbccddeeff0011',
      reason: 'copy hands over the full value; the chip only previews 8 bytes',
    );
    expect(find.text(l10n.settingsFingerprintCopied), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets(
      'AC-T36-2 unpaired state shows the not-paired copy and start pairing',
      (tester) async {
    await _pumpSettings(tester);
    final l10n = _l10n(tester);

    expect(find.text(l10n.settingsFingerprintNone), findsOneWidget);
    expect(find.text(l10n.settingsStartPairing), findsOneWidget);
    expect(find.text(l10n.settingsRePair), findsNothing);
    expect(find.text('a1b2c3d4 e5f6a7b8'), findsNothing);
  });

  testWidgets(
      '2026-11-28 unpaired: 开始配对 navigates STRAIGHT to /pairing — the '
      'danger clear-trust dialog must not gate the entry', (tester) async {
    await _pumpSettings(tester);
    final l10n = _l10n(tester);

    final start = find.text(l10n.settingsStartPairing);
    await _show(tester, start);
    await tester.tap(start);
    await _settle(tester);

    // Direct entry: the pairing guide route, NOT the clear-trust dialog. An
    // unpaired device has nothing to clear — the danger dialog is the
    // re-pair policy and belongs to the PAIRED rows only.
    expect(find.text(l10n.settingsRePairConfirmTitle), findsNothing,
        reason: 'the unpaired entry must not run the re-pair danger policy');
    expect(find.byKey(const Key('pairing-route-target')), findsOneWidget,
        reason: 'one tap enters the pairing flow');
  });

  testWidgets('AC-T36-2 re-pair opens the danger dialog; cancel keeps the page',
      (tester) async {
    await _pumpSettings(tester,
        fingerprint: 'a1b2c3d4e5f6a7b8aabbccddeeff0011');
    final l10n = _l10n(tester);

    final repairRow = find.text(l10n.settingsRePair);
    await _show(tester, repairRow);
    await tester.tap(repairRow);
    await _settle(tester);

    expect(find.text(l10n.settingsRePairConfirmTitle), findsOneWidget);
    expect(find.text(l10n.settingsRePairConfirmBody), findsOneWidget);

    await tester.tap(find.text(l10n.settingsCancel));
    await _settle(tester);

    expect(find.text(l10n.settingsRePairConfirmTitle), findsNothing);
    expect(find.byKey(const Key('pairing-route-target')), findsNothing);
    // Trust untouched.
    expect(find.text('a1b2c3d4 e5f6a7b8'), findsOneWidget);
  });

  testWidgets(
      'AC-T36-2 confirming the dialog clears trust and navigates to /pairing',
      (tester) async {
    final container = await _pumpSettings(
      tester,
      fingerprint: 'a1b2c3d4e5f6a7b8aabbccddeeff0011',
    );
    final l10n = _l10n(tester);

    // First tap is unambiguous (no dialog yet); the dialog confirm shares
    // the label with the section button, so it is scoped by widget type.
    final repairRow = find.text(l10n.settingsRePair);
    await _show(tester, repairRow);
    await tester.tap(repairRow);
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching:
            find.widgetWithText(FilledButton, l10n.settingsRePairConfirmButton),
      ),
    );
    await _settle(tester);

    expect(find.byKey(const Key('pairing-route-target')), findsOneWidget);
    // Persisted trust is gone (repairPairing ran before the navigation).
    expect(
      await container.read(fingerprintStoreProvider).getFingerprint(),
      isNull,
    );
  });

  // -------------------------------------------------------------------------
  // AC-T36-3: notifications group
  // -------------------------------------------------------------------------

  testWidgets(
      'AC-T36-3 granted permission renders the enabled status without the '
      'enable action', (tester) async {
    await _pumpSettings(
      tester,
      notifications: _FakeNotifications(
        status: NotificationPermissionStatus.granted,
      ),
    );
    final l10n = _l10n(tester);

    await _show(tester, find.text(l10n.settingsNotificationsLabel));
    expect(find.text(l10n.settingsNotificationsLabel), findsOneWidget);
    expect(find.text(l10n.settingsNotificationsEnabled), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text(l10n.settingsNotificationsEnableAction), findsNothing);
    expect(find.text(l10n.settingsNotificationsDisabled), findsNothing);
  });

  testWidgets(
      'AC-T36-3 denied permission renders the warning status plus the enable '
      'action', (tester) async {
    await _pumpSettings(
      tester,
      notifications: _FakeNotifications(
        status: NotificationPermissionStatus.denied,
      ),
    );
    final l10n = _l10n(tester);

    await _show(tester, find.text(l10n.settingsNotificationsLabel));
    expect(find.text(l10n.settingsNotificationsDisabled), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text(l10n.settingsNotificationsEnableAction), findsOneWidget);
    expect(find.text(l10n.settingsNotificationsEnabled), findsNothing);
  });

  testWidgets(
      'AC-T36-3 the enable action re-requests the permission and refreshes '
      'the row', (tester) async {
    final notifications = _FakeNotifications(
      status: NotificationPermissionStatus.denied,
      afterRequest: NotificationPermissionStatus.granted,
    );
    await _pumpSettings(tester, notifications: notifications);
    final l10n = _l10n(tester);

    final enable = find.text(l10n.settingsNotificationsEnableAction);
    await _show(tester, enable);
    await tester.tap(enable);
    await _settle(tester);

    expect(notifications.requests, 1);
    expect(find.text(l10n.settingsNotificationsEnabled), findsOneWidget,
        reason: 'the status row must reflect the granted permission');
  });

  // -------------------------------------------------------------------------
  // AC-T36-4: appearance (theme) + language
  // -------------------------------------------------------------------------

  testWidgets(
      'AC-T36-4 theme segments flip themeMode instantly (system → light → '
      'dark → system)', (tester) async {
    final container = await _pumpSettings(tester);
    final l10n = _l10n(tester);

    // 液态玻璃 B: the DEFAULT is light now (the B-final reference is a
    // light aurora); the segment still flips every mode with no save step.
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(_selectedTheme(tester), ThemeMode.light);

    await _show(tester, _themeSegment(l10n.settingsThemeDark));
    await tester.tap(_themeSegment(l10n.settingsThemeDark));
    await tester.pump();
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(_selectedTheme(tester), ThemeMode.dark);

    await _show(tester, _themeSegment(l10n.settingsThemeSystem));
    await tester.tap(_themeSegment(l10n.settingsThemeSystem));
    await tester.pump();
    expect(container.read(themeModeProvider), ThemeMode.system);
    expect(_selectedTheme(tester), ThemeMode.system);

    await _show(tester, _themeSegment(l10n.settingsThemeLight));
    await tester.tap(_themeSegment(l10n.settingsThemeLight));
    await tester.pump();
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(_selectedTheme(tester), ThemeMode.light);
  });

  testWidgets(
      'AC-T36-4 the theme transition lasts 200ms and reaches the dark '
      'palette', (tester) async {
    await _pumpSettings(tester);

    // The fork's Material/Scaffold internals also build 200ms AnimatedTheme
    // layers — scope the finder to the page's own transition by its motion
    // token curve (QCopyMotion.easeInOut, AC-T36-4).
    final pageTheme = find.byWidgetPredicate(
      (w) =>
          w is AnimatedTheme &&
          w.duration == kThemeTransitionDuration &&
          w.curve == QCopyMotion.easeInOut,
    );
    expect(pageTheme, findsOneWidget);
    final animated = tester.widget<AnimatedTheme>(pageTheme);
    expect(animated.duration, kThemeTransitionDuration);
    expect(kThemeTransitionDuration, const Duration(milliseconds: 200));

    final l10n = _l10n(tester);
    await _show(tester, _themeSegment(l10n.settingsThemeDark));
    await tester.tap(_themeSegment(l10n.settingsThemeDark));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(SettingsPage)))
          .scaffoldBackgroundColor,
      QCopyColors.bgWindowDark,
      reason: 'after the transition the page renders the dark palette',
    );
  });

  testWidgets('AC-T36-4 reduce-motion snaps the theme transition',
      (tester) async {
    await _pumpSettings(tester, disableAnimations: true);

    // Same fork-internal AnimatedTheme layers: scope by the snapped zero
    // duration the page applies under reduce-motion.
    final pageTheme = find.byWidgetPredicate(
      (w) => w is AnimatedTheme && w.duration == Duration.zero,
    );
    expect(pageTheme, findsOneWidget);
    final animated = tester.widget<AnimatedTheme>(pageTheme);
    expect(animated.duration, Duration.zero);
  });

  testWidgets('AC-T36-4 language switch refreshes all UI copy instantly',
      (tester) async {
    final container = await _pumpSettings(tester);
    final l10n = _l10n(tester);

    // Default: no override → the test binding's en locale.
    expect(container.read(settingsLocaleProvider), isNull);
    expect(find.text(l10n.settingsHostLabel), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await _show(tester, _langSegment('简体中文'));
    await tester.tap(_langSegment('简体中文'));
    await tester.pumpAndSettle();

    expect(container.read(settingsLocaleProvider), const Locale('zh'));
    // While the language section is still on screen it re-localizes too, and
    // the segmented control renders the new pick as selected.
    expect(_selectedLang(tester), AppLanguageChoice.chinese);
    await _scrollTop(tester);
    expect(find.text('中枢地址'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget,
        reason: 'the whole UI (app bar included) re-localizes');

    await _show(tester, _langSegment('English'));
    await tester.tap(_langSegment('English'));
    await tester.pumpAndSettle();

    expect(container.read(settingsLocaleProvider), const Locale('en'));
    await _scrollTop(tester);
    expect(find.text('Hub address'), findsOneWidget);
  });

  // -------------------------------------------------------------------------
  // AC-T36-5: fingerprint-mismatch warning banner
  // -------------------------------------------------------------------------

  testWidgets(
    'AC-T36-5 with no mismatch event the page shows no warning banner',
    (tester) async {
      final events = StreamController<SessionEvent>.broadcast();
      addTearDown(events.close);
      await _pumpSettings(tester, events: events);
      final l10n = _l10n(tester);

      expect(find.text(l10n.settingsFingerprintWarning), findsNothing);
    },
  );

  testWidgets(
    'AC-T36-5 a fingerprintMismatch event raises the top warning banner with '
    'the re-pair entry',
    (tester) async {
      final events = StreamController<SessionEvent>.broadcast();
      addTearDown(events.close);
      await _pumpSettings(tester, events: events);
      final l10n = _l10n(tester);

      events.add(const SessionFingerprintMismatch());
      await tester.pumpAndSettle();

      expect(find.text(l10n.settingsFingerprintWarning), findsOneWidget);
      // Unpaired fingerprint section renders 开始配对, so the banner's
      // 重新配对 action is unambiguous.
      expect(find.text(l10n.settingsRePair), findsOneWidget);
      // "Top": the banner sits above the first section.
      expect(
        tester.getTopLeft(find.text(l10n.settingsFingerprintWarning)).dy,
        lessThan(tester.getTopLeft(find.byKey(
          const Key('connection_status_band'),
        )).dy),
        reason: 'the warning banner must lead the page',
      );
    },
  );

  testWidgets(
      'an invalid draft cannot fire a silent probe that recycles the '
      'previous verdict', (tester) async {
    final scripted = _ScriptedTester(
      const ConnectionTestResult.success(latencyMs: 42),
    );
    await _pumpSettings(tester, connectionTester: scripted);
    final l10n = _l10n(tester);

    await tester.enterText(find.byType(TextField), '192.168.1.10:8443');
    await tester.pump();
    await tester.tap(find.text(l10n.settingsTestConnection));
    await _settle(tester);
    expect(scripted.calls, 1);
    expect(find.text(l10n.settingsTestSuccess(42)), findsOneWidget);

    // A bad draft retires the stale verdict and blocks the row.
    await tester.enterText(find.byType(TextField), 'not-a-host');
    await tester.pump();
    expect(find.text(l10n.settingsTestSuccess(42)), findsNothing,
        reason: 'editing the address invalidates the previous probe');

    await tester.tap(find.text(l10n.settingsTestConnection));
    await _settle(tester);
    expect(scripted.calls, 1, reason: 'an invalid address never probes');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets(
      'the status card leads the page and degrades when the '
      'session is not wired', (tester) async {
    await _pumpSettings(tester);
    final l10n = _l10n(tester);

    // The band leads the merged section; without a stream override it
    // degrades to the offline word instead of throwing through the page.
    expect(find.byKey(const Key('connection_status_band')), findsOneWidget);
    expect(find.text(l10n.settingsBandOffline), findsOneWidget);
    // Above the address row, so the "am I connected" answer comes first.
    expect(
      tester.getTopLeft(find.byKey(const Key('connection_status_band'))).dy,
      lessThan(tester.getTopLeft(find.text(l10n.settingsHostLabel)).dy),
    );
  });

  testWidgets('every group renders exactly one card', (tester) async {
    // 2026-12 方案 B: capability forks key off defaultTargetPlatform — the
    // test binding defaults to android, so this walks the MOBILE world (the
    // desktop groups — startup/tray/shortcuts — are covered by T-4's tests).
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await _pumpSettings(tester);
      final l10n = _l10n(tester);

      // The merged section keeps one card per legacy group; a legacy group
      // wrapping ITSELF in a card again would repeat its own title. (The
      // anchor chips + section headers legitimately reuse the section
      // names — 关于 is asserted separately below.)
      // 2026-12 T-4: the legacy group headers are retired — the merged
      // sections draw ONE card and the rows carry their own labels. Walk the
      // surviving row labels instead (each must appear exactly once).
      for (final label in [
        l10n.settingsNotificationsLabel,
        l10n.settingsThemeLabel,
        l10n.settingsLanguageLabel,
      ]) {
        await _show(tester, find.text(label));
        expect(find.text(label), findsOneWidget,
            reason: 'doubled row label: $label');
      }
      // The list is eager now (SingleChildScrollView), so every legacy group
      // header is always in the tree — bring the last one to the top before
      // finishing, mirroring the pre-redesign walk.
      await _show(tester, find.text(l10n.settingsLanguageLabel),
          delta: -200);
      // 关于 matches three times by design: anchor chip + section header +
      // the AboutSection group header (see the structure test for the
      // section-level contract).
      expect(find.text(l10n.settingsAboutSection), findsWidgets);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('groups lay out without overflow from 360 to 1440 dp',
      (tester) async {
    for (final width in [360.0, 800.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpSettings(tester);

      // Walk the whole list in steps; every group builds at least once, so a
      // row that cannot fit the width fails here instead of in review.
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
      for (var offset = 0.0; offset <= 2000; offset += 200) {
        page.position.jumpTo(offset);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull,
            reason: 'overflow at ${width}dp near offset $offset');
      }
    }
  });

  testWidgets(
    'AC-T36-5 the banner re-pair entry reuses the danger-dialog policy',
    (tester) async {
      final events = StreamController<SessionEvent>.broadcast();
      addTearDown(events.close);
      await _pumpSettings(tester, events: events);
      final l10n = _l10n(tester);

      events.add(const SessionFingerprintMismatch());
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.settingsRePair));
      await _settle(tester);
      expect(find.text(l10n.settingsRePairConfirmTitle), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(
              FilledButton, l10n.settingsRePairConfirmButton),
        ),
      );
      await _settle(tester);

      expect(find.byKey(const Key('pairing-route-target')), findsOneWidget);
    },
  );

  // =========================================================================
  // 关于组: hub version row (设置页显示 hub 版本)
  // =========================================================================

  group('about section: hub version row', () {
    testWidgets(
        'the about group renders the hub version next to the app version',
        (tester) async {
      await _pumpSettings(tester, hubVersion: '9.9.9');
      final l10n = _l10n(tester);

      await _show(tester, find.text(l10n.settingsAboutSection).last);
      await _settle(tester);

      expect(find.text(l10n.settingsAboutHubTitle), findsOneWidget,
          reason: 'the hub row has its own title (「中枢」 is already the hub '
              'group header — reusing it would render the string twice)');
      expect(find.text(l10n.settingsAboutVersion('9.9.9')), findsOneWidget,
          reason: 'the hub version subtitle renders verbatim');
      expect(find.text(l10n.settingsAboutVersion(kSettingsAppVersion)),
          findsOneWidget,
          reason: 'the app version row stays');
    });

    testWidgets('no version answer (unpaired/offline): the row shows —',
        (tester) async {
      // No hubVersion override → the real provider against the kernel
      // placeholder status stream (offline) answers null and dials nothing.
      await _pumpSettings(tester);
      final l10n = _l10n(tester);

      await _show(tester, find.text(l10n.settingsAboutSection).last);
      await _settle(tester);

      expect(find.text(l10n.settingsAboutVersion('—')), findsOneWidget);
    });
  });
}

/// Theme segment label, scoped to the appearance section — the theme and
/// language groups share the "Follow system" copy, so a bare find.text(label)
/// is ambiguous once both are built.
Finder _themeSegment(String label) => find.descendant(
      of: find.byType(AppearanceSection),
      matching: find.text(label),
    );

/// The mode the segmented control renders as selected.
ThemeMode _selectedTheme(WidgetTester tester) => tester
    .widget<SegmentedButton<ThemeMode>>(
      find.descendant(
        of: find.byType(AppearanceSection),
        matching: find.byType(SegmentedButton<ThemeMode>),
      ),
    )
    .selected
    .first;

/// Language segment label, scoped to the language section (see [_themeSegment]).
Finder _langSegment(String label) => find.descendant(
      of: find.byType(LanguageSection),
      matching: find.text(label),
    );

/// The choice the language segmented control renders as selected.
AppLanguageChoice _selectedLang(WidgetTester tester) => tester
    .widget<SegmentedButton<AppLanguageChoice>>(
      find.descendant(
        of: find.byType(LanguageSection),
        matching: find.byType(SegmentedButton<AppLanguageChoice>),
      ),
    )
    .selected
    .first;

/// Jumps the page's scroll view back to the top (top assertions rely on the
/// first sections being built again).
Future<void> _scrollTop(WidgetTester tester) async {
  tester
      .state<ScrollableState>(
        find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first,
      )
      .position
      .jumpTo(0);
  await tester.pumpAndSettle();
}
