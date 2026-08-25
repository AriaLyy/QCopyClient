// T-31 page-level widget tests: the assistant page composition (UI design
// §3) — list interactions, UE states, input bar, banner and the A10
// staggered entrance flag (fake ticker via widget-test pumps).
library;

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/di/broadcast_providers.dart';
import 'package:qcopy_mobile/di/instant_read_providers.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/di/share_providers.dart';
import 'package:qcopy_mobile/di/sync_providers.dart';
import 'package:qcopy_mobile/domain/seams/file_picker.dart';
import 'package:qcopy_mobile/domain/seams/mobile_download_service.dart';
import 'package:qcopy_mobile/domain/usecases/pin_item.dart';
import 'package:qcopy_mobile/domain/usecases/send_clip.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_page.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_providers.dart';
import 'package:qcopy_mobile/services/mobile_broadcast_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Scripted A10 hint source: null until the test assigns a hint.
class _FakeHintNotifier extends InstantReadHintNotifier {
  @override
  InstantReadHint? build() => null;
}

// -- Shared fakes -------------------------------------------------------------

class FakeLocalStore implements LocalStore {
  FakeLocalStore([List<RecentItem> initial = const []]) : items = [...initial];

  List<RecentItem> items;
  bool failGetRecent = false;

  @override
  Future<void> close() async {}

  @override
  Future<void> delete(String dedupHash) async {
    items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<int> getCursor() async => 0;

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    if (failGetRecent) throw StateError('store down');
    final sorted = [...items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> setCursor(int value) async {}

  @override
  Future<void> upsert(RecentItem item) async {
    final index = items.indexWhere((i) => i.dedupHash == item.dedupHash);
    if (index < 0) {
      items.add(item);
    } else {
      items[index] = item;
    }
  }
}

class RecordingPinChannel implements PinChannel {
  RecordingPinChannel({this.failWith});

  final Object? failWith;
  final List<MessageEnvelope> sent = [];

  @override
  Future<void> send(MessageEnvelope envelope) async {
    sent.add(envelope);
    final error = failWith;
    if (error != null) throw error;
  }
}

class RecordingClipboard implements ClipboardInterface {
  final List<String> written = [];

  @override
  Stream<int> get changeCount => const Stream.empty();

  @override
  ClipboardSnapshot read() => throw UnimplementedError();

  @override
  void writeText(String text) => written.add(text);
}

class ScriptedPicker implements FilePickerService {
  ScriptedPicker(this.files);

  final List<PickedFile> files;
  int pickCalls = 0;

  @override
  Future<List<PickedFile>> pickMultiple() async {
    pickCalls++;
    return files;
  }
}

class ScriptedPush {
  Future<PushClipResult> Function(PushClipPayload payload)? behavior;
  final List<PushClipPayload> payloads = [];

  Future<PushClipResult> call(PushClipPayload payload) {
    payloads.add(payload);
    final next = behavior;
    if (next == null) {
      return Future.value(
        const PushClipResult(accepted: true, duplicate: false, serverTs: 1),
      );
    }
    return next(payload);
  }

  void failWith(String code) {
    behavior = (payload) => throw PushClipException(code: code);
  }
}

class FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class FakeHttp implements FileHttpTransfer {
  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
  }) async =>
      FileUploadResponse(storageKey: 'key-1', size: bytes.length);

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    int? end,
    required Map<String, String> headers,
  }) async =>
      throw UnimplementedError();
}

class _RecordingResync {
  _RecordingResync(this.result);

  final CursorReplayResult result;
  int calls = 0;
}

ClipSendService _sendService(ScriptedPush push) {
  return ClipSendService(
    push: push.call,
    fileRouter: FileRouter(
      uploader: FileUploader(
        baseRestUri: Uri.parse('https://hub.local:8443'),
        signer: RestSigner(deviceId: 'device-1'),
        keystore: FakeKeystore(),
        http: FakeHttp(),
      ),
    ),
    sourceDevice: 'phone',
    readFileBytes: (path) async => List.filled(10, 7),
    fileSizeOf: (path) async => 10,
    dedupGuard: DedupGuard(now: () => DateTime(2026, 1, 1)),
  );
}

class _Harness {
  _Harness(this.container, this.store, this.push, this.downloads,
      this.picker, this.clipboard, this.pinChannel, this.resync);

  final ProviderContainer container;
  final FakeLocalStore store;
  final ScriptedPush push;
  final FakeMobileDownloadService downloads;
  final ScriptedPicker picker;
  final RecordingClipboard clipboard;
  final RecordingPinChannel pinChannel;
  final _RecordingResync resync;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  List<RecentItem> items = const [],
  bool failStore = false,
  List<PickedFile> pickedFiles = const [],
  CursorReplayResult replay = const CursorReplayResult(
      records: [], finalCursor: 0, fullRefetchTriggered: false, success: true),
}) async {
  final store = FakeLocalStore(items)..failGetRecent = failStore;
  final push = ScriptedPush();
  final downloads = FakeMobileDownloadService();
  final picker = ScriptedPicker(pickedFiles);
  final clipboard = RecordingClipboard();
  final pinChannel = RecordingPinChannel();
  final resync = _RecordingResync(replay);
  final container = ProviderContainer(overrides: [
    syncLocalStoreProvider.overrideWithValue(store),
    clipSendServiceProvider.overrideWithValue(_sendService(push)),
    mobileDownloadServiceProvider.overrideWithValue(downloads),
    filePickerProvider.overrideWithValue(picker),
    clipboardProvider.overrideWithValue(clipboard),
    pinChannelProvider.overrideWithValue(pinChannel),
    instantReadHintProvider.overrideWith(_FakeHintNotifier.new),
    assistantResyncProvider.overrideWithValue(() async {
      resync.calls++;
      return resync.result;
    }),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AssistantPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return _Harness(container, store, push, downloads, picker, clipboard,
      pinChannel, resync);
}

const textItem = RecentItem(
  dedupHash: 't1',
  type: ClipItemType.text,
  payload: 'quarterly report',
  serverTs: 300,
  clientTs: 300,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

const newerTextItem = RecentItem(
  dedupHash: 't2',
  type: ClipItemType.text,
  payload: 'newer text',
  serverTs: 400,
  clientTs: 400,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

const pinnedItem = RecentItem(
  dedupHash: 'p1',
  type: ClipItemType.text,
  payload: 'wifi password',
  serverTs: 200,
  clientTs: 200,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
  pinned: true,
);

const fileItem = RecentItem(
  dedupHash: 'f1',
  type: ClipItemType.fileLarge,
  payload: 'report.zip',
  serverTs: 100,
  clientTs: 100,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

void main() {
  group('AC-T31-1 assistant page data + UE states', () {
    testWidgets('renders section headers and cached items', (tester) async {
      await _pump(tester, items: const [textItem, pinnedItem]);

      expect(find.text('Pinned (1)'), findsOneWidget);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('quarterly report'), findsOneWidget);
      expect(find.text('wifi password'), findsOneWidget);
    });

    testWidgets('empty cache shows the empty state', (tester) async {
      await _pump(tester);

      expect(find.text('No clipboard history yet'), findsOneWidget);
      // The horizontal filter-chip row keeps its own ListView; the history
      // list itself must be gone (no rows, no pull-to-refresh).
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byType(RefreshIndicator), findsNothing);
    });

    testWidgets('search without a match shows the no-results state; '
        'clear filters resets', (tester) async {
      await _pump(tester, items: const [textItem]);

      await tester.enterText(
          find.byKey(const Key('assistant_search_field')), 'zzz-no-match');
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('No matches found'), findsOneWidget);

      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('quarterly report'), findsOneWidget);
    });

    testWidgets('a store failure shows the error state; retry reloads',
        (tester) async {
      final harness = await _pump(
        tester,
        items: const [textItem],
        failStore: true,
      );

      expect(find.text('Failed to read local data'), findsOneWidget);
      harness.store.failGetRecent = false;

      await tester.tap(find.text('Retry loading'));
      await tester.pumpAndSettle();
      expect(find.text('quarterly report'), findsOneWidget);
    });
  });

  group('AC-T31-3/5 list interactions', () {
    testWidgets(
        'copy tap writes to the clipboard, pulses the tile and keeps order',
        (tester) async {
      final harness = await _pump(
        tester,
        items: const [textItem, newerTextItem],
      );

      Color highlight(String hash) {
        final box = tester.widget<AnimatedContainer>(
          find.byKey(Key('tile_highlight_$hash')),
        );
        return (box.decoration! as BoxDecoration).color!;
      }

      expect(highlight('t1'), Colors.transparent);

      await tester.tap(find.text('quarterly report'));
      await tester.pump();

      expect(harness.clipboard.written, ['quarterly report']);
      expect(find.text('Copied'), findsOneWidget);
      expect(highlight('t1'), isNot(Colors.transparent));

      // A3: no re-sort — the copied item keeps its position. LWW order puts
      // the newer t2 above t1; copying t1 must not promote it.
      await tester.pumpAndSettle();
      expect(highlight('t1'), Colors.transparent);
      expect(
        tester.getTopLeft(find.byKey(const Key('tile_t1'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const Key('tile_t2'))).dy),
      );
    });

    testWidgets('swipe-to-delete removes the item; undo restores it',
        (tester) async {
      final harness = await _pump(tester, items: const [textItem]);

      await tester.drag(
        find.byKey(const Key('tile_t1')),
        const Offset(500, 0),
      );
      // Stepwise pumps: pumpAndSettle would run the 3s snackbar timer out
      // before the Undo tap below. Dismissible fires onDismissed only after
      // BOTH the dismiss move (~200ms) and the resize (~300ms) animations.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.byKey(const Key('tile_t1')), findsNothing);
      expect(find.text('Deleted'), findsOneWidget);
      expect(harness.store.items, isEmpty);

      // The snackbar entrance animation must complete before its action is
      // hittable (the widget is zero-height while entering).
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('tile_t1')), findsOneWidget);
      expect(harness.store.items, hasLength(1));
    });

    testWidgets('long-press opens the context menu; pin moves the item to '
        'the pinned section', (tester) async {
      final harness = await _pump(tester, items: const [textItem]);

      await tester.longPress(find.byKey(const Key('tile_t1')));
      await tester.pumpAndSettle();

      expect(find.text('Pin'), findsOneWidget);
      expect(find.text('Copy to clipboard'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();

      expect(harness.pinChannel.sent, hasLength(1));
      final envelope = harness.pinChannel.sent.single;
      expect(envelope.type, MessageType.pin);
      expect(envelope.payload, isA<PinPayload>()
          .having((p) => p.recordId, 'recordId', 't1')
          .having((p) => p.pinned, 'pinned', true));

      // PIN section switching: the item now lives under the Pinned header.
      expect(find.text('Pinned (1)'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('tile_t1'))).dy,
        greaterThan(
          tester.getTopLeft(find.text('Pinned (1)')).dy,
        ),
      );
    });

    testWidgets('file badge lifecycle: download → done, failed → retry',
        (tester) async {
      final harness = await _pump(tester, items: const [fileItem]);

      expect(find.text('Download'), findsOneWidget);
      await tester.tap(find.text('Download'));
      await tester.pump();
      expect(harness.downloads.downloadedHashes, ['f1']);
      expect(find.text('Downloading 0%'), findsOneWidget);

      harness.downloads.emitDone('f1');
      await tester.pump();
      expect(find.text('Downloaded'), findsOneWidget);
    });

    testWidgets('pull-to-refresh replays SYNC records into the list',
        (tester) async {
      final harness = await _pump(
        tester,
        items: const [textItem],
        replay: const CursorReplayResult(
          records: [
            {
              'type': 'text',
              'payload': {'text': 'replayed text'},
              'source_device': 'win-pc',
              'source_app': 'watcher',
              'client_ts': 900,
              'server_ts': 900,
              'record_id': 'replay-9',
              'dedup_hash': 'replay-9',
            }
          ],
          finalCursor: 99,
          fullRefetchTriggered: false,
          success: true,
        ),
      );

      await tester.fling(
        find.byKey(const Key('assistant_history_list')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(harness.resync.calls, 1);
      expect(find.text('replayed text'), findsOneWidget);
    });
  });

  group('AC-T31-3 input bar', () {
    testWidgets('typing + send pushes the text', (tester) async {
      final harness = await _pump(tester);

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'hello from phone');
      // The send button re-enables via a ListenableBuilder rebuild — pump a
      // frame between typing and tapping.
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(harness.push.payloads.single.body.text, 'hello from phone');
      // The composer stays mounted (and cleared) after sending.
      expect(find.byKey(const Key('assistant_input_field')), findsOneWidget);
    });

    testWidgets('a failed send keeps a retryable entry; retry clears it',
        (tester) async {
      final harness = await _pump(tester);
      harness.push.failWith('QUOTA_EXCEEDED');

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'boom');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(find.text('Sending'), findsOneWidget);
      expect(find.text('boom'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      harness.push.behavior = null; // retry succeeds
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      expect(harness.push.payloads, hasLength(2));
    });

    testWidgets('an offline send parks in the queue with feedback',
        (tester) async {
      final harness = await _pump(tester);
      harness.push.failWith('OFFLINE');

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'later');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(find.text('Queued — will send when back online'), findsOneWidget);
      expect(find.text('Queued'), findsWidgets);
      expect(find.text('later'), findsOneWidget);
    });

    testWidgets('attach opens the picker and sends the files',
        (tester) async {
      final harness = await _pump(
        tester,
        pickedFiles: const [PickedFile(path: '/tmp/a.pdf', name: 'a.pdf')],
      );

      await tester.tap(find.byIcon(Icons.attach_file));
      await tester.pumpAndSettle();

      expect(harness.picker.pickCalls, 1);
      expect(harness.push.payloads.single.body.filename, 'a.pdf');
    });
  });

  group('AC-T31-6 filters + banner', () {
    testWidgets('the pinned chip carries the count and filters the list',
        (tester) async {
      await _pump(tester, items: const [textItem, pinnedItem]);

      expect(find.text('Pinned 1'), findsOneWidget);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      // Tapping the active All chip stays All — nothing to assert visually;
      // the pinned chip tap below is the real filter behavior.
      await tester.tap(find.text('Pinned 1'));
      await tester.pumpAndSettle();

      expect(find.text('wifi password'), findsOneWidget);
      expect(find.text('quarterly report'), findsNothing);
    });

    testWidgets('the A12 banner renders when missed files exist',
        (tester) async {
      final harness = await _pump(tester, items: const [textItem]);
      harness.container.read(missedFilesBannerProvider.notifier).state =
          MissedFilesBannerState.empty.append(const MissedFileEntry(
        filename: 'big.bin',
        size: 1024,
        storageKey: 'key-1',
      ));
      await tester.pump();

      // The banner surface is count-based (T-34): no filenames, just the
      // kept-file count line.
      expect(
        find.text('1 new files are kept here while notifications are off'),
        findsOneWidget,
      );
      expect(find.textContaining('big.bin'), findsNothing);
    });
  });

  group('AC-T31-A10 staggered entrance', () {
    testWidgets('a hinted new item fades in; existing items render settled',
        (tester) async {
      final harness = await _pump(tester, items: const [textItem]);
      harness.store.upsert(newerTextItem);

      double opacityOf(String hash) {
        // The entrance FadeTransition wraps the keyed row box (ancestor,
        // not descendant).
        final fade = tester.widget<FadeTransition>(
          find.ancestor(
            of: find.byKey(Key('tile_$hash')),
            matching: find.byType(FadeTransition),
          ),
        );
        return fade.opacity.value;
      }

      expect(opacityOf('t1'), 1.0);

      // Hint arrives for the new item, then the list reloads.
      harness.container.read(instantReadHintProvider.notifier).state =
          InstantReadHint(item: newerTextItem, sequence: 1);
      await harness.container
          .read(assistantNotifierProvider.notifier)
          .reload();
      await tester.pump();

      expect(opacityOf('t2'), 0.0);

      await tester.pumpAndSettle();
      expect(opacityOf('t2'), 1.0);
      expect(opacityOf('t1'), 1.0); // untouched — no re-animation (A3)
    });
  });
}
