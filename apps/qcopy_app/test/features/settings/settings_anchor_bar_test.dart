// SettingsAnchorBar gating tests (T-1, settings redesign 2026-12).
//
// The anchor bar is the sticky section navigator of the redesigned settings
// page: one pill chip per section (icon + label), the selected chip wears the
// accentSoft/brand pair, the connection chip carries the tri-state status
// dot, and the narrow band collapses to icon-only chips with tooltips.
// Token contract: anchorChipHeight / accentSoft / brand / borderSubtle — no
// bare values.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/widgets/settings_anchor_bar.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

const _sections = [
  SettingsAnchorSection(
    label: '连接',
    icon: Icons.sync_outlined,
    statusColor: QCopyColors.statusOnlineLight,
  ),
  SettingsAnchorSection(label: '偏好', icon: Icons.tune_outlined),
  SettingsAnchorSection(label: '桌面', icon: Icons.desktop_windows_outlined),
  SettingsAnchorSection(label: '关于', icon: Icons.info_outline),
];

Widget _host({
  required int currentIndex,
  required ValueChanged<int> onTap,
  bool iconOnly = false,
  List<SettingsAnchorSection> sections = _sections,
}) {
  return MaterialApp(
    theme: QCopyTheme.lightTheme,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SettingsAnchorBar(
        sections: sections,
        currentIndex: currentIndex,
        onTap: onTap,
        iconOnly: iconOnly,
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(child);
  await tester.pump();
}

void main() {
  testWidgets('renders one pill chip per section with icon and label',
      (tester) async {
    await _pump(tester, _host(currentIndex: 0, onTap: (_) {}));

    expect(find.byType(SettingsAnchorChip), findsNWidgets(4));
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('偏好'), findsOneWidget);
    expect(find.text('桌面'), findsOneWidget);
    expect(find.text('关于'), findsOneWidget);
    expect(find.byIcon(Icons.sync_outlined), findsOneWidget);
    expect(find.byIcon(Icons.desktop_windows_outlined), findsOneWidget);
  });

  testWidgets('tapping a chip reports its index', (tester) async {
    var tapped = -1;
    await _pump(tester, _host(currentIndex: 0, onTap: (i) => tapped = i));

    await tester.tap(find.text('桌面'));
    await tester.pump();

    expect(tapped, 2);
  });

  testWidgets('selected chip wears accentSoft background and brand foreground',
      (tester) async {
    await _pump(tester, _host(currentIndex: 1, onTap: (_) {}));

    final surface = tester.widget<Container>(
      find.byKey(const Key('anchor_chip_surface')).at(1),
    );
    final decoration = surface.decoration as BoxDecoration;
    expect(decoration.color, QCopyColors.accentSoftLight);

    final label = tester.widget<Text>(find.text('偏好'));
    expect(label.style?.color, QCopyColors.brandLight);
  });

  testWidgets('unselected chips stay neutral (no accent wash background)',
      (tester) async {
    await _pump(tester, _host(currentIndex: 1, onTap: (_) {}));

    final label = tester.widget<Text>(find.text('连接'));
    expect(label.style?.color, isNot(QCopyColors.brandLight));
    final surface = tester.widget<Container>(
      find.byKey(const Key('anchor_chip_surface')).first,
    );
    final decoration = surface.decoration as BoxDecoration;
    expect(decoration.color, isNot(QCopyColors.accentSoftLight));
  });

  testWidgets('connection chip renders the tri-state status dot',
      (tester) async {
    await _pump(tester, _host(currentIndex: 0, onTap: (_) {}));

    final dot = tester.widget<Container>(
      find.byKey(const Key('anchor_status_dot')),
    );
    final decoration = dot.decoration as BoxDecoration;
    expect(decoration.color, QCopyColors.statusOnlineLight);
    expect(decoration.shape, BoxShape.circle);
  });

  testWidgets('iconOnly band hides labels and exposes tooltips', (tester) async {
    await _pump(tester, _host(currentIndex: 0, onTap: (_) {}, iconOnly: true));

    expect(find.byType(SettingsAnchorChip), findsNWidgets(4));
    expect(find.text('连接'), findsNothing);
    expect(find.text('偏好'), findsNothing);
    // Tooltip carries the full label for the icon-only narrow band.
    expect(find.byType(Tooltip), findsNWidgets(4));
  });

  testWidgets('chips are buttons with selected semantics (a11y)',
      (tester) async {
    await _pump(tester, _host(currentIndex: 2, onTap: (_) {}));

    // Every chip reads as a button; exactly the current one reads selected.
    final buttonFlags = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.button == true)
        .toList();
    expect(buttonFlags, hasLength(4));

    final selectedFlags = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.selected == true)
        .toList();
    expect(selectedFlags, hasLength(1));
  });

  testWidgets('empty section list renders an empty bar without crashing',
      (tester) async {
    await _pump(
      tester,
      _host(currentIndex: 0, onTap: (_) {}, sections: const []),
    );

    expect(find.byType(SettingsAnchorChip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bar keeps the token chip height and hairline bottom border',
      (tester) async {
    await _pump(tester, _host(currentIndex: 0, onTap: (_) {}));

    final bar = tester.widget<Container>(
      find.byKey(const Key('settings_anchor_bar')),
    );
    final decoration = bar.decoration as BoxDecoration;
    expect(
      decoration.border?.bottom.color,
      QCopyColors.borderSubtleLight,
    );
    final chip = tester.widget<SettingsAnchorChip>(
      find.byType(SettingsAnchorChip).first,
    );
    expect(
      chip.constraints?.minHeight,
      QCopySettingsDimens.anchorChipHeight,
    );
  });

  testWidgets('long labels scroll horizontally instead of overflowing',
      (tester) async {
    const wide = [
      SettingsAnchorSection(
          label: '连接状态与中枢与信任配置分区', icon: Icons.sync_outlined),
      SettingsAnchorSection(label: '偏好设置分区条目', icon: Icons.tune_outlined),
      SettingsAnchorSection(label: '桌面专属设置分区', icon: Icons.desktop_windows_outlined),
      SettingsAnchorSection(label: '关于本应用', icon: Icons.info_outline),
    ];
    await _pump(
      tester,
      _host(currentIndex: 0, onTap: (_) {}, sections: wide),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
  });
}
