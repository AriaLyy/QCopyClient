// RED→GREEN (2026-11-28 用户报告: 离线模式下历史记录没能展示最新的已复制文本).
//
// 根因: ClipHistoryNotifier 是进程级非 autoDispose 的 AsyncNotifier —— build()
// 只在进程内第一次召唤时读 store, 之后每次打开 Ctrl+K 面板展示的都是旧内存
// 快照; 离线复制只写本地 store(watcher 落账), 没有任何路径把新行推进面板.
//
// 门控:
//   A. ledger 落地 → 通知器把新行折进当前状态(面板开着也实时).
//   B. 面板关着时落库的行 → 下一次召唤(mount)静默重读后可见(无骨架闪烁).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/summary/summary_panel_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _FakeLocalStore implements LocalStore {
  _FakeLocalStore(List<RecentItem> initial) : _items = [...initial];

  final List<RecentItem> _items;

  List<RecentItem> get items => List<RecentItem>.from(_items);

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [..._items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> upsert(RecentItem record) async {
    final idx = _items.indexWhere((i) => i.dedupHash == record.dedupHash);
    if (idx >= 0) {
      _items[idx] = record;
    } else {
      _items.add(record);
    }
  }

  @override
  Future<void> delete(String dedupHash) async {
    _items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}

class _FakeClipboard implements ClipboardInterface {
  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) {}

  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

RecentItem _text(String hash, String payload, {required int ts}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: payload,
      serverTs: ts,
      clientTs: ts,
      sourceDevice: 'local-unpaired',
      sourceApp: 'qcopy_app',
    );

/// ledger 落地就是 watcher 的 _recordLedger: 先 store.upsert, 再喂 feed ——
/// 测试用同一个 fake store 驱动真实 ClipLedger, 两个效果都真实发生.
ClipLedger _ledgerFor(_FakeLocalStore store) => ClipLedger(store: store);

ProviderContainer _container(_FakeLocalStore store) => ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        clipboardProvider.overrideWithValue(_FakeClipboard()),
        clipLedgerProvider.overrideWithValue(_ledgerFor(store)),
      ],
    );

Future<ClipHistoryState> _read(ProviderContainer container) async {
  container.read(clipHistoryNotifierProvider.notifier);
  await Future<void>.delayed(Duration.zero);
  return container.read(clipHistoryNotifierProvider).requireValue;
}

void main() {
  test('A: ledger 落地的新行折进通知器状态(面板开着也实时)', () async {
    final store = _FakeLocalStore([_text('a', 'old text', ts: 1000)]);
    final container = _container(store);
    addTearDown(container.dispose);

    final initial = await _read(container);
    expect(initial.items.map((i) => i.dedupHash), ['a']);

    // 离线复制落账(与 ClipboardWatcher._recordLedger 相同的持久化顺序).
    final landed = _text('b', 'fresh offline copy', ts: 2000);
    await store.upsert(landed);
    await container.read(clipLedgerProvider).record(landed);
    // 给 ledger 监听里的异步折叠留一拍.
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final after = container.read(clipHistoryNotifierProvider).requireValue;
    expect(
      after.items.map((i) => i.dedupHash),
      contains('b'),
      reason: 'ledger 落地必须实时推进历史状态 —— 否则开着面板也看不到新复制',
    );
  });

  testWidgets('B: 面板关闭期间落库的行, 下一次召唤可见', (tester) async {
    final store = _FakeLocalStore([_text('a', 'old text', ts: 1000)]);
    final container = _container(store);
    addTearDown(container.dispose);

    Widget panel() => UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SummaryPanelPage(),
          ),
        );

    Future<void> pumpSummon() async {
      await tester.pumpWidget(panel());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 第一次召唤: 只有旧行.
    await pumpSummon();
    expect(find.text('old text'), findsOneWidget);

    // 面板关着时复制 → watcher 落账进 store.
    await store.upsert(_text('b', 'fresh offline copy', ts: 2000));

    // 关闭再召唤 —— 通知器是进程级单例, mount 必须静默重读 store.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await pumpSummon();

    expect(find.text('fresh offline copy'), findsOneWidget,
        reason: '召唤必须反映 store 的最新状态 —— 否则离线复制永远不上屏');
  });
}
