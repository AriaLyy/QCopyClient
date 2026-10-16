// TOTP digit-cell interaction regressions (the "极其难用" report):
// backspace on an empty cell must delete the previous digit and walk focus
// back; arrows navigate; a focused cell is selected so typing overwrites in
// place; a multi-digit paste spreads from the edited cell.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_host_input.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

Widget _harness() => ProviderScope(
      child: MaterialApp(
        theme: QCopyTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: StepHostInput()),
      ),
    );

String _totp(WidgetTester tester) {
  final ctx = tester.element(find.byType(StepHostInput));
  return ProviderScope.containerOf(ctx).read(pairingGuideNotifierProvider).totp;
}

/// The six digit cells are the TextFields after the address and code fields.
Finder _cell(int index) => find.byType(TextField).at(2 + index);

List<TextEditingController> _controllers(WidgetTester tester) {
  final fields =
      find.byType(TextField).evaluate().map((e) => e.widget as TextField);
  return fields.skip(2).map((f) => f.controller!).toList();
}

void main() {
  testWidgets('typing advances and a multi-digit paste spreads',
      (tester) async {
    await tester.pumpWidget(_harness());

    await tester.tap(find.byType(TextField).at(2));
    await tester.pumpAndSettle();
    await tester.enterText(_cell(0), '1');
    await tester.pump();
    expect(_totp(tester), '1');

    // Paste into cell 1: digits fill 1..5, focus lands on the last written.
    await tester.enterText(_cell(1), '23456');
    await tester.pump();
    expect(_totp(tester), '123456');
    final cells = _controllers(tester);
    expect(cells.map((c) => c.text).join(), '123456');
    expect(cells[5].value.selection.extentOffset >= 0, isTrue);
  });

  testWidgets('backspace on an empty focused cell deletes the previous digit',
      (tester) async {
    await tester.pumpWidget(_harness());

    await tester.enterText(_cell(0), '12');
    await tester.pump();
    expect(_totp(tester), '12');

    // Focus the empty cell 3; two backspaces walk the filled digits away.
    await tester.tap(find.byType(TextField).at(5));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(_totp(tester), '12'); // cell 2 was empty: focus moved only
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(_totp(tester), '1');
  });

  testWidgets('a focused filled cell is selected, so typing overwrites',
      (tester) async {
    await tester.pumpWidget(_harness());

    await tester.enterText(_cell(0), '7');
    await tester.pump();
    expect(_totp(tester), '7');

    await tester.tap(find.byType(TextField).at(2));
    await tester.pumpAndSettle();
    final ctrl = _controllers(tester).first;
    expect(ctrl.selection.baseOffset, 0);
    expect(ctrl.selection.extentOffset, 1);

    await tester.enterText(_cell(0), '9');
    await tester.pump();
    expect(_totp(tester), '9');
  });

  testWidgets('arrow keys move focus between cells', (tester) async {
    await tester.pumpWidget(_harness());

    await tester.enterText(_cell(0), '1');
    await tester.pump();
    // Typing advanced to cell 1; arrow-left returns to cell 0.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    final nodes = tester
        .widgetList<TextField>(find.byType(TextField))
        .skip(2)
        .map((f) => f.focusNode!);
    expect(nodes.toList()[0].hasFocus, isTrue);
  });
}
