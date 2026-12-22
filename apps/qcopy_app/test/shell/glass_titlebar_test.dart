import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/shell/glass_titlebar.dart';
import 'package:qcopy_app/core/shell/window_control.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

class _RecordingControl implements WindowControl {
  _RecordingControl([this._maximizedInitial = false]);

  final bool _maximizedInitial;
  final ValueNotifier<bool> _maximized = ValueNotifier<bool>(false);
  final List<String> calls = [];

  @override
  ValueListenable<bool> get maximized => _maximized;

  @override
  Future<void> minimize() async => calls.add('minimize');

  @override
  Future<void> toggleMaximize() async => calls.add('toggleMaximize');

  @override
  Future<void> close() async => calls.add('close');
}

Future<void> _pump(
  WidgetTester tester,
  WindowControl control, {
  String title = '聊天',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: GlassTitleBar(title: title, controller: control),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders the title and the three window buttons', (tester) async {
    // bySemanticsLabel probes need the semantics tree built; the handle must
    // be disposed INSIDE the body — the framework verifies disposal before
    // tearDown callbacks run.
    final semantics = tester.ensureSemantics();
    final control = _RecordingControl();
    await _pump(tester, control);

    expect(find.text('聊天'), findsOneWidget);
    expect(find.bySemanticsLabel('最小化'), findsOneWidget);
    expect(find.bySemanticsLabel('最大化'), findsOneWidget);
    expect(find.bySemanticsLabel('关闭'), findsOneWidget);
    expect(control.calls, isEmpty, reason: 'no window calls at rest');
    semantics.dispose();
  });

  testWidgets('buttons drive the window control', (tester) async {
    final control = _RecordingControl();
    await _pump(tester, control);

    await tester.tap(find.byKey(const Key('titlebar_min')));
    // The DragToMoveArea's onDoubleTap recognizer holds the arena for the
    // double-tap timeout — pump past it so the single tap resolves.
    await tester.pump(const Duration(milliseconds: 350));
    expect(control.calls, ['minimize']);

    await tester.tap(find.byKey(const Key('titlebar_max')));
    // The DragToMoveArea's onDoubleTap recognizer holds the arena for the
    // double-tap timeout — pump past it so the single tap resolves.
    await tester.pump(const Duration(milliseconds: 350));
    expect(control.calls.last, 'toggleMaximize');

    await tester.tap(find.byKey(const Key('titlebar_close')));
    // The DragToMoveArea's onDoubleTap recognizer holds the arena for the
    // double-tap timeout — pump past it so the single tap resolves.
    await tester.pump(const Duration(milliseconds: 350));
    expect(control.calls.last, 'close');
  });

  testWidgets('maximized state swaps the 最大化 button affordance',
      (tester) async {
    final control = _RecordingControl(true);
    control._maximized.value = true;
    await _pump(tester, control);
    // The restore affordance shows while maximized.
    expect(find.bySemanticsLabel('还原'), findsOneWidget);
    expect(find.bySemanticsLabel('最大化'), findsNothing);
  });

  testWidgets('buttons stay tappable inside the drag handle area',
      (tester) async {
    final control = _RecordingControl();
    await _pump(tester, control);
    await tester.tap(find.byKey(const Key('titlebar_min')));
    // The DragToMoveArea's onDoubleTap recognizer holds the arena for the
    // double-tap timeout — pump past it so the single tap resolves.
    await tester.pump(const Duration(milliseconds: 350));
    expect(control.calls, ['minimize']);
  });
}
