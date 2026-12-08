// Chat bubble image-preview contract (2026-10): real picture when preview
// bytes exist (thumbnail / inline payload / own send), glyph placeholder
// otherwise. Since the 2026-10 consolidation the bubble is the shared
// QCopyItemRow in the bubble layout — the contract below is unchanged.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// A real 1x1 PNG so Image.memory decodes.
final List<int> png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  Future<void> pumpBubble(
    WidgetTester tester, {
    required RecentItem item,
    List<int>? directPreview,
    VoidCallback? onOpen,
    VoidCallback? onCopy,
  }) async {
    final label = clipDisplayLabel(item);
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;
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
          body: ListView(
            children: [
              QCopyItemRow(
                layout: QCopyItemRowLayout.bubble,
                direction: QCopyItemDirection.other,
                keySeed: item.dedupHash,
                data: QCopyItemRowData(
                  type: item.type,
                  primary: label,
                  secondary: '00:00',
                  primaryMono: isFile,
                  kind: FileMetadata.fromItem(item).kind,
                  imagePreview: directPreview == null
                      ? null
                      : Uint8List.fromList(directPreview),
                  imageLabel: label.isEmpty ? null : label,
                  primaryAction: isFile ? QCopyItemAction.download : null,
                ),
                onTap: onOpen,
                onAction: (action) {
                  if (action == QCopyItemAction.copy) onCopy?.call();
                },
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a tap on an image bubble routes to onOpen, not to copy',
      (tester) async {
    var opens = 0;
    var copies = 0;
    await pumpBubble(
      tester,
      directPreview: png1x1,
      onOpen: () => opens++,
      onCopy: () => copies++,
      item: const RecentItem(
        dedupHash: 'i1',
        type: ClipItemType.image,
        payload: 'IMG_0001.png',
        serverTs: 1,
        clientTs: 1,
      ),
    );

    await tester.tap(find.byKey(const Key('bubble_meta_i1')));
    await tester.pump();

    expect(opens, 1);
    expect(copies, 0);
  });

  testWidgets('a tap on a text bubble still copies', (tester) async {
    var opens = 0;
    var copies = 0;
    await pumpBubble(
      tester,
      onOpen: () => opens++,
      onCopy: () => copies++,
      item: const RecentItem(
        dedupHash: 't1',
        type: ClipItemType.text,
        payload: 'quarterly report',
        serverTs: 1,
        clientTs: 1,
      ),
    );

    await tester.tap(find.byKey(const Key('bubble_meta_t1')));
    await tester.pump();

    expect(copies, 1);
    expect(opens, 0);

    // Drain the copy pulse (fake async must not end with pending timers).
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('an image item with preview bytes renders the real picture',
      (tester) async {
    await pumpBubble(
      tester,
      directPreview: png1x1,
      item: const RecentItem(
        dedupHash: 'i1',
        type: ClipItemType.image,
        payload: 'IMG_0001.png',
        serverTs: 1,
        clientTs: 1,
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsNothing);
    // 2026-12 用户要求「图片不需要展示文件名」: 真图自解释,不再渲染说明。
    expect(find.text('IMG_0001.png'), findsNothing);
  });

  testWidgets(
      'an image item without preview bytes degrades to the glyph '
      'placeholder', (tester) async {
    await pumpBubble(
      tester,
      item: const RecentItem(
        dedupHash: 'i-none',
        type: ClipItemType.image,
        payload: 'IMG_0001.png',
        serverTs: 1,
        clientTs: 1,
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });

  testWidgets(
      'a file_small image payload with an inline preview renders '
      'the picture without the filename (2026-12)', (tester) async {
    await pumpBubble(
      tester,
      directPreview: png1x1,
      item: const RecentItem(
        dedupHash: 'f-img',
        type: ClipItemType.fileSmall,
        payload: 'photo.png',
        serverTs: 1,
        clientTs: 1,
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.description_outlined), findsNothing);
    expect(find.text('photo.png'), findsNothing,
        reason: '图片不展示文件名(2026-12 用户要求)');
  });

  testWidgets('a plain file without preview keeps the file card',
      (tester) async {
    await pumpBubble(
      tester,
      item: const RecentItem(
        dedupHash: 'f-doc',
        type: ClipItemType.fileSmall,
        payload: 'report.pdf',
        serverTs: 1,
        clientTs: 1,
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.description_outlined), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
  });
}
