// RED→GREEN (2026-11-28 用户报告: 复制几千行长文本聊天页卡死).
//
// 根因: 文本气泡的 Text 没有 maxLines, data.primary 是完整 payload ——
// 40 万字符全量进排版引擎, 每帧都卡. 需求(用户定稿):
//   * 气泡最多展示 20 行, 展示字符串本身也要截断(排版预算有界);
//   * 超限的条目点击打开滚动弹窗看全文(带复制), 不再触发复制脉冲.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_text_viewer.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _RecordingClipboard implements ClipboardInterface {
  final List<String> writes = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

// ignore: constant_identifier_names
final _longPayload = 'line\n' * 3000; // 3000 行 ≫ 20 行上限

QCopyItemRowData _textData(String payload, {bool opensViewer = false}) =>
    QCopyItemRowData(
      type: ClipItemType.text,
      primary: capBubbleText(payload),
      secondary: '12:34',
      opensTextViewer: opensViewer,
    );

Future<void> _pumpRow(
  WidgetTester tester, {
  required QCopyItemRowData data,
  ValueChanged<QCopyItemAction>? onAction,
  VoidCallback? onOpenText,
  ClipboardInterface? clipboard,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (clipboard != null) clipboardProvider.overrideWithValue(clipboard),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: QCopyStyleScope.fluent(
          child: Scaffold(
            body: QCopyItemRow(
              layout: QCopyItemRowLayout.bubble,
              keySeed: 'k',
              data: data,
              onAction: onAction,
              onOpenText: onOpenText,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('capBubbleText (域层截断助手)', () {
    test('短文本原样返回', () {
      expect(capBubbleText('hello'), 'hello');
      expect(clipTextExceedsBubbleCap('hello'), isFalse);
    });

    test('超过 20 行 → 截到 20 行 + 省略号, 判定为超限', () {
      final capped = capBubbleText(_longPayload);
      expect(capped.split('\n').length, lessThanOrEqualTo(
          kClipBubbleMaxLines + 1), reason: '20 行内容 + 收尾省略号');
      expect(capped.endsWith('…'), isTrue);
      expect(clipTextExceedsBubbleCap(_longPayload), isTrue);
    });

    test('行数少但单行超长 → 字符预算封顶, 判定为超限', () {
      final oneHugeLine = 'x' * 50000;
      final capped = capBubbleText(oneHugeLine);
      expect(capped.length, lessThanOrEqualTo(kClipBubbleMaxChars + 1));
      expect(capped.endsWith('…'), isTrue);
      expect(clipTextExceedsBubbleCap(oneHugeLine), isTrue);
    });
  });

  group('气泡文本渲染 (长文本不卡死)', () {
    testWidgets('长文本气泡: 渲染字符串被截断, Text 有 20 行上限', (tester) async {
      await _pumpRow(tester, data: _textData(_longPayload, opensViewer: true));

      final text = tester.widget<Text>(find.byType(Text).first);
      expect(text.maxLines, kClipBubbleMaxLines,
          reason: '气泡文本必须有 20 行视觉上限');
      expect(text.data!.length, lessThan(_longPayload.length),
          reason: '展示字符串必须截断 —— 全量排版是卡死根源');
      expect(tester.takeException(), isNull);
    });

    testWidgets('短文本气泡: 20 行上限同样在, 但不标记查看器', (tester) async {
      await _pumpRow(tester, data: _textData('hello world'));

      final text = tester.widget<Text>(find.byType(Text).first);
      expect(text.maxLines, kClipBubbleMaxLines);
      expect(find.text('hello world'), findsOneWidget);
    });
  });

  group('气泡点击路由', () {
    testWidgets('超限文本: 点击打开查看器, 不触发复制脉冲', (tester) async {
      var viewerOpened = 0;
      final copies = <QCopyItemAction>[];
      await _pumpRow(
        tester,
        data: _textData(_longPayload, opensViewer: true),
        onAction: copies.add,
        onOpenText: () => viewerOpened++,
      );

      // 点 meta 行（气泡内、SelectionArea 外 —— 与既有套件的触发路径一致）.
      await tester.tap(find.byKey(const Key('bubble_meta_k')));
      await tester.pump();

      expect(viewerOpened, 1, reason: '超限文本的点击交给查看器');
      expect(copies, isEmpty, reason: '打开查看器时不再复制');
    });

    testWidgets('短文本: 点击仍是复制(回归保护)', (tester) async {
      var viewerOpened = 0;
      final copies = <QCopyItemAction>[];
      await _pumpRow(
        tester,
        data: _textData('hello world'),
        onAction: copies.add,
        onOpenText: () => viewerOpened++,
      );

      await tester.tap(find.byKey(const Key('bubble_meta_k')));
      await tester.pump();

      expect(copies, [QCopyItemAction.copy]);
      expect(viewerOpened, 0);
    });
  });

  group('全文查看弹窗', () {
    testWidgets('几千行全文可滚动展示, 复制按钮写完整 payload', (tester) async {
      final clipboard = _RecordingClipboard();
      final full = List.generate(3000, (i) => 'line $i').join('\n');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [clipboardProvider.overrideWithValue(clipboard)],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showClipTextViewer(
                      context,
                      text: full,
                      title: '文本全文',
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // 弹窗在: 标题 + 首行可见 + 复制入口.
      expect(find.text('文本全文'), findsOneWidget);
      expect(find.text('line 0'), findsOneWidget);
      expect(find.byType(Scrollable), findsWidgets);

      // 滚到最底: 最后一行可被懒构建出来（显式 key 定位滚动视口）.
      for (var i = 0; i < 40; i++) {
        await tester.drag(find.byKey(const Key('clip_text_viewer_list')),
            const Offset(0, -1600));
        await tester.pumpAndSettle();
        if (find.text('line 2999').evaluate().isNotEmpty) break;
      }
      expect(find.text('line 2999'), findsOneWidget,
          reason: '懒列表必须能滚到最后一行');

      // 复制按钮写完整 payload(不是截断版).
      await tester.tap(find.byKey(const Key('clip_text_viewer_copy')));
      await tester.pump();
      expect(clipboard.writes.single, full);
    });
  });
}
