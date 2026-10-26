// 全屏图片查看器（2026-10）：聊天点图直接全屏看——左右翻页切换本会话的
// 图片，双指缩放交给 photo_view（它的识别器会和宿主 PageView 的拖拽互相让位；
// 框架的 InteractiveViewer 做不到，见 _ZoomableImage），没拉到字节的页面给
// 文件名 + 下载。组件不认识 Riverpod：loader / onDownload 由测试直接注入。
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_view/photo_view.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// A real 40x80 PNG, deliberately portrait: a square test picture fits the
/// phone viewport on both axes, so it cannot see a collapsed height.
final Uint8List _png = img.encodePng(img.Image(width: 40, height: 80));

ImageViewerEntry _entry(String hash, String name) => ImageViewerEntry(
      item: RecentItem(
        dedupHash: hash,
        type: ClipItemType.image,
        payload: name,
        serverTs: hash.hashCode & 0xFFFF,
        clientTs: 1,
        sourceDevice: 'win-pc',
      ),
      caption: name,
    );

const List<LocalizationsDelegate<Object>> _delegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

/// Two async hops have to clear before a picture is on screen: the loader
/// future (whose rebuild is what mounts the PhotoView at all) and photo_view's
/// own image decode — and each needs real event-loop time, so a single
/// [WidgetTester.runAsync] pass only gets the first. Until both land the page
/// sits on photo_view's loading spinner, whose indeterminate ticker defeats
/// pumpAndSettle.
Future<void> _drain(WidgetTester tester) async {
  for (var round = 0; round < 4; round++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _pumpViewer(
  WidgetTester tester, {
  required List<ImageViewerEntry> entries,
  required Future<List<int>?> Function(RecentItem) loader,
  Future<void> Function(RecentItem)? onDownload,
  int initialIndex = 0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: _delegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ImageViewerPage(
        entries: entries,
        loader: loader,
        onDownload: onDownload ?? (_) async {},
        initialIndex: initialIndex,
      ),
    ),
  );
  await _drain(tester);
}

/// Spreads two fingers apart across [center] and lets go.
Future<void> _pinch(WidgetTester tester, Offset center) async {
  final left = await tester.startGesture(center.translate(-40, 0));
  final right = await tester.startGesture(center.translate(40, 0));
  await left.moveBy(const Offset(-60, 0));
  await right.moveBy(const Offset(60, 0));
  await tester.pump();
  await left.up();
  await right.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the tapped picture with a counter', (tester) async {
    await _pumpViewer(
      tester,
      entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
      loader: (_) async => _png,
      initialIndex: 1,
    );

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byType(PhotoView), findsOneWidget);
  });

  testWidgets('horizontal swipe moves to the neighbour picture',
      (tester) async {
    await _pumpViewer(
      tester,
      entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
      loader: (_) async => _png,
    );
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1200);
    // Paging mounts the neighbour's PhotoView, so it needs its own decode pass
    // before anything settles again.
    await _drain(tester);

    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('the close button hands control back', (tester) async {
    var popped = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _delegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              await showImageViewer(
                context,
                entries: [_entry('a', 'one.png')],
                loader: (_) async => _png,
                onDownload: (_) async {},
              );
              popped = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _drain(tester);
    expect(find.byType(ImageViewerPage), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(find.byType(ImageViewerPage), findsNothing);
  });

  testWidgets('a picture without bytes shows its name and a download',
      (tester) async {
    final pulled = <String>[];
    await _pumpViewer(
      tester,
      entries: [_entry('a', 'one.png')],
      loader: (_) async => null,
      onDownload: (item) async => pulled.add(item.dedupHash),
    );

    expect(find.text('one.png'), findsOneWidget);
    expect(find.byType(PhotoView), findsNothing);

    expect(find.text('Download'), findsOneWidget);
    await tester.tap(find.text('Download'), warnIfMissed: true);
    await tester.pump();
    await tester.pump();

    expect(pulled, ['a'], reason: 'onDownload fired');
  });

  // The 2026-10-19 device failure: the gallery Stack sized itself to its only
  // non-positioned child (the 48px chrome row), so the viewport came out 48
  // tall — the picture rendered as a stamp and neither swipe nor pinch ever
  // reached it. The 800x600 default surface cannot see this bug (horizontal
  // paging works in a 48px-tall viewport too).
  group('at phone size', () {
    const Size phone = Size(1174, 2556);
    const double dpr = 2.855;
    const double width = 411.2;
    const double height = 895.3;

    void usePhoneSurface(WidgetTester tester) {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('the picture fills the viewport', (tester) async {
      usePhoneSurface(tester);
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
      );

      final pageView = tester.getRect(find.byType(PageView));
      expect(pageView.width, closeTo(width, 1));
      expect(pageView.height, closeTo(height, 1));

      // The 40x80 picture contained into 411x895 is width-bound: full width,
      // 8x its own height, letterboxed vertically. A collapsed viewport would
      // render it as a stamp instead.
      final image = tester.getRect(find.byType(Image).first);
      expect(image.width, closeTo(width, 1));
      expect(image.height, closeTo(width * 2, 2));
      expect(image.height, lessThan(pageView.height));
    });

    testWidgets('horizontal swipe pages to the neighbour picture',
        (tester) async {
      usePhoneSurface(tester);
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
      );

      await tester.fling(find.byType(PageView), const Offset(-200, 0), 1200);
      await _drain(tester);

      expect(find.text('2 / 2'), findsOneWidget);
    });

    testWidgets('two fingers enlarge the picture', (tester) async {
      usePhoneSurface(tester);
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png')],
        loader: (_) async => _png,
      );

      await _pinch(tester, tester.getCenter(find.byType(Image).first));

      // getRect walks localToGlobal, which folds in ancestor transforms — so
      // a pinched picture measures wider than the viewport.
      expect(tester.getRect(find.byType(Image).first).width,
          greaterThan(width * 1.5),
          reason: 'the pinch must reach the zoom surface');
    });

    // The device case is a multi-picture gallery, not a lone picture: with more
    // than one page the PageView has something to scroll, and its drag
    // recognizer joins the same arena as the pinch. InteractiveViewer lost it
    // — the pinch was cut off at 1.43x here versus 2.50x on a single page.
    testWidgets('two fingers enlarge the picture with neighbours to page to',
        (tester) async {
      usePhoneSurface(tester);
      await _pumpViewer(
        tester,
        entries: [
          _entry('a', 'one.png'),
          _entry('b', 'two.png'),
          _entry('c', 'three.png'),
        ],
        loader: (_) async => _png,
      );

      await _pinch(tester, tester.getCenter(find.byType(Image).first));

      expect(tester.getRect(find.byType(Image).first).width,
          greaterThan(width * 1.5),
          reason: 'the PageView must not eat the pinch');
    });
  });

  // -------------------------------------------------------------------------
  // 2026-10 desktop: the full-app overlay + the paging chrome (prev/next
  // buttons, arrow keys, bottom counter pill).
  //
  // The overlay is a translucent GestureDetector ABOVE the PageView: a tap
  // closes the viewer, while drags and pinches keep falling through to the
  // paged surface (RenderProxyBoxWithHitTestBehavior.hitTest adds a
  // translucent listener to the hit path but returns false, so the Stack
  // keeps hit-testing the children below it).
  // -------------------------------------------------------------------------
  group('overlay + paging chrome', () {
    testWidgets('tapping the overlay closes the viewer', (tester) async {
      var popped = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: _delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await showImageViewer(
                  context,
                  entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
                  loader: (_) async => _png,
                  onDownload: (_) async {},
                );
                popped = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _drain(tester);
      expect(find.byType(ImageViewerPage), findsOneWidget);

      // The tap lands over the PhotoView, whose double-tap recognizer HOLDS
      // the gesture arena for kDoubleTapTimeout (300ms) before releasing it
      // to the overlay's tap — so the pop arrives ~300ms after pointer-up,
      // not on the same frame. A bare pumpAndSettle never advances a timer.
      await tester.tapAt(tester.getCenter(find.byType(PageView)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(popped, isTrue);
      expect(find.byType(ImageViewerPage), findsNothing);
    });

    testWidgets('the overlay lets a drag through to the PageView',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
      );
      expect(find.text('1 / 2'), findsOneWidget);

      // The overlay's own tap recognizer rejects at the touch slop and the
      // PhotoView double-tap never holds a drag, so the PageView wins the
      // arena exactly as it did before the overlay existed.
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1200);
      await _drain(tester);

      expect(find.text('2 / 2'), findsOneWidget);
    });

    testWidgets('the next button pages with a ~200ms slide', (tester) async {
      await _pumpViewer(
        tester,
        entries: [
          _entry('a', 'one.png'),
          _entry('b', 'two.png'),
          _entry('c', 'three.png'),
        ],
        loader: (_) async => _png,
      );
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.byKey(const Key('image_viewer_prev')), findsNothing,
          reason: 'the first picture hides the previous-page button');

      await tester.tap(find.byKey(const Key('image_viewer_next')));
      // The tap's own frame consumed the animation's first tick, so the slide
      // needs one bare pump before elapsed time starts counting.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Mid-slide: neither page is at rest — the outgoing page already sits
      // left of 0 and the incoming one is still short of the right edge.
      final width = tester.getRect(find.byType(PageView)).width;
      expect(tester.getRect(find.byKey(const ValueKey('a'))).left,
          lessThan(0.0));
      final incoming = tester.getRect(find.byKey(const ValueKey('b'))).left;
      expect(incoming, greaterThan(0.0));
      expect(incoming, lessThan(width));

      // The incoming page mounts a fresh PhotoView whose decode needs real
      // event-loop time (its spinner ticker would defeat pumpAndSettle).
      await _drain(tester);
      expect(find.text('2 / 3'), findsOneWidget);
    });

    testWidgets('the prev button pages back and hides on the first picture',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
        initialIndex: 1,
      );
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.byKey(const Key('image_viewer_next')), findsNothing,
          reason: 'the last picture hides the next-page button');

      await tester.tap(find.byKey(const Key('image_viewer_prev')));
      // One wasted tick, then past the ~200ms slide; the neighbour page's
      // PhotoView still needs its decode pass before anything settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _drain(tester);

      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.byKey(const Key('image_viewer_prev')), findsNothing);
    });

    testWidgets('arrow keys page the gallery while it is open',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [
          _entry('a', 'one.png'),
          _entry('b', 'two.png'),
          _entry('c', 'three.png'),
        ],
        loader: (_) async => _png,
      );

      // Every page turn mounts the neighbour's PhotoView, whose image decode
      // needs real event-loop time — a bare pumpAndSettle meets the loading
      // spinner's indeterminate ticker and times out.
      Future<void> page(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await _drain(tester);
      }

      await page(LogicalKeyboardKey.arrowRight);
      expect(find.text('2 / 3'), findsOneWidget);

      await page(LogicalKeyboardKey.arrowRight);
      expect(find.text('3 / 3'), findsOneWidget);

      await page(LogicalKeyboardKey.arrowLeft);
      expect(find.text('2 / 3'), findsOneWidget);

      // The first picture swallows the left arrow — no wrap-around, no crash.
      await page(LogicalKeyboardKey.arrowLeft);
      await page(LogicalKeyboardKey.arrowLeft);
      expect(find.text('1 / 3'), findsOneWidget);
    });

    testWidgets('escape closes the viewer', (tester) async {
      var popped = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: _delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await showImageViewer(
                  context,
                  entries: [_entry('a', 'one.png')],
                  loader: (_) async => _png,
                  onDownload: (_) async {},
                );
                popped = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _drain(tester);
      expect(find.byType(ImageViewerPage), findsOneWidget);

      // The route push settles first; one more frame lets the autofocus node
      // claim the keyboard before the key event is dispatched (under full-
      // suite load the drain rounds can outrun the focus attach).
      await tester.pump(const Duration(milliseconds: 50));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(popped, isTrue);
      expect(find.byType(ImageViewerPage), findsNothing);
    });

    testWidgets('the counter pill sits in the lower half of the screen',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [
          _entry('a', 'one.png'),
          _entry('b', 'two.png'),
          _entry('c', 'three.png'),
          _entry('d', 'four.png'),
          _entry('e', 'five.png'),
          _entry('f', 'six.png'),
          _entry('g', 'seven.png'),
          _entry('h', 'eight.png'),
        ],
        loader: (_) async => _png,
        initialIndex: 7,
      );

      final pill = tester.getRect(find.text('8 / 8'));
      final viewport = tester.getRect(find.byType(PageView));
      expect(pill.center.dy, greaterThan(viewport.center.dy),
          reason: 'the counter moved from the top bar to a bottom pill');
    });

    // 需求 4：覆盖整个应用的「半透明遮罩」（深色蒙层），而非不透明纯黑把背后
    // 应用完全挡掉——预览图居中，点蒙层关闭。验证：(1) Scaffold 背景是半透明
    // 深色（alpha<255 透出背后应用，且本身是深色叠加）；(2) 图片 letterbox 区
    // 也透出蒙层，而非纯黑。
    testWidgets('the overlay is a translucent scrim, not an opaque black sheet',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
      );

      final scaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).first);
      final bg = scaffold.backgroundColor!;
      expect(bg.alpha, lessThan(255),
          reason: '需求 4：查看器必须是半透明的蒙层，而非不透明整屏');
      // 0x0C1118 基色：深色叠加（深色蒙层）。
      expect(bg.red + bg.green + bg.blue, lessThan(3 * 128),
          reason: '需求 4：蒙层本身是深色');

      // 图片的 letterbox 区透出蒙层，而非纯黑遮挡。
      final photo = tester.widget<PhotoView>(find.byType(PhotoView));
      final photoBg = photo.backgroundDecoration?.color;
      expect(photoBg?.alpha ?? 0, equals(0),
          reason: '需求 4：letterbox 透出蒙层，不是实心黑');
    });

    testWidgets('the caption names the current picture near the top',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
      );

      // Exactly one caption: the gallery page is loaded (PhotoView shows the
      // picture, not the placeholder text).
      expect(find.text('one.png'), findsOneWidget);
      expect(tester.getTopLeft(find.text('one.png')).dy, lessThan(100.0));
      // The close button stays in the top-right corner.
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(
        tester.getTopRight(find.byIcon(Icons.close)).dx,
        greaterThan(tester.getRect(find.byType(PageView)).width * 0.8),
      );
    });

    // 需求 5 / F 预览②：翻页按钮是圆形 + 半透明底 + 毛玻璃（ClipOval +
    // BackdropFilter），而非普通方形 IconButton。底色 2026-10-25 从半透明
    // 白改成半透明黑：实机反馈白底白字压在浅色截图上几乎看不见。
    testWidgets('the paging buttons are frosted circular controls',
        (tester) async {
      await _pumpViewer(
        tester,
        entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
        loader: (_) async => _png,
      );

      // 首张只显示右按钮。
      expect(find.byKey(const Key('image_viewer_next')), findsOneWidget);

      // 圆形裁剪 + 毛玻璃模糊都存在。
      expect(find.byType(ClipOval), findsWidgets);
      expect(find.byType(BackdropFilter), findsWidgets);

      // 圆形半透明深色底容器：shape 为 circle，alpha 在 (0,255) 且偏黑——
      // 深色 wash 才压得住任意底图。
      final containers = tester.widgetList<Container>(
        find.descendant(
          of: find.byType(ClipOval),
          matching: find.byType(Container),
        ),
      );
      expect(containers, isNotEmpty);
      final frosted = containers.where((c) {
        final deco = c.decoration;
        if (deco is! BoxDecoration) return false;
        final color = deco.color;
        return deco.shape == BoxShape.circle &&
            color != null &&
            color.alpha > 0 &&
            color.alpha < 255 &&
            color.red < 60 &&
            color.green < 60 &&
            color.blue < 60;
      });
      expect(frosted, isNotEmpty,
          reason: '翻页按钮应是圆形半透明深色底（浅色图上也看得见）');
    });
  });
}
