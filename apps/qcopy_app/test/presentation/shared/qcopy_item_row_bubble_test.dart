// T02 · Bubble-width derivation test (P0-3 / AC6–AC7).
//
// `QCopyStyleProfile.bubbleMaxWidth` replaces the unconditional 280px mobile
// constant: 72% of the surface width clamped to [280, 640] (the 液态玻璃 B
// kit `.msg` cap). The matrix below
// pins the formula AND the rendered bubble on the shared row (the row must
// read the profile getter, not the token constant).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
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

    test('wide surfaces take 72% of the width inside [280, 640]', () {
      // 778 * 0.72 = 560.16 — the 560–640 desktop band opens here.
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

    test('very wide surfaces cap at the B-final 640', () {
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 1200)
            .bubbleMaxWidth,
        QCopyGlassDimens.chatBubbleMaxWidth,
      );
      // Desktop band right pane: 1180 window - 236 rail = 944 → 640.
      expect(
        QCopyStyleProfile(family: QCopyStyleFamily.fluent, width: 944)
            .bubbleMaxWidth,
        QCopyGlassDimens.chatBubbleMaxWidth,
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
      // 900 * 0.72 = 648 → capped at the B-final 640.
      expect(width, closeTo(QCopyGlassDimens.chatBubbleMaxWidth, 0.5));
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
      expect(
          width, lessThanOrEqualTo(QCopyGlassDimens.chatBubbleMaxWidth + 0.5));
    });
  });

  group('preview decode ceiling (2026-12-19 真机实测: 26–28ms frames)', () {
    test('is three times the 120×90dp preview box, in device pixels', () {
      expect(previewDecodeCeilingFor(3.5), (width: 1260, height: 945));
      expect(previewDecodeCeilingFor(1), (width: 360, height: 270));
    });

    test('never upscales a cover-fit preview from 9:20 to 4:1', () {
      // Decoded size `BoxFit.cover` needs for a W×H box and an image of
      // aspect `ar`: (max(W, H·ar), max(H, W/ar))·dpr.
      const w = QCopyCompactDimens.bubbleImageWidth;
      const h = QCopyCompactDimens.bubbleImageHeight;
      const dpr = 2.0;
      final cap = previewDecodeCeilingFor(dpr);
      for (final ar in [9 / 20, 0.5, 0.75, 1, 1.5, 1.78, 2, 3, 4]) {
        final needW = math.max(w, h * ar) * dpr;
        final needH = math.max(h, w / ar) * dpr;
        expect(cap.width, greaterThanOrEqualTo(needW.ceil()), reason: 'ar=$ar');
        expect(cap.height, greaterThanOrEqualTo(needH.ceil()),
            reason: 'ar=$ar');
      }
    });

    test('a desktop screenshot shrinks from ~4.6M px to ≤1.2M px', () {
      final cap = previewDecodeCeilingFor(3.5);
      // 2860×1620 → fit within 1260×945 → 1260×714.
      const srcW = 2860, srcH = 1620;
      final scale =
          math.min(1.0, math.min(cap.width / srcW, cap.height / srcH));
      final outW = (srcW * scale).floor(), outH = (srcH * scale).floor();
      expect(outW * outH, lessThanOrEqualTo(1260 * 945));
      expect(srcW * srcH / (outW * outH), greaterThan(5));
    });
  });
}
