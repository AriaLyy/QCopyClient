// Issue #202 integration: the SHARED clip context menu gains 保存图片 /
// 复制图片 on picture-bearing clips for desktop hosts — and does NOT on
// touch hosts (no image clipboard arm) or non-image clips.
//
// Runs the real showClipItemMenu path (action set → glass flyout / bottom
// sheet → executed handler), with handlers recording which action fired.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_context_menu.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

Future<void> _pumpMenu(
  WidgetTester tester, {
  required RecentItem item,
  required bool isDesktopHost,
  required List<ClipItemAction> trace,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        isDesktopHostProvider.overrideWithValue(isDesktopHost),
        nearbyShareProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: QCopyStyleScope.fluent(
          child: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: TextButton(
                  onPressed: () {
                    showClipItemMenu(
                      context,
                      ref,
                      item: item,
                      position: const Offset(200, 150),
                      handlers: ClipItemActionHandlers(
                        onOpen: (_) async => trace.add(ClipItemAction.open),
                        onShareNearby: (_) async =>
                            trace.add(ClipItemAction.shareNearby),
                        onDownload: (_) async =>
                            trace.add(ClipItemAction.download),
                        onSaveImage: (_) async =>
                            trace.add(ClipItemAction.saveImage),
                        onCopyImage: (_) async =>
                            trace.add(ClipItemAction.copyImage),
                        onTogglePin: (_) async =>
                            trace.add(ClipItemAction.togglePin),
                        onCopyText: (_) async =>
                            trace.add(ClipItemAction.copyText),
                        onDelete: (_) async => trace.add(ClipItemAction.delete),
                      ),
                    );
                  },
                  child: const SizedBox(width: 40, height: 24),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.byType(TextButton));
  await tester.pump(); // menu enters the tree
  await tester.pump(const Duration(milliseconds: 250));
}

const _imageItem = RecentItem(
  dedupHash: 'img1',
  type: ClipItemType.image,
  serverTs: 1,
  clientTs: 1,
);

void main() {
  testWidgets('image clip on a desktop host offers 保存图片 / 复制图片',
      (tester) async {
    await _pumpMenu(
      tester,
      item: _imageItem,
      isDesktopHost: true,
      trace: [],
    );

    expect(find.text('保存图片'), findsOneWidget);
    expect(find.text('复制图片'), findsOneWidget);
    // Image clips have no 打开 / 下载 of their own.
    expect(find.text('打开'), findsNothing);
    expect(find.text('下载'), findsNothing);
  });

  testWidgets('tapping 复制图片 executes the copyImage handler',
      (tester) async {
    final trace = <ClipItemAction>[];
    await _pumpMenu(tester, item: _imageItem, isDesktopHost: true, trace: trace);

    await tester.tap(find.text('复制图片'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(trace, [ClipItemAction.copyImage]);
    expect(find.text('复制图片'), findsNothing, reason: 'menu dismissed');
  });

  testWidgets('text clip never grows an image entry (desktop host)',
      (tester) async {
    await _pumpMenu(
      tester,
      item: const RecentItem(
        dedupHash: 'txt1',
        type: ClipItemType.text,
        payload: 'hello',
        serverTs: 1,
        clientTs: 1,
      ),
      isDesktopHost: true,
      trace: [],
    );

    expect(find.text('复制图片'), findsNothing);
    expect(find.text('保存图片'), findsNothing);
    expect(find.text('复制到剪贴板'), findsOneWidget);
  });

  testWidgets('touch host keeps the legacy sheet with no image entries',
      (tester) async {
    await _pumpMenu(tester, item: _imageItem, isDesktopHost: false, trace: []);

    // Bottom sheet route (no image clipboard arm on touch hosts).
    expect(find.text('复制图片'), findsNothing);
    expect(find.text('保存图片'), findsNothing);
    expect(find.text('收藏'), findsOneWidget);
  });
}
