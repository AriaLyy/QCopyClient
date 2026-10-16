// The history row's 56 px height is a fixed spec, so an enlarged system font
// must degrade the text instead of painting the yellow/black overflow stripes
// (the bug this locks out shipped twice: 1 px at ~1.2 scale, 10 px at ~1.5).
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/domain/usecases/text_clip_kind.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_list_tile.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

RecentItem _text(String payload) => RecentItem(
      dedupHash: 'h1',
      type: ClipItemType.text,
      payload: payload,
      serverTs: 1,
      clientTs: DateTime.now().millisecondsSinceEpoch - 240000,
      sourceApp: 'qcopy_app',
    );

Future<void> _pumpTile(
  WidgetTester tester,
  RecentItem item, {
  double scale = 1.0,
  VoidCallback? onTogglePin,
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
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          // Host the row the way production does: HistoryPopupPage scopes the
          // Fluent family and the row resolves its profile from that scope.
          body: QCopyStyleScope.fluent(
            child: SizedBox(
              width: 380,
              child: HistoryListTile(
                item: item,
                onSelect: () {},
                onTogglePin: onTogglePin ?? () {},
                onDelete: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.0, 1.5, 2.0, 3.0]) {
    testWidgets(
        'text scale $scale keeps the row at 56 px and overflows '
        'nothing', (tester) async {
      final reported = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) => reported.add('${details.exception}');
      addTearDown(() => FlutterError.onError = previous);

      await _pumpTile(tester, _text('Install system packages'), scale: scale);

      expect(reported, isEmpty, reason: 'overflow painted at scale $scale');
      expect(tester.getSize(find.byType(HistoryListTile)).height, 56);
    });
  }

  testWidgets(
      'the action slot is reserved, and a faded action cannot be '
      'clicked', (tester) async {
    var pins = 0;
    await _pumpTile(tester, _text('https://ccswitch.io/zh/'),
        onTogglePin: () => pins++);
    final before = tester.getTopLeft(find.text('https://ccswitch.io/zh/'));

    // The pin button is on screen but transparent — its slot must not answer
    // taps, or an empty-looking row would pin itself.
    await tester.tap(find.byTooltip('Pin'), warnIfMissed: false);
    await tester.pump();
    expect(pins, 0);

    final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: Offset.zero);
    addTearDown(pointer.removePointer);
    await pointer.moveTo(tester.getCenter(find.byType(HistoryListTile)));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('https://ccswitch.io/zh/')), before,
        reason: 'the text column must not move when the actions appear');
    await tester.tap(find.byTooltip('Pin'));
    await tester.pump();
    expect(pins, 1);
  });

  test('text clips classify by content, not by being text', () {
    expect(classifyTextClip('https://example.com/a'), TextClipKind.url);
    expect(classifyTextClip('D:\\WeokSpace\\QCopy\\.\\scripts\\dev.cmd'),
        TextClipKind.path);
    expect(classifyTextClip('/etc/hosts'), TextClipKind.path);
    expect(classifyTextClip('const x = 1;'), TextClipKind.code);
    expect(classifyTextClip('wifi password is hunter2'), TextClipKind.plain);
    // Multi-line clips classify on their first line only.
    expect(classifyTextClip('https://a.b\nAuthorization: token'),
        TextClipKind.url);
  });
}
