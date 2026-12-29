// RED→GREEN gating tests for text-bubble right-click context menu.
//
// Root cause: `_BubbleContentCell` wraps text bubbles in `SelectionArea`.
// Right-clicking unselected text inside the bubble let `SelectableRegion`'s
// inner `TapGestureRecognizer` win the gesture arena over the bubble's outer
// `InkWell`, popping up Flutter's default text-selection toolbar with only
// one item ("全选" / "Select all") instead of QCopy's full clip context menu.
//
// Contract:
//   * Right-click on unselected text (or outside an active selection) opens
//     the bubble's QCopy context menu (`onLongPress`) at the cursor position
//     and never flashes a lone "Select all" toolbar — on Windows, Linux and
//     macOS alike.
//   * Right-click held past `kPressTimeout` still fires `onLongPress` once
//     (no duplicate trigger from outer `InkWell.onSecondaryTapDown`).
//   * Drag-selecting part of the text and right-clicking ON that selection
//     keeps Flutter's selection toolbar (with Copy) so partial copy still works.
//   * Right-clicking the bubble meta/padding outside `SelectionArea` continues
//     to open the QCopy context menu.
//   * Without `onLongPress`, `SelectionArea` falls back to its default toolbar.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_context_menu.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _sampleUrl =
    'https://developer.fnnas.com/console/activate#token=06dafc7812eec1';

Future<void> _pumpTextBubble(
  WidgetTester tester, {
  String text = _sampleUrl,
  ValueChanged<Offset>? onLongPress,
  bool wireRealMenu = false,
  Locale locale = const Locale('zh'),
}) async {
  const item = RecentItem(
    dedupHash: 'ctx1',
    type: ClipItemType.text,
    payload: _sampleUrl,
    serverTs: 1,
    clientTs: 1,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        isDesktopHostProvider.overrideWithValue(true),
        nearbyShareProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: locale,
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
              builder: (context, ref, _) => Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: QCopyItemRow(
                    layout: QCopyItemRowLayout.bubble,
                    keySeed: 'ctx1',
                    data: QCopyItemRowData(
                      type: ClipItemType.text,
                      primary: text,
                      secondary: '20:51',
                    ),
                    onLongPress: wireRealMenu
                        ? (pos) {
                            onLongPress?.call(pos);
                            showClipItemMenu(
                              context,
                              ref,
                              item: item,
                              position: pos,
                              handlers: ClipItemActionHandlers(
                                onOpen: (_) async {},
                                onShareNearby: (_) async {},
                                onDownload: (_) async {},
                                onSaveImage: (_) async {},
                                onCopyImage: (_) async {},
                                onTogglePin: (_) async {},
                                onCopyText: (_) async {},
                                onDelete: (_) async {},
                              ),
                            );
                          }
                        : onLongPress,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _rightClickAt(
  WidgetTester tester,
  Offset position, {
  Duration hold = Duration.zero,
}) async {
  final gesture = await tester.startGesture(
    position,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  if (hold > Duration.zero) {
    await tester.pump(hold);
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _dragSelect(
  WidgetTester tester,
  Offset start,
  Offset end,
) async {
  final gesture = await tester.startGesture(
    start,
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryMouseButton,
  );
  await tester.pump();
  await gesture.moveTo(end);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  group('text bubble right-click context menu', () {
    testWidgets(
      'Windows: right-click on unselected text opens QCopy clip menu, '
      'not lone "全选"',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
          wireRealMenu: true,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        await _rightClickAt(tester, textCenter);

        expect(positions, hasLength(1));
        expect(positions.single, textCenter);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        expect(find.text('全选'), findsNothing);
        // Full QCopy text-clip menu entries are visible (2026-12 收藏 wording
        // replaced 置顶 per the chat-stream favorites decision).
        expect(find.text('收藏'), findsOneWidget);
        expect(find.text('复制到剪贴板'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'Linux: right-click on unselected text opens QCopy menu and works on '
      'repeated clicks at the same pixel',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        await _rightClickAt(tester, textCenter);
        await _rightClickAt(tester, textCenter);

        expect(positions, [textCenter, textCenter]);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'macOS: right-click on unselected text opens QCopy menu instead of '
      'auto-selecting a word into Flutter toolbar',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
          wireRealMenu: true,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        await _rightClickAt(tester, textCenter);

        expect(positions, hasLength(1));
        expect(positions.single, textCenter);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        expect(find.text('全选'), findsNothing);
        expect(find.text('收藏'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'Windows: holding right mouse button past kPressTimeout still fires '
      'onLongPress exactly once',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        await _rightClickAt(
          tester,
          textCenter,
          hold: const Duration(milliseconds: 250),
        );

        expect(positions, hasLength(1),
            reason: 'Outer InkWell must not also trigger onSecondaryTapDown '
                'when SelectableRegion owns the gesture');
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'Windows: drag-selecting a substring and right-clicking ON the '
      'selection keeps the selection toolbar with Copy',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          text: 'hello world token123456',
          onLongPress: positions.add,
        );

        final rect = tester.getRect(find.text('hello world token123456'));
        final start = Offset(rect.left + 4, rect.center.dy);
        final end = Offset(rect.left + 90, rect.center.dy);
        await _dragSelect(tester, start, end);

        // Right-click inside the active selection range.
        final onSelection = Offset(rect.left + 40, rect.center.dy);
        await _rightClickAt(tester, onSelection);

        expect(positions, isEmpty,
            reason: 'Right-clicking an active selection should offer partial '
                'text Copy, not hijack it into the bubble menu');
        expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
        expect(find.text('复制'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'Windows: drag-selecting part of text then right-clicking OUTSIDE the '
      'selection delegates to QCopy bubble menu',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          text: 'alpha beta gamma delta epsilon',
          onLongPress: positions.add,
        );

        final rect =
            tester.getRect(find.text('alpha beta gamma delta epsilon'));
        await _dragSelect(
          tester,
          Offset(rect.left + 2, rect.center.dy),
          Offset(rect.left + 40, rect.center.dy),
        );

        // Right-click near the right end of the text, outside the selection.
        final outsideSelection = Offset(rect.right - 8, rect.center.dy);
        await _rightClickAt(tester, outsideSelection);

        expect(positions, hasLength(1));
        expect(positions.single, outsideSelection);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'Windows: right-clicking the meta timestamp still opens QCopy menu once',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
        );

        final metaCenter =
            tester.getCenter(find.byKey(const Key('bubble_meta_ctx1')));
        await _rightClickAt(tester, metaCenter);

        expect(positions, [metaCenter]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'Windows: text bubble without onLongPress retains default SelectionArea '
      'toolbar',
      (tester) async {
        await _pumpTextBubble(
          tester,
          onLongPress: null,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        await _rightClickAt(tester, textCenter);

        expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
        expect(find.text('全选'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  });

  group('text bubble long-press context menu (touch)', () {
    // Field report 2026-12-06 (Android 17): long-pressing a text bubble
    // started text selection with the system copy toolbar instead of the
    // QCopy clip menu — SelectionArea's long-press recognizer won the
    // gesture arena over the outer InkWell's onLongPress. Touch platforms
    // route the whole long-press to the clip menu (whole-bubble tap already
    // copies the full text, and the full-text viewer keeps drag-selection
    // for partial copy), so the selection machinery must not be mounted.
    testWidgets(
      'Android: long-press on bubble text opens the QCopy clip menu, '
      'not the system selection toolbar',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
          wireRealMenu: true,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        final gesture = await tester.startGesture(textCenter);
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(positions, [textCenter]);
        expect(find.byType(SelectionArea), findsNothing);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'iOS: long-press on bubble text opens the QCopy clip menu as well',
      (tester) async {
        final positions = <Offset>[];
        await _pumpTextBubble(
          tester,
          onLongPress: positions.add,
          wireRealMenu: true,
        );

        final textCenter = tester.getCenter(find.text(_sampleUrl));
        final gesture = await tester.startGesture(textCenter);
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(positions, [textCenter]);
        expect(find.byType(SelectionArea), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets(
      'desktop keeps the selectable bubble machinery (SelectionArea)',
      (tester) async {
        await _pumpTextBubble(tester, onLongPress: null);

        expect(find.byType(SelectionArea), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  });
}
