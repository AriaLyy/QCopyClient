// 全屏图片查看器（2026-10）：聊天点图直接全屏看——左右翻页切换本会话的
// 图片，双指缩放交给 photo_view（它的识别器会和宿主 PageView 的拖拽互相让位；
// 框架的 InteractiveViewer 做不到，见 _ZoomableImage），没拉到字节的页面给
// 文件名 + 下载。组件不认识 Riverpod：loader / onDownload 由测试直接注入。
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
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
}
