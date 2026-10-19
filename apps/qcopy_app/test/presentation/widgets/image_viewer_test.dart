// 全屏图片查看器（2026-10）：聊天点图直接全屏看——左右翻页切换本会话的
// 图片，双指缩放交给 InteractiveViewer（框架件），没拉到字节的页面给文件
// 名 + 下载。组件不认识 Riverpod：loader / onDownload 由测试直接注入。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// A real (tiny) 1x1 PNG — Image.memory decodes what it is handed.
final List<int> _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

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

Future<void> _pumpViewer(
  WidgetTester tester, {
  required List<ImageViewerEntry> entries,
  required Future<List<int>?> Function(RecentItem) loader,
  Future<void> Function(RecentItem)? onDownload,
  int initialIndex = 0,
}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ImageViewerPage(
        entries: entries,
        loader: loader,
        onDownload: onDownload ?? (_) async {},
        initialIndex: initialIndex,
      ),
    ),
  );
}

void main() {
  testWidgets('opens on the tapped picture with a counter', (tester) async {
    await _pumpViewer(
      tester,
      entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
      loader: (_) async => _png,
      initialIndex: 1,
    );
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('horizontal swipe moves to the neighbour picture', (tester) async {
    await _pumpViewer(
      tester,
      entries: [_entry('a', 'one.png'), _entry('b', 'two.png')],
      loader: (_) async => _png,
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('the close button hands control back', (tester) async {
    var popped = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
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
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();

    expect(find.text('one.png'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);

    expect(find.text('Download'), findsOneWidget);
    await tester.tap(find.text('Download'), warnIfMissed: true);
    await tester.pump();
    await tester.pump();

    expect(pulled, ['a'], reason: 'onDownload fired');
  });
}
