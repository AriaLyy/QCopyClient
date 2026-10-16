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
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart' show PinChannel;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/history/popup/history_popup_page.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_states.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_list_tile.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_section_header.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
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
}) async {
  await tester.pumpWidget(
    _wrap(overrides, HistoryPopupPage(onClose: onClose, onCopied: onCopied)),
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
      // Image item shows "Image" label.
      expect(find.text('Image'), findsOneWidget);
      // File item shows filename.
      expect(find.text('report.pdf'), findsOneWidget);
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
    testWidgets('tapping pin button moves item to Pinned section',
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

      // Hover to reveal the pin button, then tap it.
      final tile = find.byType(HistoryListTile);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: tester.getCenter(tile));
      await gesture.moveTo(tester.getCenter(tile));
      await tester.pumpAndSettle();

      // Find pin tooltip icon button.
      final pinBtn = find.byTooltip('Pin');
      expect(pinBtn, findsOneWidget);

      await tester.tap(pinBtn);
      await tester.pumpAndSettle();

      await gesture.removePointer();

      // After pinning, Pinned section header appears.
      expect(find.textContaining('Pinned'), findsOneWidget);
    });
  });

  group('HistoryPopupPage (AC-T20-3: delete)', () {
    testWidgets('tapping delete removes item and shows undo SnackBar',
        (tester) async {
      final store = _FakeLocalStore([
        _text('a', 'keep'),
        _text('b', 'delete me'),
      ]);
      final clipboard = _FakeClipboard();
      await _pumpAndSettlePopup(
        tester,
        [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
        ],
      );

      // Hover over the "delete me" tile.
      final deleteTile = find.widgetWithText(HistoryListTile, 'delete me');
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: tester.getCenter(deleteTile));
      await gesture.moveTo(tester.getCenter(deleteTile));
      await tester.pumpAndSettle();

      // Find the delete button within the hovered tile.
      final deleteBtn = find.descendant(
        of: deleteTile,
        matching: find.byTooltip('Delete'),
      );

      await tester.ensureVisible(deleteBtn);
      await tester.tap(deleteBtn, warnIfMissed: false);
      await tester.pumpAndSettle();

      await gesture.removePointer();

      // Item removed from list.
      expect(find.text('delete me'), findsNothing);
      expect(find.text('keep'), findsOneWidget);
      // SnackBar visible.
      expect(find.text('Deleted'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });
  });

  group('HistoryPopupPage (AC-T20-4: PIN section)', () {
    testWidgets(
        'pinned items render under Pinned header; unpinned under Recent',
        (tester) async {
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

      // Both section headers present.
      expect(find.textContaining('Pinned'), findsOneWidget);
      expect(find.text('Recent'), findsOneWidget);
      // Both items present.
      expect(find.text('pinned item'), findsOneWidget);
      expect(find.text('recent item'), findsOneWidget);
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

      // Search field, section headers and row parts are the shared widgets —
      // the page keeps no second implementation of any of them.
      expect(find.byType(QCopySearchField), findsOneWidget);
      expect(find.byType(QCopySectionHeader), findsNWidgets(2));
      expect(find.byType(QCopyTileBody), findsNWidgets(2));
      expect(find.byType(QCopyTileActionButton), findsNWidgets(4));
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

      expect(find.textContaining('Pinned'), findsOneWidget);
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
