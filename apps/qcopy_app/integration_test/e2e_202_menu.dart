// E2E (flutter drive, real Windows host) for issue #202.
//
// Boots the REAL app (paired config, live hub, real clipboard) and drives
// framework-level pointer events — no OS cursor or focus is touched:
//
//  1. The production WinPasteboardBackend.writeImage arm is exercised
//     against the REAL system clipboard (write, then read back).
//  2. A deterministic image fixture is planted through the app's own store
//     + preview cache under the CONSTANT hash `e2e-202-menu` — repeated
//     drive runs upsert the SAME history item instead of littering the
//     user's real history with one test image per run — then secondary-
//     tapped: the glass context menu must anchor at the cursor (the
//     nested-navigator offset bug) and carry 保存图片 / 复制图片.
//  3. 复制图片 → the image is back on the system clipboard + 已复制 snackbar.
//
// 保存图片 is asserted present but NOT tapped (it opens a native save dialog,
// which would park the drive session).
library;

import 'dart:typed_data';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/rendering.dart' show RenderBox;
import 'package:flutter/widgets.dart'
    show GestureDetector, Key, Navigator, Overlay;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show imagePreviewStoreProvider;
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show assistantNotifierProvider, myDeviceIdProvider;
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart'
    show localStoreProvider;
import 'package:qcopy_app/main.dart' as app;
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_menu.dart'
    show kGlassMenuEstimatedWidth;
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Pumps real frames for [d] — NEVER pumpAndSettle: the aurora breathes
/// forever and would time out (2026-12 shell lesson).
Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The clipboard-roundtrip payload. Pixels are seeded by time so each run's
/// written bytes differ, but this is NOT the fixture's identity — the
/// fixture item below uses the constant hash `e2e-202-menu` on purpose.
Uint8List _clipboardProbeImage() {
  final seed = DateTime.now().millisecondsSinceEpoch % 256;
  final image = img.Image(width: 160, height: 120);
  for (var y = 0; y < 120; y++) {
    for (var x = 0; x < 160; x++) {
      image.setPixelRgba(x, y, x * 255 ~/ 160, y * 255 ~/ 120, seed, 255);
    }
  }
  return img.encodePng(image);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'E2E #202: image bubble context menu anchors at the cursor and '
      'offers 保存图片 / 复制图片 (copy lands on the system clipboard)',
      (tester) async {
    await app.main(<String>[]);
    await _pumpFor(tester, const Duration(seconds: 8));

    final backend = const WinPasteboardBackend();

    // -- 1a. system-level proof: the FFI image-clipboard write ---------------
    // This is the user's REAL clipboard — snapshot what was there and put
    // it back when the test ends (评审 4878). Restoring must be ONE atomic
    // multi-format cycle (评审 4885): writeText/writeImage each empty the
    // clipboard first, so calling both in sequence loses the first write.
    // Nothing to restore → clear our leftovers with an empty write.
    final previousImage = backend.imageBytes;
    final previousText = backend.text;
    addTearDown(() {
      final restored =
          backend.writeSnapshot(text: previousText, png: previousImage);
      if (!restored) backend.writeText('');
    });
    final png = _clipboardProbeImage();
    expect(
      backend.writeImage(png),
      isTrue,
      reason: 'FFI writeImage lands CF_DIB + registered PNG',
    );
    expect(
      backend.imageBytes,
      isNotNull,
      reason: 'clipboard roundtrip reads the image back',
    );

    // -- 1b. deterministic UI fixture: plant THIS run's image through the
    // app's own store + preview cache, so the transcript gets an image
    // bubble of ours without racing the ingest pipeline (run-to-run flaky:
    // the watcher bump once never surfaced inside 45 s). The hash is
    // deliberately CONSTANT: repeated drive runs UPSERT the same history
    // item — idempotent, never grows one test image per run.
    const hash = 'e2e-202-menu';
    final now = DateTime.now().millisecondsSinceEpoch;
    final container = ProviderScope.containerOf(
        tester.element(find.byType(Navigator).first));
    final myDeviceId = container.read(myDeviceIdProvider);
    await container.read(imagePreviewStoreProvider).write(hash, png);
    await container.read(localStoreProvider).upsert(RecentItem(
          dedupHash: hash,
          type: ClipItemType.image,
          sourceDevice: myDeviceId,
          serverTs: now,
          clientTs: now,
        ));
    await container.read(assistantNotifierProvider.notifier).refresh();

    final myRow = find.byKey(const Key('dismiss_$hash'));
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 300));
      if (myRow.evaluate().isNotEmpty) break;
    }
    expect(myRow, findsOneWidget,
        reason: 'the planted image bubble rendered in the transcript');
    await _pumpFor(tester, const Duration(seconds: 1)); // layout settles

    // -- 2. secondary tap → cursor-anchored menu with the new actions --------
    // The Dismissible spans the transcript width; the hit-testable bubble
    // card is whatever width the picture renders at — find it by its
    // secondary-tap detector instead of assuming a width (评审 4914: a
    // small bubble would leave `right - 60` outside the card).
    final cardFinder = find.descendant(
      of: myRow,
      matching: find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onSecondaryTapUp != null,
      ),
    );
    expect(cardFinder, findsOneWidget,
        reason: 'the bubble card owns the secondary-tap handler of the row');
    final tapPoint = tester.getRect(cardFinder).center;

    final gesture =
        await tester.startGesture(tapPoint, buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 90));
    await gesture.up();
    await tester.pump();
    await _pumpFor(tester, const Duration(milliseconds: 500));

    final popup = find.byType(GlassPopup);
    expect(popup, findsOneWidget,
        reason:
            'secondary tap on the image bubble opens the glass menu '
            '(tap at $tapPoint)');

    // Placement contract: the cursor converts into the route overlay's LOCAL
    // space, then the same edge clamping as showGlassMenu — reusing the
    // module's exported estimated width and the LIVE style's item height
    // (评审 4873: no hand-mirrored magic numbers). The pre-fix bug (raw
    // window coords into a pane-offset overlay) would land the menu
    // ~(244, 40) away from the expectation — unmistakable.
    final overlayBox =
        Overlay.of(tester.element(popup)).context.findRenderObject()
            as RenderBox;
    final itemHeight = QCopyStyleProfile.of(tester.element(popup))
        .menuItemHeight;
    var expected = overlayBox.globalToLocal(tapPoint);
    final pane = overlayBox.size;
    if (expected.dx + kGlassMenuEstimatedWidth > pane.width - 8) {
      expected =
          Offset(pane.width - kGlassMenuEstimatedWidth - 8, expected.dy);
    }
    if (expected.dx < 8) expected = Offset(8, expected.dy);
    if (expected.dy + 2 * itemHeight + 16 > pane.height - 8) {
      expected = Offset(expected.dx, pane.height - 2 * itemHeight - 24);
    }
    if (expected.dy < 8) expected = Offset(expected.dx, 8);

    final menuTopLeft = tester.getTopLeft(popup); // GLOBAL space
    final expectedGlobal =
        overlayBox.localToGlobal(expected); // compare in one space
    final drift = (menuTopLeft - expectedGlobal).distance;
    expect(drift, lessThan(30),
        reason: 'menu anchored at the cursor (post-clamp): '
            'got $menuTopLeft, expected $expectedGlobal');

    expect(find.text('保存图片'), findsOneWidget);
    expect(find.text('复制图片'), findsOneWidget);
    // Pure image clips carry no 打开 / 下载 of their own.
    expect(find.text('打开'), findsNothing);
    expect(find.text('下载'), findsNothing);

    // -- 3. 复制图片 → the image is on the system clipboard -------------------
    await tester.tap(find.text('复制图片'));
    await _pumpFor(tester, const Duration(milliseconds: 800));

    expect(find.byType(GlassPopup), findsNothing, reason: 'menu dismissed');
    expect(backend.imageBytes, isNotNull,
        reason: 'copyImage wrote the picture to the system clipboard');
    expect(find.text('已复制'), findsOneWidget,
        reason: 'snackbar confirms the copy');
  });
}
