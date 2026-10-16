// Chat bubble image-preview contract (2026-10): real picture when preview
// bytes exist (thumbnail / inline payload / own send), glyph placeholder
// otherwise.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_chat_bubble.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// A real 1x1 PNG so Image.memory decodes.
final List<int> png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  /// Memory-only store: a throwing base-dir resolver keeps every operation
  /// inside the memory map. Real file IO inside `testWidgets` (FakeAsync
  /// zone) deadlocks — persistence itself is covered by the store unit tests
  /// (plain `test()`), which run outside that zone.
  ImagePreviewStore memoryStore() => ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );

  Future<void> pumpBubble(
    WidgetTester tester, {
    required RecentItem item,
    required ImagePreviewStore store,
    List<int>? directPreview,
    VoidCallback? onOpen,
    VoidCallback? onCopy,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [imagePreviewStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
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
                AssistantChatBubble(
                  item: item,
                  isMine: false,
                  onCopy: onCopy ?? () {},
                  onLongPress: () {},
                  onOpen: onOpen,
                  previewBytes: directPreview,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // One frame for the build, one for the preview FutureProvider.
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a tap on an image bubble routes to onOpen, not to copy',
      (tester) async {
    var opens = 0;
    var copies = 0;
    await pumpBubble(
      tester,
      store: memoryStore(),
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
      store: memoryStore(),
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
      store: memoryStore(),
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
    expect(find.text('IMG_0001.png'), findsOneWidget);
  });

  testWidgets(
      'an image item without preview bytes degrades to the glyph '
      'placeholder', (tester) async {
    await pumpBubble(
      tester,
      store: memoryStore(),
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
      'picture + filename', (tester) async {
    await pumpBubble(
      tester,
      store: memoryStore(),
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
    expect(find.text('photo.png'), findsOneWidget);
  });

  testWidgets('a plain file without preview keeps the file card',
      (tester) async {
    await pumpBubble(
      tester,
      store: memoryStore(),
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
