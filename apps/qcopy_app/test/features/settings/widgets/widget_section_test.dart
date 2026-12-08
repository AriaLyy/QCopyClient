// WidgetSection — the Android-only settings entry that pins the QCopy
// widgets onto the home screen via the system dialog (settings → 桌面小组件).
// Contract:
//   - renders one tile per widget (W1 最近列表 / W2 混合);
//   - tapping a tile asks the injected pinner for that widget's target;
//   - when the launcher doesn't support pinning (pinner answers false), the
//     section surfaces the manual-add guidance (SnackBar) instead of
//     silently doing nothing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/settings/widgets/widget_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/widget_pinner.dart';

class _RecordingPinner extends WidgetPinner {
  _RecordingPinner({this.answer = true});

  final bool answer;
  final targets = <WidgetPinTarget>[];

  @override
  Future<bool> pin(WidgetPinTarget target) async {
    targets.add(target);
    return answer;
  }
}

void main() {
  Future<void> pumpSection(WidgetTester tester, WidgetPinner pinner) async {
    await tester.pumpWidget(
      MaterialApp(
        // The zh copy is asserted verbatim below.
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListView(
            children: [WidgetSection(pinner: pinner)],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders one entry per widget with the system pin affordance',
      (tester) async {
    await pumpSection(tester, _RecordingPinner());

    expect(find.text('最近列表'), findsOneWidget);
    expect(find.text('混合'), findsOneWidget);
  });

  testWidgets('tapping the W1 row asks the pinner for the list target',
      (tester) async {
    final pinner = _RecordingPinner();
    await pumpSection(tester, pinner);

    await tester.tap(find.text('最近列表'));
    await tester.pump();

    expect(pinner.targets, [WidgetPinTarget.list]);
  });

  testWidgets('tapping the W2 row asks the pinner for the hybrid target',
      (tester) async {
    final pinner = _RecordingPinner();
    await pumpSection(tester, pinner);

    await tester.tap(find.text('混合'));
    await tester.pump();

    expect(pinner.targets, [WidgetPinTarget.hybrid]);
  });

  testWidgets('an unsupported launcher surfaces the manual-add guidance',
      (tester) async {
    await pumpSection(tester, _RecordingPinner(answer: false));

    await tester.tap(find.text('最近列表'));
    await tester.pump();

    expect(find.text('当前桌面不支持一键添加：请长按桌面空白处，在「小组件」里手动添加'),
        findsOneWidget);
  });

  testWidgets('a successful pin request shows no fallback guidance',
      (tester) async {
    await pumpSection(tester, _RecordingPinner(answer: true));

    await tester.tap(find.text('最近列表'));
    await tester.pump();

    expect(find.text('当前桌面不支持一键添加：请长按桌面空白处，在「小组件」里手动添加'),
        findsNothing);
  });
}
