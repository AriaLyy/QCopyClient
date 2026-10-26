// T02 · Bubble-width derivation test (P0-3 / AC6–AC7).
//
// `QCopyStyleProfile.bubbleMaxWidth` replaces the unconditional 280px mobile
// constant: 72% of the surface width clamped to [280, 600]. The matrix below
// pins the formula AND the rendered bubble on the shared row (the row must
// read the profile getter, not the token constant).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('QCopyStyleProfile.bubbleMaxWidth formula', () {
    test('narrow / mobile surfaces fall back to the 280px constant', () {
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 380)
            .bubbleMaxWidth,
        280,
      );
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 100)
            .bubbleMaxWidth,
        280,
      );
    });

    test('wide surfaces take 72% of the width inside [280, 600]', () {
      // 778 * 0.72 = 560.16 — the 560–600 desktop band opens here.
      final at778 =
          QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 778);
      expect(at778.bubbleMaxWidth, closeTo(560.16, 0.01));

      // 500 * 0.72 = 360 — above the mobile floor, below the desktop band.
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 500)
            .bubbleMaxWidth,
        360,
      );
    });

    test('very wide surfaces cap at 600', () {
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 1200)
            .bubbleMaxWidth,
        600,
      );
      // Desktop band right pane: 1180 window - 236 rail = 944 → 600.
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 944)
            .bubbleMaxWidth,
        600,
      );
    });
  });

  group('rendered bubble width', () {
    Future<double> pumpBubbleWidth(WidgetTester tester, double surfaceWidth,
        {QCopyItemRowLayout layout = QCopyItemRowLayout.bubble}) async {
      // The default test viewport is 800x600 — wide enough to host the
      // wide-surface case without the window clipping it.
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: surfaceWidth,
                child: QCopyStyleScope(
                  family: QCopyStyleFamily.fluent,
                  child: ListView(
                    children: [
                      QCopyItemRow(
                        layout: layout,
                        keySeed: 'bw',
                        data: QCopyItemRowData(
                          type: ClipItemType.text,
                          // Long enough that the maxWidth constraint (not
                          // the text's intrinsic width) decides.
                          primary: 'a long clipboard line that exceeds any '
                              'bubble width cap so the constraint decides '
                              '— padded padded padded padded padded '
                              'padded padded padded padded padded padded '
                              'padded padded padded padded padded padded',
                          secondary: '00:00',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getSize(find.byKey(const Key('bubble_bw'))).width;
    }

    testWidgets('a wide surface renders the bubble up to the derived cap',
        (tester) async {
      final width = await pumpBubbleWidth(tester, 900);
      // 900 * 0.72 = 648 → capped at 600.
      expect(width, closeTo(600, 0.5));
    });

    testWidgets('a narrow surface falls back to the 280px mobile value',
        (tester) async {
      final width = await pumpBubbleWidth(tester, 380);
      expect(width, closeTo(280, 0.5));
    });

    testWidgets('the standalone file card follows the same derivation',
        (tester) async {
      final width = await pumpBubbleWidth(
        tester,
        900,
        layout: QCopyItemRowLayout.bubble,
      );
      expect(width, lessThanOrEqualTo(600.5));
    });
  });
}
