/// Assistant filter dropdown: single-select menu opened by the AppBar
/// filter icon — the active type carries a checkmark, the anchor reads
/// selected while a non-all filter is active, and a pick closes the menu.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_filter_dropdown.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The app's localization delegates — the menu reads its labels from ARB.
const List<LocalizationsDelegate<dynamic>> _delegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  Future<void> pumpDropdown(
    WidgetTester tester, {
    AssistantFilter filter = AssistantFilter.all,
    ValueChanged<AssistantFilter>? onSelected,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(480, 400);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _delegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(
            actions: [
              AssistantFilterDropdown(
                filter: filter,
                onSelected: onSelected ?? (_) {},
              ),
            ],
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the menu lists the four filters with the active one '
      'checked', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDropdown(tester);

    // Closed until the anchor opens it.
    expect(find.text('All'), findsNothing);

    await tester.tap(find.byKey(const Key('assistant_filter_toggle')));
    await tester.pumpAndSettle();

    for (final label in ['All', 'Text', 'Images', 'Files']) {
      expect(find.text(label), findsOneWidget);
    }
    final all = tester.getSemantics(find.bySemanticsLabel('All'));
    expect(all.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(all.hasFlag(SemanticsFlag.isSelected), isTrue);

    final files = tester.getSemantics(find.bySemanticsLabel('Files'));
    expect(files.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(files.hasFlag(SemanticsFlag.isSelected), isFalse);
    handle.dispose();
  });

  testWidgets('picking an option reports it and closes the menu',
      (tester) async {
    AssistantFilter? picked;
    await pumpDropdown(tester, onSelected: (value) => picked = value);

    await tester.tap(find.byKey(const Key('assistant_filter_toggle')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Images'));
    await tester.pumpAndSettle();

    expect(picked, AssistantFilter.image);
    expect(find.text('Images'), findsNothing);
  });

  testWidgets('the anchor reads selected while a non-all filter is active',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDropdown(tester, filter: AssistantFilter.image);

    final anchor = tester.getSemantics(find.bySemanticsLabel('Filter'));
    expect(anchor.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(anchor.hasFlag(SemanticsFlag.isSelected), isTrue);
    handle.dispose();
  });
}
