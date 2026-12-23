// ShellPairingCard scheme-B restyle (2026-12): the rail card renders an icon
// header (server glyph + 中枢 title + caption + verify chip), the hub
// address line, then three key-value rows — trusted fingerprint (full 16
// hex, mono), hub version, terminal count. Every combined-sentence row of
// the old stack (「中枢版本 0.1.0」/「— 台终端」) is gone: labels and values
// split. The provider seams are overridden here — these tests pin the
// card's rendering contract, not the fetch chain.
//
// Layout gate: the card is pumped inside a 236px-wide box (the desktop rail
// width, QCopyShellDimens.railDesktopWidth). A RenderFlex overflow at that
// width surfaces as a test exception, so every assertion on takeException
// doubles as the 220px-fit gate (16-hex fingerprint must stay on one line).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/hub_info_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/shell/shell_pairing_card.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

AppLocalizations? capturedL10n;

/// The overflow gate below only means something with the REAL bundled font
/// metrics: the default widget-test font draws every glyph ~1em wide, under
/// which the 16-hex fingerprint overflows any rail-width row regardless of
/// production truth. Load the bundled MiSans + JetBrains Mono so the 220px
/// fit is measured with the fonts the desktop shell actually ships.
Future<void> _loadFont(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final asset in assets) {
    loader.addFont(rootBundle.load(asset));
  }
  await loader.load();
}

Widget _l10nHost({required Widget child}) {
  return MaterialApp(
    // The production shell theme: without it every Text falls back to the
    // Roboto family, which the test runner substitutes with a ~1em-per-glyph
    // test font and the layout gate below stops measuring production truth.
    // The bundled MiSans/JetBrains Mono loaded in setUpAll then carry REAL
    // metrics.
    theme: QCopyTheme.desktopLightTheme,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) {
        capturedL10n = AppLocalizations.of(context);
        return Scaffold(
          body: Center(
            // Desktop rail width — the card (220 after its own margins) must
            // fit every row without overflow.
            child: SizedBox(
              width: 236,
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _pumpCard(
  WidgetTester tester, {
  SyncSessionConfig? config,
  String? fingerprint,
  String? hubVersion,
}) async {
  final container = ProviderContainer(overrides: [
    if (config != null)
      loadedSessionConfigProvider.overrideWith((ref) => config),
    if (fingerprint != null)
      trustedFingerprint8Provider.overrideWith((ref) async => fingerprint),
    hubVersionProvider.overrideWith((ref) async => hubVersion),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: _l10nHost(child: const ShellPairingCard()),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(() async {
    await _loadFont('MiSans', [
      'assets/fonts/MiSans-Regular.ttf',
      'assets/fonts/MiSans-Medium.ttf',
      'assets/fonts/MiSans-Demibold.ttf',
    ]);
    await _loadFont('JetBrains Mono', [
      'assets/fonts/JetBrainsMono-Regular.ttf',
      'assets/fonts/JetBrainsMono-Medium.ttf',
    ]);
  });

  const pairedConfig = SyncSessionConfig(
      deviceId: 'device-1', host: '192.168.1.10', port: 9000);

  group('scheme D header band', () {
    testWidgets('paired: full-bleed accentSoft band carries Hub title + '
        'verified chip — no icon, no caption', (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.byKey(const Key('shell_pairing_card')), findsOneWidget);
      expect(find.byKey(const Key('shell_pairing_band')), findsOneWidget,
          reason: 'scheme D: the accentSoft header band is the title/data '
              'separator and bleeds to the card edges');
      expect(find.byIcon(Icons.dns), findsNothing,
          reason: 'scheme D: no server-glyph icon header (that was scheme B)');
      expect(find.text(capturedL10n!.shellPairingHub), findsOneWidget,
          reason: 'scheme D: 中枢 rides the band');
      expect(find.byType(Tooltip), findsNothing,
          reason: 'no Tooltip anywhere: the rail transiently rebuilds in '
              'Overlay-less trees (staged-strip path, 2026-12 Esc)');
      expect(find.text(capturedL10n!.shellPairingVerified), findsOneWidget,
          reason: 'the verify chip rides the band');
      expect(tester.takeException(), isNull);
    });

    testWidgets('paired: the hub address renders as its own full line',
        (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.text('192.168.1.10:9000'), findsOneWidget,
          reason: 'one hub line, the full host:port (B4 dedup contract)');
      expect(find.text('192.168.1.10'), findsNothing,
          reason: 'no second bare-host row (B4 dedup contract)');
    });

    testWidgets('mDNS-named hub: the qcopy- prefix is stripped and only the '
        'git-short-hash leading slice renders', (tester) async {
      await _pumpCard(
        tester,
        config: const SyncSessionConfig(
            deviceId: 'device-1',
            host: 'qcopy-f4fffff6e4a1f5c92',
            port: 9000),
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.text('f4fffff6'), findsOneWidget,
          reason: '2026-12 user feedback: the hub line shows the first 8 hex '
              'chars of the instance id, git-short-hash style');
      expect(find.text('qcopy-f4fffff6e4a1f5c92:9000'), findsNothing,
          reason: 'the raw instance name with its qcopy- prefix must not '
              'render verbatim');
      expect(find.textContaining('qcopy-'), findsNothing,
          reason: 'no stray qcopy- prefixed string anywhere on the card');
    });
  });

  group('scheme B key-value rows', () {
    testWidgets('fingerprint row: label left, leading 8-hex slice right; '
        'no truncation note, no Tooltip', (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.text(capturedL10n!.shellPairingFingerprintLabel),
          findsOneWidget,
          reason: 'scheme D: the kv row label is the short 信任指纹');
      expect(find.text('aabbccdd'), findsOneWidget,
          reason: 'the leading 8-hex slice renders as the row value '
              '(git-short-hash style, full value lives in settings)');
      expect(find.text('aabbccdd00112233'), findsNothing,
          reason: 'the full 16-hex anchor must NOT render on the rail card');
      expect(find.byType(Tooltip), findsNothing,
          reason: 'NO Tooltip: RawTooltip needs an Overlay ancestor, and the '
              'rail transiently rebuilds in Overlay-less trees (staged-strip '
              'path, 2026-12 Esc) — a tooltip here crashes the whole card');
      expect(tester.takeException(), isNull,
          reason: 'the kv row must fit the 220px rail card at every band '
              'without RenderFlex overflow');
    });

    testWidgets('version row: label + value', (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.text(capturedL10n!.shellPairingVersionLabel),
          findsOneWidget);
      expect(find.text('0.1.0'), findsOneWidget,
          reason: 'the version renders as the kv row value');
    });

    testWidgets('version unavailable: the value degrades to —',
        (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: null,
      );

      expect(find.text(capturedL10n!.shellPairingVersionLabel),
          findsOneWidget);
      expect(find.text('—'), findsWidgets,
          reason: 'no version answer → — placeholder value, no crash');
      expect(tester.takeException(), isNull);
    });

    testWidgets('terminals row: label + count value', (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.text(capturedL10n!.shellPairingTerminalsLabel),
          findsOneWidget,
          reason: 'scheme B: 终端 is the kv row label');
      expect(find.text(capturedL10n!.shellPairingTerminalCount('—')),
          findsOneWidget,
          reason: 'the count (— until the hub protocol reports it) is the '
              'kv row value');
    });

    testWidgets('the legacy combined-sentence rows are gone', (tester) async {
      await _pumpCard(
        tester,
        config: pairedConfig,
        fingerprint: 'aabbccdd00112233',
        hubVersion: '0.1.0',
      );

      expect(find.text('Hub version 0.1.0'), findsNothing,
          reason: 'scheme B: the legacy combined「中枢版本 0.1.0」sentence '
              '(en: Hub version 0.1.0) no longer renders — label and value '
              'split into a kv row, and the l10n key is deleted');
      expect(find.text('— terminal(s)'), findsNothing,
          reason: 'scheme B: the legacy combined「— 台终端」sentence '
              '(en: — terminal(s)) no longer renders; the key is deleted');
      expect(find.text(capturedL10n!.settingsFingerprintLabel),
          findsNothing,
          reason: 'scheme B: the full fingerprint sentence is tooltip-only, '
              'never a visible label');
    });
  });

  group('unpaired degradation', () {
    testWidgets('unpaired: card renders with placeholder values and the '
        'unverified chip', (tester) async {
      await _pumpCard(tester);

      expect(tester.takeException(), isNull);
      expect(find.text(capturedL10n!.shellPairingUnverified), findsOneWidget,
          reason: 'unpaired → the neutral 未校验 chip rides the band');
      expect(find.byKey(const Key('shell_pairing_band')), findsOneWidget,
          reason: 'the band shape is identical when unpaired '
              '(progressive degradation)');
      expect(find.text('—'), findsWidgets,
          reason: 'address / fingerprint / version / terminals all degrade '
              'to — without throwing');
    });
  });
}
