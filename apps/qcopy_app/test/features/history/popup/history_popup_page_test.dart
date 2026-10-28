// T-20 widget tests: HistoryPopupPage (UI design §3, AC-T20-1..6).
//
// Seam under test: HistoryPopupPage widget — renders the 380 x 480 popup with
// search (debounce 200 ms), three-type list items, PIN/delete actions, and
// offline bar. Providers are overridden with in-memory fakes.
import 'dart:async';

import 'package:flutter/gestures.dart';
// hide ConnectionState: qcopy_sync's connection enum wins over the
// FutureBuilder one for the #20 status assertions below.
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart' show PinChannel;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show mobileDownloadCacheBaseDirProvider, previewBytesProvider;
import 'package:qcopy_app/features/history/popup/history_popup_page.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart' show AutoPaste;
import 'package:qcopy_app/features/history/summary/summary_card.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_states.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_section_header.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test fakes (mirroring the providers test)
// ---------------------------------------------------------------------------

class _FakeLocalStore implements LocalStore {
  _FakeLocalStore(List<RecentItem> initial) : _items = [...initial];
  final List<RecentItem> _items;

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
  final List<String> writes = [];
  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();
  @override
  void writeText(String text) => writes.add(text);
  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

/// Records the 「选中即自动填充」 seam calls (2026-10). [trusted] simulates
/// the 辅助功能 permission state (true → paste runs; false → the panel must
/// prompt instead).
class _RecordingAutoPaste extends AutoPaste {
  _RecordingAutoPaste({this.trusted = true}) : super(enabled: true);
  bool trusted;
  int saves = 0;
  int pastes = 0;
  int openSettings = 0;

  /// 图片字节落 pasteboard 的流水（修「图片填充不来」)。
  final List<Uint8List> imageWrites = <Uint8List>[];
  bool imageWriteOk = true;

  @override
  Future<void> saveFrontmost() async => saves++;
  @override
  Future<void> activateSavedAndPaste() async => pastes++;
  @override
  Future<bool> writeImage(Uint8List bytes) async {
    imageWrites.add(bytes);
    return imageWriteOk;
  }

  @override
  Future<bool> isAccessibilityTrusted() async => trusted;
  @override
  Future<void> requestAccessibility() async {}
  @override
  Future<void> openAccessibilitySettings() async => openSettings++;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

RecentItem _text(String hash, String text,
        {int clientTs = 1000, bool pinned = false, String? app}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: text,
      serverTs: clientTs,
      clientTs: clientTs,
      sourceApp: app,
      pinned: pinned,
    );

/// A real (tiny) PNG: the card decodes it, and the auto-fill seam must be
/// handed exactly these bytes.
final Uint8List _png = img.encodePng(img.Image(width: 40, height: 30));

RecentItem _image(String hash, {int clientTs = 2000, bool pinned = false}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.image,
      serverTs: clientTs,
      clientTs: clientTs,
      pinned: pinned,
    );

RecentItem _file(String hash, String name,
        {int clientTs = 3000, bool pinned = false}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.fileLarge,
      payload: name,
      serverTs: clientTs,
      clientTs: clientTs,
      pinned: pinned,
    );

/// Control-channel double: the popup's PIN/DELETE now send hub envelopes
/// (#9/#8) — hub-first semantics mean a failed channel aborts the local
/// mutation, so widget tests run against a paired (accepting) channel.
class _RecordingPinChannel implements PinChannel {
  final List<MessageEnvelope> sent = [];

  @override
  Future<void> send(MessageEnvelope envelope) async {
    sent.add(envelope);
  }
}

Widget _wrap(
  List<Override> overrides,
  Widget child,
) {
  final controlChannel = _RecordingPinChannel();
  return ProviderScope(
    overrides: [
      historyControlChannelProvider.overrideWithValue(controlChannel),
      ...overrides,
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

/// Pumps the popup and settles async providers.
Future<void> _pumpAndSettlePopup(
  WidgetTester tester,
  List<Override> overrides, {
  VoidCallback? onClose,
  VoidCallback? onCopied,
  AutoPaste? autoPaste,
}) async {
  await tester.pumpWidget(
    _wrap(
      overrides,
      HistoryPopupPage(
        onClose: onClose,
        onCopied: onCopied,
        autoPaste: autoPaste,
      ),
    ),
  );
  // Let the async notifier build + debounce settle.
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('HistoryPopupPage (AC-T20-1: render)', () {
    testWidgets('renders three-type items: text, image, file', (tester) async {
      final store = _FakeLocalStore([
        _text('t1', 'hello world'),
        _image('i1'),
        _file('f1', 'report.pdf'),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // Text item shows its preview.
      expect(find.text('hello world'), findsOneWidget);
      // File item shows filename.
      expect(find.text('report.pdf'), findsOneWidget);
      // 2026-10 (Paste 版式): every card leads with a type band naming its
      // type. The picture card therefore carries the image glyph twice — the
      // band's glyph plus the placeholder that stands in for bytes the test
      // host never made local.
      final imageCard = find.byKey(const Key('summary_card_i1'));
      expect(
        find.descendant(of: imageCard, matching: find.text('Images')),
        findsOneWidget,
        reason: 'the band names the clip type',
      );
      expect(
        find.descendant(
            of: imageCard, matching: find.byIcon(Icons.image_outlined)),
        findsNWidgets(2),
      );
    });

    testWidgets('弹出浮窗时搜索框不默认抢焦点 (2026-10)', (tester) async {
      final store = _FakeLocalStore([_text('t1', 'hello world')]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
        ],
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.autofocus, isFalse);
      expect(field.focusNode?.hasFocus ?? false, isFalse,
          reason: '唤起浮窗时光标不该落在搜索框里（用户 2026-10 要求）');
      // 键盘契约不靠输入框焦点：←/→ · Enter · Esc 仍由面板处理（见
      // summary_panel_keyboard_test）。
    });

    testWidgets('重新进入浮窗时清空上一轮的搜索 (2026-10)', (tester) async {
      // 同一个 ProviderContainer 跨两次挂载 —— notifier（连同搜索词）是进程级
      // 的，浮窗收起时路由被 pop，重新召唤是全新页面：initState 必须把上一轮
      // 的 query 清掉，否则空输入框顶着过滤结果出现。
      final container = ProviderContainer(
        overrides: [
          historyControlChannelProvider
              .overrideWithValue(_RecordingPinChannel()),
          localStoreProvider.overrideWithValue(_FakeLocalStore([
            _text('t1', 'hello world'),
            _text('t2', 'mail 511455842@qq.com'),
          ])),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
        ],
      );
      addTearDown(container.dispose);

      Future<void> mount() => tester.pumpWidget(UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: HistoryPopupPage()),
            ),
          ));

      await mount();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('hello world'), findsOneWidget);
      expect(find.text('mail 511455842@qq.com'), findsNothing);

      // 收起（路由 pop）→ 重新召唤：同一个容器、同一个 notifier。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await mount();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty, reason: '输入框回到空');
      expect(find.text('hello world'), findsOneWidget,
          reason: '上一轮的搜索过滤被清掉，列表恢复全量');
      expect(find.text('mail 511455842@qq.com'), findsOneWidget);
    });

    testWidgets('选择 text 后自动填充；file 只复制 (2026-10)', (tester) async {
      final autoPaste = _RecordingAutoPaste();
      final store = _FakeLocalStore([
        _text('t1', 'fill me'),
        _file('f1', 'report.pdf'),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
        autoPaste: autoPaste,
      );

      // 图片 card：thumbnail bytes are never local here → placeholder only.
      await tester.tap(find.byKey(const Key('summary_card_t1')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(autoPaste.pastes, 1,
          reason: 'text picks auto-fill (activate the saved app + ⌘V)');

      // File picks stay copy-only — no paste target guarantee.
      await tester.tap(find.byKey(const Key('summary_card_f1')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(autoPaste.pastes, 1);
    });

    testWidgets('选择 image 卡片：字节先写进 pasteboard，再 ⌘V (修「图片填充不来」)',
        (tester) async {
      final autoPaste = _RecordingAutoPaste();
      final store = _FakeLocalStore([_image('i1')]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          previewBytesProvider.overrideWith((ref, hash) async => _png),
        ],
        autoPaste: autoPaste,
      );

      await tester.tap(find.byKey(const Key('summary_card_i1')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      // 图片的正文不在文本剪贴板里：不写字节的话，⌘V 贴出去的是一条空文本。
      expect(autoPaste.imageWrites, hasLength(1));
      expect(autoPaste.imageWrites.single, _png);
      expect(autoPaste.pastes, 1,
          reason: '图片写上进 pasteboard 之后才发合成 ⌘V');
    });

    testWidgets('图片内容不在本机 → 不贴空文本、条不收起、报出来', (tester) async {
      final autoPaste = _RecordingAutoPaste();
      final store = _FakeLocalStore([_image('i1')]);
      var closed = 0;
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          previewBytesProvider.overrideWith((ref, hash) async => null),
          // 下载缓存也没有：seam 直接抛，等价于「这台机器上没有这份内容」。
          mobileDownloadCacheBaseDirProvider.overrideWith(
            (ref) => () async => throw StateError('no sandbox'),
          ),
        ],
        autoPaste: autoPaste,
        onClose: () => closed++,
      );

      await tester.tap(find.byKey(const Key('summary_card_i1')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      final l10n =
          AppLocalizations.of(tester.element(find.byType(HistoryPopupPage)))!;
      expect(autoPaste.imageWrites, isEmpty);
      expect(autoPaste.pastes, 0);
      expect(closed, 0, reason: '内容不在本机时浮窗留着，用户还能就地下载');
      expect(find.text(l10n.shareNotLocalSnackbar), findsOneWidget);
    });

    testWidgets('未授权辅助功能时弹引导，去设置直跳设置面板', (tester) async {
      final autoPaste = _RecordingAutoPaste()..trusted = false;
      final store = _FakeLocalStore([_text('t1', 'fill me')]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
        autoPaste: autoPaste,
      );

      await tester.tap(find.byKey(const Key('summary_card_t1')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      // 未授权 → 不盲发 ⌘V，而是弹引导弹窗；「去设置」打开设置面板。
      final l10n = AppLocalizations.of(
          tester.element(find.byType(HistoryPopupPage)))!;
      expect(autoPaste.pastes, 0);
      expect(find.text(l10n.panelAutoFillNeedPermissionTitle), findsOneWidget);
      await tester.tap(find.text(l10n.panelAutoFillOpenSettings));
      await tester.pumpAndSettle();
      expect(autoPaste.openSettings, 1);
      expect(find.text(l10n.panelAutoFillNeedPermissionTitle), findsNothing);
    });

    testWidgets('shows empty state when store is empty', (tester) async {
      final store = _FakeLocalStore([]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      expect(find.byType(HistoryEmptyState), findsOneWidget);
    });
  });

  group('HistoryPopupPage (AC-T20-2: select + copy)', () {
    testWidgets('tapping a text item writes to clipboard and calls onClose',
        (tester) async {
      final store = _FakeLocalStore([_text('t1', 'copy me')]);
      final clipboard = _FakeClipboard();
      var closed = false;
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
        onClose: () => closed = true,
      );

      await tester.tap(find.text('copy me'));
      await tester.pumpAndSettle();
      // The dismissal waits out the 280ms slide-out before calling onClose —
      // pumpAndSettle alone can end before that timer fires.
      await tester.pump(const Duration(milliseconds: 300));

      expect(clipboard.writes, ['copy me']);
      expect(closed, isTrue);
    });
  });

  group('HistoryPopupPage (AC-T20-3: search)', () {
    testWidgets('search filters items after 200ms debounce', (tester) async {
      final store = _FakeLocalStore([
        _text('a', 'apple pie'),
        _text('b', 'banana split'),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // Both items visible before search.
      expect(find.text('apple pie'), findsOneWidget);
      expect(find.text('banana split'), findsOneWidget);

      // Type "apple" — not filtered yet (within debounce).
      await tester.enterText(find.byType(TextField), 'apple');
      await tester.pump(); // Process input, don't settle.
      expect(find.text('banana split'), findsOneWidget,
          reason: 'Debounce has not fired yet');

      // Wait for debounce to fire.
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('apple pie'), findsOneWidget);
      expect(find.text('banana split'), findsNothing);
    });
  });

  group('HistoryPopupPage (AC-T20-3: PIN toggle)', () {
    testWidgets('the context-menu pin action moves item to Pinned section',
        (tester) async {
      final store = _FakeLocalStore([_text('a', 'pin me')]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // Secondary tap on the card opens the SHARED action surface (the
      // bottom sheet on the test host's touch semantics).
      final card = find.byKey(const Key('summary_card_a'));
      await tester.tap(card, warnIfMissed: false,
          buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();

      // 2026-10 (Paste 版式): there is no Pinned SECTION any more — the card
      // itself carries the pin marker in its footer line.
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
      expect(find.byType(QCopySectionHeader), findsNothing);
    });
  });

  group('HistoryPopupPage (AC-T20-3: delete)', () {
    testWidgets('Del removes the selected item and shows undo SnackBar',
        (tester) async {
      final store = _FakeLocalStore([
        _text('b', 'keep', clientTs: 1000),
        _text('a', 'delete me', clientTs: 2000),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // Cursor starts at the newest card ('delete me'); Del deletes it.
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();

      // Item removed from the flow.
      expect(find.text('delete me'), findsNothing);
      expect(find.text('keep'), findsOneWidget);
      // SnackBar visible with the undo action.
      expect(find.text('Deleted'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });
  });

  group('HistoryPopupPage (AC-T20-4: PIN order)', () {
    testWidgets(
        'pinned cards lead the single strip and carry the pin marker '
        '(2026-10: no Pinned/Recent sections any more)', (tester) async {
      final store = _FakeLocalStore([
        _text('p', 'pinned item', pinned: true),
        _text('r', 'recent item', pinned: false),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // One horizontal strip: no group headers anywhere.
      expect(find.byType(QCopySectionHeader), findsNothing);
      // Both items present.
      expect(find.text('pinned item'), findsOneWidget);
      expect(find.text('recent item'), findsOneWidget);
      // 置顶 leads the flow (the order the ←/→ cursor walks), and only the
      // pinned card marks itself.
      expect(
        tester.getRect(find.byKey(const Key('summary_card_p'))).left,
        lessThan(
            tester.getRect(find.byKey(const Key('summary_card_r'))).left),
        reason: 'pinned cards sort before the timeline in the single strip',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('summary_card_p')),
          matching: find.byIcon(Icons.push_pin),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('summary_card_r')),
          matching: find.byIcon(Icons.push_pin),
        ),
        findsNothing,
      );
    });
  });

  group('HistoryPopupPage (AC-T20-5: offline)', () {
    testWidgets('offline bar is hidden when online', (tester) async {
      final store = _FakeLocalStore([_text('a', 'hello')]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      expect(find.byType(HistoryOfflineBar), findsNothing);
    });

    testWidgets('offline bar follows the live session status stream (#20)',
        (tester) async {
      final status = StreamController<ConnectionStatus>();
      addTearDown(status.close);
      final store = _FakeLocalStore([_text('a', 'hello')]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          connectionStatusStreamProvider.overrideWithValue(status.stream),
        ],
      );

      // No snapshot yet — the bar stays hidden (same as unwired).
      expect(find.byType(HistoryOfflineBar), findsNothing);

      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(HistoryOfflineBar), findsOneWidget);

      status.add(const ConnectionStatus(state: ConnectionState.online));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(HistoryOfflineBar), findsNothing);
    });
  });

  group('HistoryPopupPage (AC-T20-6: animation)', () {
    testWidgets('popup renders without errors in normal mode', (tester) async {
      final store = _FakeLocalStore([_text('a', 'hello')]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // Enter animation has completed.
      expect(find.byType(HistoryPopupPage), findsOneWidget);
      expect(find.text('hello'), findsOneWidget);
    });
  });

  group('HistoryPopupPage (style profile: one shared implementation)', () {
    testWidgets('declares the Fluent family and renders the shared parts',
        (tester) async {
      final store = _FakeLocalStore([
        _text('p', 'pinned item', pinned: true),
        _file('f', 'report.pdf'),
      ]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
        ],
      );

      final scope = tester.widget<QCopyStyleScope>(find.descendant(
        of: find.byType(HistoryPopupPage),
        matching: find.byType(QCopyStyleScope),
      ));
      expect(scope.family, QCopyStyleFamily.fluent,
          reason: 'the popup is a Windows-Fluent surface and must scope it');

      // Search field and the summary cards are the shared widgets — the page
      // keeps no second implementation of any of them. 2026-10 (Paste 版式):
      // the panel is ONE horizontal strip, so no section headers any more —
      // each card carries its own time and pin marker.
      expect(find.byType(QCopySearchField), findsOneWidget);
      expect(find.byType(QCopySectionHeader), findsNothing);
      expect(find.byType(SummaryCard), findsNWidgets(2));
    });

    testWidgets('state views delegate to the shared ones', (tester) async {
      final status = StreamController<ConnectionStatus>();
      addTearDown(status.close);
      final store = _FakeLocalStore([_text('a', 'hello')]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          connectionStatusStreamProvider.overrideWithValue(status.stream),
        ],
      );

      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.byType(HistoryOfflineBar), findsOneWidget);
      expect(find.byType(QCopyOfflineBar), findsOneWidget);
    });
  });

  group('HistoryPopupPage (AC-T20-6: keyboard)', () {
    testWidgets('Esc closes the popup', (tester) async {
      final store = _FakeLocalStore([_text('a', 'hello')]);
      var closed = false;
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
        ],
        onClose: () => closed = true,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      // The dismissal waits out the 280ms slide-out before calling onClose.
      await tester.pump(const Duration(milliseconds: 300));

      expect(closed, isTrue);
    });

    testWidgets('Ctrl+Backspace deletes the selected item', (tester) async {
      // Newest first: 'hello' is index 0, i.e. the row the popup selects.
      final store = _FakeLocalStore([
        _text('a', 'hello', clientTs: 2000),
        _text('b', 'keep', clientTs: 1000),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.text('hello'), findsNothing);
      expect(find.text('keep'), findsOneWidget);
      expect(find.text('Deleted'), findsOneWidget);
    });

    testWidgets('a modifier alone does not fire the delete shortcut',
        (tester) async {
      // Regression: `key == backspace && meta || control` parsed as
      // `(key == backspace && meta) || control`, so ANY key with Ctrl held
      // deleted the selected row.
      final store = _FakeLocalStore([_text('a', 'hello')]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
        ],
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.text('hello'), findsOneWidget);
      expect(find.text('Deleted'), findsNothing);
    });

    testWidgets('Ctrl+P pins the selected item', (tester) async {
      final store = _FakeLocalStore([_text('a', 'hello')]);
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
        ],
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      // 2026-10 (Paste 版式): the pinned card marks itself; no Pinned section.
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
    });

    testWidgets('arrow keys move the selection and Enter copies it',
        (tester) async {
      final store = _FakeLocalStore([
        _text('a', 'first', clientTs: 2000),
        _text('b', 'second', clientTs: 1000),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(clipboard.writes, ['second']);
    });
  });
}
