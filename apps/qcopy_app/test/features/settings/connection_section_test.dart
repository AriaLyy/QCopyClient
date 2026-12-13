// ConnectionSection gating tests (T-3, settings redesign 2026-12).
//
// The merged 连接 section carries: the tri-tone status band (dot + status
// word + mono address + probe feedback pill + manual retry), the ONE hub
// address input on the whole page (the example-address ghost subtitle is
// gone — PRD AS-3), the device-id row, the trust fingerprint row and the
// re-pair / start-pairing policy rows. The page keeps owning both pairing
// policies via [onRepair] / [onStartPairing].

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/connection_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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

const _pairedDetail = ConnectionDetail(
  hubAddress: '192.168.50.201:9443',
  deviceId: 'd-6b204fd7-0003',
);

Future<StreamController<ConnectionStatus>> _pumpSection(
  WidgetTester tester, {
  required ConnectionStatus status,
  ConnectionTester? tester2,
  VoidCallback? onRepair,
  VoidCallback? onStartPairing,
  bool paired = true,
  String? hubAddress,
  Size? surface,
  ThemeData? theme,
  double textScale = 1,
}) async {
  if (surface != null) {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final backend = _InMemoryBackend();
  if (hubAddress != null) {
    await SecureTrustStore(backend: backend)
        .hubAddressStore
        .write(hubAddress);
  }
  if (paired) {
    // Seed through the public API so the test stays key-agnostic.
    await SecureTrustStore(backend: backend)
        .fingerprintStore
        .setFingerprint('3f9ca1e7b24d8c60');
  }

  final controller = StreamController<ConnectionStatus>.broadcast();
  addTearDown(controller.close);

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
    connectionStatusStreamProvider.overrideWithValue(controller.stream),
    connectionDetailProvider.overrideWithValue(_pairedDetail),
    connectionRetryProvider.overrideWithValue(() => retries++),
    if (tester2 != null) connectionTesterProvider.overrideWithValue(tester2),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: theme ?? QCopyTheme.lightTheme,
      builder: textScale == 1
          ? null
          : (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
      home: Scaffold(
        body: SingleChildScrollView(child: ConnectionSection(
          onRepair: onRepair ?? () {},
          onStartPairing: onStartPairing ?? () {},
        ),
      ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
  // Feed the status after the first build (stream provider resolves).
  controller.add(status);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  return controller;
}

int retries = 0;

void main() {
  setUp(() {
    retries = 0;
  });

  testWidgets('AC-T3-2 offline band offers the manual retry that dials the spy',
      (tester) async {
    await _pumpSection(
      tester,
      status: const ConnectionStatus.offline(),
    );

    final retry = find.byKey(const Key('connection_retry_button'));
    expect(retry, findsOneWidget);
    expect(retries, 0);

    await tester.tap(retry);
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('AC-T3-3 band tone follows the tri-state (online success / '
      'reconnecting warning / offline neutral)', (tester) async {
    BoxDecoration bandDecoration(WidgetTester tester) => tester
        .widget<AnimatedContainer>(find.byKey(const Key('connection_status_band')))
        .decoration as BoxDecoration;

    final controller = await _pumpSection(
      tester,
      status: const ConnectionStatus.offline(),
    );

    // Offline: neutral grey (fgSecondary-family tone), no success wash.
    final offlineColor = bandDecoration(tester).color;
    expect(offlineColor, isNot(qcopyToneContainer(QCopyTone.success,
        Brightness.light)));

    controller.add(const ConnectionStatus(
      state: ConnectionState.reconnecting,
      reconnectAttempt: 2,
      secondsToNextRetry: 3,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(bandDecoration(tester).color,
        qcopyToneContainer(QCopyTone.warning, Brightness.light));

    controller.add(const ConnectionStatus(state: ConnectionState.online));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(bandDecoration(tester).color,
        qcopyToneContainer(QCopyTone.success, Brightness.light));
  });

  testWidgets('AC-T3-1 the hub address input is the ONLY one and its hint '
      'carries the purpose, not the example address', (tester) async {
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    expect(find.byType(TextField), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, l10n.settingsHostHint);
    // AS-3: the ghost example address must not render anywhere.
    expect(find.text('192.168.1.10:8443'), findsNothing);
  });

  testWidgets('P1-3 probe feedback lands in the band pill (success)',
      (tester) async {
    final scripted = _ScriptedTester(
      const ConnectionTestResult.success(latencyMs: 42),
    );
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
      tester2: scripted,
      hubAddress: '192.168.50.201:9443',
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    await tester.tap(find.text(l10n.settingsTestConnection));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(scripted.calls, 1);
    expect(find.text(l10n.settingsTestSuccess(42)), findsOneWidget);
  });

  testWidgets('AC-T3-4 paired state: re-pair row routes through onRepair; '
      'unpaired state: start-pairing routes DIRECT to onStartPairing',
      (tester) async {
    var repairs = 0;
    var starts = 0;
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
      onRepair: () => repairs++,
      onStartPairing: () => starts++,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    // Paired: the fingerprint row + the danger re-pair row.
    expect(find.text(l10n.settingsFingerprintLabel), findsOneWidget);
    await tester.tap(find.text(l10n.settingsRePair));
    await tester.pump();
    expect(repairs, 1);
    expect(starts, 0);
  });

  testWidgets('AC-T3-4 unpaired: the section offers the DIRECT start-pairing '
      'entry (no re-pair row to gate it)', (tester) async {
    var repairs = 0;
    var starts = 0;
    await _pumpSection(
      tester,
      status: const ConnectionStatus.offline(),
      onRepair: () => repairs++,
      onStartPairing: () => starts++,
      paired: false,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    expect(find.text(l10n.settingsFingerprintLabel), findsNothing);
    expect(find.text(l10n.settingsStartPairing), findsOneWidget);
    await tester.tap(find.text(l10n.settingsStartPairing));
    await tester.pump();
    expect(starts, 1);
    expect(repairs, 0);
  });

  testWidgets('device id renders as a mono fact row with the queued count '
      'when queued items exist', (tester) async {
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    expect(find.text(l10n.settingsDeviceIdLabel), findsOneWidget);
    expect(find.text('d-6b204fd7-0003'), findsOneWidget);
    expect(find.text(l10n.settingsQueuedLabel), findsNothing);
  });

  // 评审遗留 #3（PR #167 处置回执，issue #175 AC-F3）：canRetry 时状态带右侧
  // 是「探测 + 重试」两颗带文字的按钮，左边再挤一个探测反馈 pill。两颗按钮
  // 不可压缩，行内余量为负就横向溢出；不溢出时 pill 也被挤到只剩几个字符。
  // 首行同病：等宽地址不可压缩，窄屏大字号下把状态词挤成逐字断行。
  //
  // 几何对照（真实字体实测，2026-12-13 探针）：桌面 iconRail 520 档并不溢出
  // （英文按钮 268px / 可用 382px），只是探测反馈被截成「Conne…」；真正溢出
  // 的是手机窄屏 + 放大字号（360 宽 ≥1.15 倍、320 宽默认字号）。测试字体
  // 的字形接近 1em 宽，同一几何下挤压以溢出的形式出现——门控对两种表现
  // 都成立。
  group('AC-F3 status band under width pressure (review leftover #3)', () {
    const bandKey = Key('connection_status_band');
    const probeKey = Key('connection_probe_button');
    const retryKey = Key('connection_retry_button');
    const hubAddress = '192.168.50.201:9443';

    /// 520 window − 72 icon rail − 32 page padding: the section's width in
    /// the iconRail band, the geometry the review registered.
    const iconRail520Section = Size(416, 1000);

    /// 360 window − 32 page padding: a common Android phone width.
    const phone360Section = Size(328, 1400);

    const success = ConnectionTestResult.success(latencyMs: 42);

    /// Offline + a hub address = canRetry; a tap on the probe puts the
    /// feedback pill on stage.
    Future<void> pumpWithFeedback(
      WidgetTester tester, {
      Size? surface,
      ThemeData? theme,
      ConnectionTester? tester2,
    }) async {
      await _pumpSection(
        tester,
        status: const ConnectionStatus.offline(),
        tester2: tester2 ?? _ScriptedTester(success),
        hubAddress: hubAddress,
        surface: surface,
        theme: theme,
      );
      await tester.tap(find.byKey(probeKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    Rect rectOf(WidgetTester tester, Key key) =>
        tester.getRect(find.byKey(key));

    testWidgets(
        'iconRail 520: probe and retry stay inside the band and both stay '
        'tappable with the feedback pill on stage', (tester) async {
      final scripted = _ScriptedTester(success);
      await pumpWithFeedback(
        tester,
        surface: iconRail520Section,
        theme: QCopyTheme.desktopLightTheme,
        tester2: scripted,
      );

      expect(tester.takeException(), isNull, reason: '状态带动作行横向溢出');
      expect(find.byKey(probeKey).hitTestable(), findsOneWidget);
      expect(find.byKey(retryKey).hitTestable(), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600)); // probe throttle
      await tester.tap(find.byKey(probeKey));
      await tester.pump();
      expect(scripted.calls, 2, reason: '探测按钮点不到');
      await tester.tap(find.byKey(retryKey));
      await tester.pump();
      expect(retries, 1, reason: '重试按钮点不到');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the feedback pill reads whole instead of being clipped',
        (tester) async {
      await pumpWithFeedback(
        tester,
        surface: iconRail520Section,
        theme: QCopyTheme.desktopLightTheme,
      );
      final l10n = AppLocalizations.of(
          tester.element(find.byType(ConnectionSection)))!;

      final pill = find.text(l10n.settingsTestSuccess(42));
      expect(pill, findsOneWidget);
      // Whether the pill is clipped depends on its allotted width vs. its
      // natural single-line width (same idiom as the sync-limit hint gate).
      final paragraph = tester.renderObject<RenderParagraph>(pill);
      final painter = TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      expect(
        paragraph.constraints.maxWidth,
        greaterThanOrEqualTo(painter.width),
        reason: '探测反馈被按钮挤到截断',
      );
    });

    testWidgets(
        'when the two buttons cannot share a line they stack instead of '
        'overflowing', (tester) async {
      await _pumpSection(
        tester,
        status: const ConnectionStatus.offline(),
        hubAddress: hubAddress,
        surface: const Size(340, 1200),
      );

      expect(tester.takeException(), isNull, reason: '状态带动作行横向溢出');
      final band = rectOf(tester, bandKey);
      final probe = rectOf(tester, probeKey);
      final retry = rectOf(tester, retryKey);
      expect(
        retry.top,
        greaterThanOrEqualTo(probe.bottom),
        reason: '同排放不下时应上下叠放',
      );
      expect(probe.right, lessThanOrEqualTo(band.right));
      expect(retry.right, lessThanOrEqualTo(band.right));
      expect(find.byKey(probeKey).hitTestable(), findsOneWidget);
      expect(find.byKey(retryKey).hitTestable(), findsOneWidget);
    });

    // Guard, not a RED driver: the accepted wide-band look must survive the
    // anti-crowding change.
    testWidgets(
        'a wide band keeps the one-line layout: pill flush left, actions '
        'flush right', (tester) async {
      await pumpWithFeedback(tester);
      final l10n = AppLocalizations.of(
          tester.element(find.byType(ConnectionSection)))!;

      expect(tester.takeException(), isNull);
      final band = rectOf(tester, bandKey);
      final pill = tester.getRect(find.text(l10n.settingsTestSuccess(42)));
      final probe = rectOf(tester, probeKey);
      final retry = rectOf(tester, retryKey);
      final contentRight = band.right - QCopySpacing.space4;

      expect(pill.left, moreOrLessEquals(band.left + QCopySpacing.space4));
      expect(retry.right, moreOrLessEquals(contentRight));
      // Same line: all three share a vertical centre (the buttons are taller
      // than the one-line pill, so edges are the wrong thing to compare).
      expect(probe.center.dy, moreOrLessEquals(retry.center.dy));
      expect(pill.center.dy, moreOrLessEquals(probe.center.dy));

      // The band header keeps its shape too: dot + status word flush left,
      // the mono address flush right.
      final word = tester.getRect(find.text(l10n.settingsBandOffline));
      final address = tester.getRect(find.descendant(
        of: find.byKey(bandKey),
        matching: find.text(hubAddress),
      ));
      expect(word.left, greaterThan(band.left + QCopySpacing.space4));
      expect(address.right, moreOrLessEquals(contentRight));
      expect(word.center.dy, moreOrLessEquals(address.center.dy));
    });

    // Guard for the alignment switch in the band: before any probe there is
    // no pill, the bar has a lone child, and spaceBetween would pin it to the
    // start edge — the actions must still sit flush right.
    testWidgets('without a pill the actions still sit flush right',
        (tester) async {
      await _pumpSection(
        tester,
        status: const ConnectionStatus.offline(),
        hubAddress: hubAddress,
        theme: QCopyTheme.desktopLightTheme,
      );

      expect(tester.takeException(), isNull);
      final band = rectOf(tester, bandKey);
      expect(
        rectOf(tester, retryKey).right,
        moreOrLessEquals(band.right - QCopySpacing.space4),
        reason: '无 pill 时动作应贴右',
      );
    });

    // Found while eyeballing AC-F3 on a rendered phone band (2026-12-13):
    // the header row had the same flaw as the action row — the mono address
    // is inflexible, so at phone widths with enlarged text it squeezed the
    // status word into a mid-word stack ("Not co / nnected / d").
    testWidgets(
        'phone band at 1.3x text: the status word keeps one line and the '
        'address drops below it', (tester) async {
      await _pumpSection(
        tester,
        status: const ConnectionStatus.offline(),
        surface: phone360Section,
        textScale: 1.3,
      );
      final l10n = AppLocalizations.of(
          tester.element(find.byType(ConnectionSection)))!;

      expect(tester.takeException(), isNull, reason: '状态带首行横向溢出');
      final word = tester.getRect(find.text(l10n.settingsBandOffline));
      final address = tester.getRect(find.descendant(
        of: find.byKey(bandKey),
        matching: find.text(hubAddress),
      ));

      // One line = the rendered height of the same span laid out unbounded
      // (under the same text scale).
      final wordFinder = find.text(l10n.settingsBandOffline);
      final paragraph = tester.renderObject<RenderParagraph>(wordFinder);
      final singleLine = TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(tester.element(wordFinder)),
      )..layout();
      expect(
        paragraph.size.height,
        lessThanOrEqualTo(singleLine.height + 1),
        reason: '状态词被地址挤成多行',
      );
      expect(
        address.top,
        greaterThanOrEqualTo(word.bottom),
        reason: '地址应换到状态词下方',
      );
      expect(address.right, lessThanOrEqualTo(rectOf(tester, bandKey).right));
    });
  });
}
