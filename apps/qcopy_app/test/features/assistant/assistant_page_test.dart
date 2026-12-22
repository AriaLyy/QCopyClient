// T-31 (2026-10 chat redesign) page-level widget tests: the assistant page
// composition — history items rendered as CHAT BUBBLES (this device's sends
// right-aligned, others left), AppBar-hosted search + filter toggles, the
// chat composer ("+" send-entry sheet, removable attachment chips, resume
// draft fill), the A4 sending partition and the a11y semantics contract.
library;

import 'dart:async';
import 'dart:convert' show base64Decode;
import 'dart:io' show Directory, File, Platform;
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_app/core/shell/search_panel.dart'
    show kSearchPanelTag, openSearchPanel;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/domain/seams/file_opener.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/seams/nearby_share.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/open_clip.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart'
    show QCopyGlassDimens;
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_search_page.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Inert reader double: pins the instant-read graph so the page renders
/// without the Android clipboard seam (the composer's draft chain resolves
/// the reader at build time).
class _InertReader implements ResumeClipReader {
  @override
  Future<ResumeReadResult> readDraft() async =>
      const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
}

/// Scripted reader double for the draft-fill flow.
class _ScriptedReader implements ResumeClipReader {
  _ScriptedReader(this.result);

  final ResumeReadResult result;
  int calls = 0;

  @override
  Future<ResumeReadResult> readDraft() async {
    calls++;
    return result;
  }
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
    final sorted = [...items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));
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
  ScriptedPicker({this.files = const [], this.images = const []});

  final List<PickedFile> files;
  final List<PickedFile> images;
  int pickCalls = 0;
  int pickImageCalls = 0;

  /// Names handed to [saveFileAs] (download → save dialog); [saveResult]
  /// is what the dialog returns (null = cancelled, the default so download
  /// tests never depend on a dialog outcome).
  final List<String> saveAsNames = [];
  String? saveResult;

  @override
  Future<List<PickedFile>> pickMultiple() async {
    pickCalls++;
    return files;
  }

  @override
  Future<List<PickedFile>> pickImages() async {
    pickImageCalls++;
    return images;
  }

  @override
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  }) async {
    saveAsNames.add(fileName);
    return saveResult;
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
    void Function(int sent, int total)? onSendProgress,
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

/// Opener double: records the open requests without touching the platform
/// channel or the filesystem (real IO deadlocks the testWidgets zone).
class _RecordingOpenClip extends OpenClip {
  _RecordingOpenClip()
      : super(
          opener: const _NoopOpener(),
          resolveBaseDir: () async =>
              throw UnsupportedError('the recording double does no IO'),
        );

  /// Filenames handed to [openBytes] (inline / preview content).
  final List<String> openedBytes = [];

  /// `name|path` pairs handed to [openLocalFile] (downloaded content).
  final List<String> openedLocal = [];

  /// `name|path` pairs handed to [materialise] (the named copy a near-field
  /// share hands to the OS); [materialiseResult] is what the double returns.
  final List<String> materialised = [];

  /// `name|folder|length` tuples handed to [materialiseBytes].
  final List<String> materialisedBytes = [];
  String? materialiseResult = '/sandbox/qcopy_open/report.zip';

  /// What the "system" answers (false = no viewer / launch refused).
  bool ok = true;

  @override
  Future<bool> openBytes(List<int> bytes, {required String filename}) async {
    openedBytes.add(filename);
    return ok;
  }

  @override
  Future<bool> openLocalFile(String sourcePath,
      {required String filename}) async {
    openedLocal.add('$filename|$sourcePath');
    return ok;
  }

  @override
  Future<String?> materialise(String sourcePath,
      {required String filename, String? folder}) async {
    materialised.add('$filename|${folder ?? ''}|$sourcePath');
    return materialiseResult;
  }

  @override
  Future<String> materialiseBytes(List<int> bytes,
      {required String filename, String? folder}) async {
    materialisedBytes.add('$filename|${folder ?? ''}|${bytes.length}');
    return '/sandbox/qcopy_open/$filename';
  }
}

/// Near-field share double: records what the page handed to the system sheet
/// (Quick Share on Android, AirDrop on iOS) without touching the channel.
class _RecordingNearbyShare implements NearbyShare {
  /// Paths handed to [shareFile], in call order.
  final List<String> shared = [];

  /// What the OS answers (false = the sheet never opened).
  bool ok = true;

  @override
  Future<bool> shareFile(String path) async {
    shared.add(path);
    return ok;
  }
}

class _NoopOpener implements FileOpener {
  const _NoopOpener();

  @override
  Future<bool> open(String path) async => true;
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
  _Harness(this.container, this.store, this.push, this.downloads, this.picker,
      this.clipboard, this.pinChannel, this.resync);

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
  List<PickedFile> pickedImages = const [],
  ResumeClipReader? reader,
  SyncSessionConfig? sessionConfig,
  ImagePreviewStore? previews,
  OpenClip? openClip,
  NearbyShare? nearbyShare,
  // The host fact behind [isDesktopHostProvider]. Tests default to the
  // Android-tablet host: the shared clip menu must take the bottom-sheet
  // path the sheet assertions below pin (AC18). Upload-bar composer cases
  // force the desktop host (the P0-7 bar's PRD scope).
  bool desktopHost = false,
  // Tests run with the Android target platform, where the seam resolves the
  // real share_plus adapter; this forces the desktop arm (no share surface).
  bool shareSurfaceAbsent = false,
  // The shell mode injected via [QCopyShellScope] (B4: the shell band hides
  // the whole AppBar). Defaults to `none` — the unscoped, pre-shell pump
  // every legacy case runs on.
  QCopyShellMode shellMode = QCopyShellMode.none,
  // Mounts the stand-in for the phone shell's search circle (see [_app]) —
  // the phone flow, which has no AppBar search icon to tap.
  bool withSearchOpener = false,
  CursorReplayResult replay = const CursorReplayResult(
      records: [], finalCursor: 0, fullRefetchTriggered: false, success: true),
  // The delete-undo window (UI design §3: 3s). Shortened by the expiry test.
  Duration undoWindow = const Duration(seconds: 3),
  // Swap the mounted page (the dedicated mobile search page pumps
  // standalone — it is a pushed route, not shell chrome).
  Widget? home,
  // Extra container overrides (e.g. a never-ready store for loading states).
  List<Override> extraOverrides = const [],
}) async {
  final store = FakeLocalStore(items)..failGetRecent = failStore;
  final push = ScriptedPush();
  final downloads = FakeMobileDownloadService();
  final picker = ScriptedPicker(files: pickedFiles, images: pickedImages);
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
    syncLocalStoreProvider.overrideWithValue(store),
    assistantUndoWindowProvider.overrideWithValue(undoWindow),
    toggleFavoriteProvider.overrideWithValue(
      ToggleFavorite(localStore: store, ledger: ClipLedger()),
    ),
    outboxSyncProvider.overrideWithValue(_RecordingOutbox(store)),
    isDesktopHostProvider.overrideWithValue(desktopHost),
    resumeClipReaderProvider.overrideWithValue(reader ?? _InertReader()),
    if (sessionConfig != null)
      loadedSessionConfigProvider.overrideWith((ref) => sessionConfig),
    if (previews != null) imagePreviewStoreProvider.overrideWithValue(previews),
    if (openClip != null) openClipProvider.overrideWithValue(openClip),
    if (nearbyShare != null)
      nearbyShareProvider.overrideWithValue(nearbyShare)
    else if (shareSurfaceAbsent)
      nearbyShareProvider.overrideWithValue(null),
    assistantResyncProvider.overrideWithValue(() async {
      resync.calls++;
      return resync.result;
    }),
    ...extraOverrides,
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(_app(container,
      shellMode: shellMode,
      withSearchOpener: withSearchOpener,
      home: home));
  await tester.pump();
  await tester.pump();
  return _Harness(
      container, store, push, downloads, picker, clipboard, pinChannel, resync);
}

/// The test app around the chat page: the SmartDialog host the search popup
/// needs, the shell band ([QCopyShellScope]) and — for the phone flow — a
/// stand-in for the shell's search-circle entry path (the rail / shortcut
/// calls `openSearchPanel(ref)` from its own ref; [_SearchOpener] makes that
/// identical call). [home] swaps the mounted page (the dedicated mobile
/// search page pumps standalone — it is a route, not shell chrome).
Widget _app(
  ProviderContainer container, {
  QCopyShellMode shellMode = QCopyShellMode.none,
  bool withSearchOpener = false,
  Widget? home,
}) =>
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
        // The assistant search popup is a SmartDialog — same host the app
        // shell mounts.
        navigatorObservers: [FlutterSmartDialog.observer],
        builder: FlutterSmartDialog.init(),
        home: home ??
            QCopyShellScope(
              mode: shellMode,
              child: withSearchOpener
                  ? Stack(
                      children: const [
                        AssistantPage(),
                        Positioned(
                          left: 12,
                          bottom: 160,
                          child: Material(
                            color: Colors.transparent,
                            child: _SearchOpener(),
                          ),
                        ),
                      ],
                    )
                  : const AssistantPage(),
            ),
      ),
    );

/// A stand-in for the desktop/tablet entries that call `openSearchPanel`
/// (the rail field, the shortcut, the AppBar toggle): same call, own ref.
/// The PHONE entry is different now — the shell's search circle pushes the
/// dedicated search page (2026-12-22) — so the panel tests below exercise
/// the tablet/desktop contract only.
class _SearchOpener extends ConsumerWidget {
  const _SearchOpener();

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
        key: const Key('test_search_opener'),
        onPressed: () => unawaited(openSearchPanel(ref)),
        icon: const Icon(Icons.search),
      );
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

const imageItem = RecentItem(
  dedupHash: 'i1',
  type: ClipItemType.image,
  payload: 'IMG_0001.png',
  serverTs: 150,
  clientTs: 150,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

const mineItem = RecentItem(
  dedupHash: 'm1',
  type: ClipItemType.text,
  payload: 'sent from this phone',
  serverTs: 500,
  clientTs: 500,
  sourceDevice: 'phone-9',
  sourceApp: 'watcher',
);

/// Local-first row: captured while UNPAIRED — the watcher / send pipeline
/// stamps the [kLocalUnpairedDeviceId] marker (the hub overwrites it with
/// the authenticated id once pairing exists).
const unpairedLocalItem = RecentItem(
  dedupHash: 'u1',
  type: ClipItemType.text,
  payload: 'copied before pairing',
  serverTs: 450,
  clientTs: 450,
  sourceDevice: kLocalUnpairedDeviceId,
  sourceApp: 'qcopy_app',
);

/// Records flush requests; nothing leaves the device in these tests.
class _RecordingOutbox extends OutboxSync {
  _RecordingOutbox(LocalStore store)
      : super(
          localStore: store,
          ledger: ClipLedger(),
          transport: _NeverTransport(),
          removeItem: RemoveItem(localStore: store, ledger: ClipLedger()),
        );

  int flushes = 0;

  @override
  Future<OutboxFlushReport> flush() async {
    flushes++;
    return const OutboxFlushReport();
  }
}

class _NeverTransport implements ControlTransport {
  @override
  bool get isOnline => false;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) async =>
      null;
}

void main() {
  group('chat stream rendering (2026-10 redesign)', () {
    /// Reads the chat-alignment flag of the bubble rendering [hash] — the
    /// shared row carries it as [QCopyItemRow.direction].
    bool isMine(WidgetTester tester, String hash) =>
        tester
            .widget<QCopyItemRow>(
              find.ancestor(
                of: find.byKey(Key('bubble_$hash')),
                matching: find.byType(QCopyItemRow),
              ),
            )
            .direction ==
        QCopyItemDirection.mine;

    testWidgets(
        'renders every history item as a chat bubble; an unloaded '
        'session config degrades every bubble to "other device" (left)',
        (tester) async {
      await _pump(tester, items: const [textItem, pinnedItem]);

      expect(find.text('quarterly report'), findsOneWidget);
      expect(find.text('wifi password'), findsOneWidget);
      expect(find.byKey(const Key('bubble_t1')), findsOneWidget);
      expect(find.byKey(const Key('bubble_p1')), findsOneWidget);

      // No session config in this harness → deviceId null → nothing is
      // "mine" (the page never crashes on the unloaded config).
      expect(isMine(tester, 't1'), isFalse);
      expect(isMine(tester, 'p1'), isFalse);
    });

    // Regression (2026-10-18): every remote receipt overflowed on the phone.
    // The 800x600 default test surface hides narrow-layout breakage, so the
    // transcript gets pinned to a real phone width here.
    testWidgets('received rows lay out clean at phone width', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester,
          items: const [textItem, newerTextItem, imageItem, fileItem]);

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'alignment rule: this device\'s sends align right, other '
        'devices\' items align left', (tester) async {
      await _pump(
        tester,
        items: const [textItem, mineItem],
        sessionConfig: const SyncSessionConfig(
            deviceId: 'phone-9', host: 'hub.local', port: 8443),
      );

      expect(isMine(tester, 'm1'), isTrue, reason: 'own sends align right');
      expect(isMine(tester, 't1'), isFalse, reason: 'other devices align left');
    });

    // Regression (2026-11 user report: 离线的消息在左边): local-first rows
    // captured before pairing carry the unpaired marker, not a hub-issued
    // device id — they are STILL this device's own messages and must align
    // right, paired or not.
    testWidgets(
        'alignment rule: unpaired local-first copies align right even '
        'with no session config (本地的消息永远在右边)', (tester) async {
      // No session config at all — the exact unpaired desktop state.
      await _pump(tester, items: const [textItem, unpairedLocalItem]);

      expect(isMine(tester, 'u1'), isTrue,
          reason: 'unpaired local captures are this device\'s own sends');
      expect(isMine(tester, 't1'), isFalse,
          reason: 'other devices\' rows still align left');
    });

    testWidgets(
        'alignment rule: the unpaired marker stays right after pairing '
        '(marker never collides with a hub-issued id)', (tester) async {
      await _pump(
        tester,
        items: const [mineItem, unpairedLocalItem],
        sessionConfig: const SyncSessionConfig(
            deviceId: 'phone-9', host: 'hub.local', port: 8443),
      );

      expect(isMine(tester, 'u1'), isTrue,
          reason: 'pre-pairing local rows keep their own-side alignment');
      expect(isMine(tester, 'm1'), isTrue,
          reason: 'hub-issued own rows align right');
    });

    testWidgets('the bubble meta line carries the time only — no device id',
        (tester) async {
      await _pump(tester, items: const [textItem]);

      final meta = tester.widget<Text>(find.byKey(const Key('bubble_meta_t1')));
      expect(meta.data, isNot(contains('win-pc')));
      expect(meta.data, matches(RegExp(r'^(\d{2}-\d{2} )?\d{2}:\d{2}$')));
    });

    testWidgets('image items render the persisted preview in the stream',
        (tester) async {
      // Memory-only store (a throwing base-dir resolver): real file IO in a
      // testWidgets FakeAsync zone would deadlock; persistence is covered by
      // the store unit tests.
      final previews = ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );
      await previews.write(
          'i1',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
            '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          ));

      await _pump(tester, items: const [imageItem], previews: previews);

      expect(find.byType(Image), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsNothing);
      // 2026-12 用户要求「图片不需要展示文件名」: 真图自解释,文件名说明
      // 不再渲染。
      expect(find.text('IMG_0001.png'), findsNothing);
    });

    testWidgets(
        'REGRESSION: a page rebuild keeps the same picture (the preview is '
        'not decoded again)', (tester) async {
      // 2026-12-20: the bubble's row data COPIED the preview bytes on every
      // build (`Uint8List.fromList`). A fresh buffer is a fresh MemoryImage
      // and a fresh image-cache key, so the picture went back through decode
      // on every rebuild of the page — on the phone on every keyboard-inset
      // step while the bubble was in view.
      final previews = ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );
      await previews.write(
          'i1',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
            '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          ));
      await _pump(tester,
          items: const [imageItem],
          previews: previews,
          shellMode: QCopyShellMode.mobile);
      final before = tester.widget<Image>(find.byType(Image)).image;

      // Keyboard inset steps: the page rebuilds, the stored bytes do not
      // change — the widget must keep resolving the SAME image.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 120);
      await tester.pump();

      final after = tester.widget<Image>(find.byType(Image)).image;
      expect(after, equals(before),
          reason: 'a rebuilt page must hand the Image the same provider');
    });

    testWidgets(
        'the no-preview placeholder keeps the filename as the only '
        'identification', (tester) async {
      // A fresh store without bytes for i1 — the honest degradation path.
      final previews = ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );
      await _pump(tester, items: const [imageItem], previews: previews);

      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.text('IMG_0001.png'), findsOneWidget,
          reason: '占位块没有图片内容,文件名是唯一辨识,保留');
    });

    testWidgets(
        'a successful send appears on the right at once (BR-M04 '
        'local echo — the hub never echoes back)', (tester) async {
      // The upload-bar composer is a desktop/tablet surface (P0-7 scope) —
      // force the desktop host for every「上传」-button case.
      final harness = await _pump(
        tester,
        desktopHost: true,
        sessionConfig: const SyncSessionConfig(
            deviceId: 'phone', host: 'hub.local', port: 8443),
      );

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'sent by me');
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant_upload_button')));
      await tester.pumpAndSettle();

      final hash = harness.container
          .read(assistantNotifierProvider)
          .value!
          .items
          .single
          .dedupHash;
      expect(find.text('sent by me'), findsOneWidget);
      expect(find.byKey(Key('bubble_$hash')), findsOneWidget);
      expect(isMine(tester, hash), isTrue);
      // Mirrored into the cache, so the bubble is still there after a restart.
      expect(harness.store.items.single.payload, 'sent by me');
    });

    testWidgets('empty cache shows the empty state (no list chrome)',
        (tester) async {
      await _pump(tester);

      expect(find.text('No clipboard history yet'), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
    });

    testWidgets(
        'chat order: newest message sits at the bottom of the '
        'transcript and copy never re-sorts (A3)', (tester) async {
      final harness = await _pump(
        tester,
        items: const [textItem, newerTextItem],
      );

      // Reversed chat list: index 0 (the newest, t2) renders at the bottom.
      expect(
        tester.getTopLeft(find.byKey(const Key('bubble_t2'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const Key('bubble_t1'))).dy),
      );

      // Copy the OLDER bubble from the meta line (the selectable text region
      // owns in-text gestures): order must not change.
      await tester.tap(find.byKey(const Key('bubble_meta_t1')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(harness.clipboard.written, ['quarterly report']);
      expect(
        tester.getTopLeft(find.byKey(const Key('bubble_t2'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const Key('bubble_t1'))).dy),
      );
    });

    testWidgets(
        'chat order: a favorited item keeps its conversation position '
        '(2026-12-07 用户决定:收藏的条目不要置顶)', (tester) async {
      // p1 is the OLDEST row and the only favorited one. The transcript
      // must not pull it out of chronological order: oldest at the top,
      // newest at the bottom, favorite or not.
      await _pump(
        tester,
        items: const [pinnedItem, textItem, newerTextItem],
      );

      expect(
        tester.getTopLeft(find.byKey(const Key('bubble_p1'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('bubble_t1'))).dy),
        reason: 'favorited p1 (oldest) stays above t1, not at the latest end',
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('bubble_t1'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('bubble_t2'))).dy),
      );
    });
  });

  group('AC-T31-1 assistant page data + UE states', () {
    testWidgets(
        'the AppBar search icon opens the SmartDialog popup; a '
        'non-matching query filters the stream, the close button restores it',
        (tester) async {
      final harness = await _pump(tester, items: const [textItem]);

      // No inline field any more — the search only exists inside the popup.
      expect(find.byKey(const Key('assistant_search_field')), findsNothing);
      await tester.tap(find.byKey(const Key('assistant_search_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant_search_field')), findsOneWidget);

      await tester.enterText(
          find.byKey(const Key('assistant_search_field')), 'zzz-no-match');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.text('No matches found'), findsOneWidget);

      await tester.tap(find.byKey(const Key('assistant_search_dialog_close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('assistant_search_field')), findsNothing);
      expect(find.text('quarterly report'), findsOneWidget);
      // The close button ENDS the search: the query the dialog owned is
      // cleared on the way out — no invisible filter left over the stream.
      // (Putting the panel away with a mask tap / the back key keeps it on a
      // touch host — the group below.)
      expect(
        harness.container.read(assistantNotifierProvider).value!.activeQuery,
        isEmpty,
      );
    });

    testWidgets(
        'a mask tap puts the search popup away and keeps the query '
        '(touch host)', (tester) async {
      final harness =
          await _pump(tester, items: const [textItem, newerTextItem]);

      await tester.tap(find.byKey(const Key('assistant_search_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('assistant_search_field')), 'quarterly');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      // Tap the far bottom of the page — outside the top-anchored card.
      await tester.tapAt(const Offset(200, 560));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('assistant_search_field')), findsNothing);
      // 2026-12-21 用户反馈「搜索到东西后，点击空白区域关闭弹窗，搜索结果
      // 又被清空回退了」: hiding the panel is not ending the search.
      expect(
        harness.container.read(assistantNotifierProvider).value!.activeQuery,
        'quarterly',
      );
      expect(find.byKey(const Key('bubble_t1')), findsOneWidget);
      expect(find.byKey(const Key('bubble_t2')), findsNothing,
          reason: 'the stream stays filtered by the kept query');
    });

    testWidgets('a desktop host still resets the query on a mask tap',
        (tester) async {
      // flutter_smart_dialog debounces a mask tap (500ms) on the WALL CLOCK,
      // in a process-wide table: step past the previous case's tap.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 540)),
      );
      final harness = await _pump(
          tester, items: const [textItem, newerTextItem], desktopHost: true);

      await tester.tap(find.byKey(const Key('assistant_search_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('assistant_search_field')), 'quarterly');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bubble_t2')), findsNothing);

      await tester.tapAt(const Offset(200, 560));
      await tester.pumpAndSettle();

      // No soft keyboard there: the dialog gone means the search is over.
      expect(
        harness.container.read(assistantNotifierProvider).value!.activeQuery,
        isEmpty,
      );
      expect(find.byKey(const Key('bubble_t2')), findsOneWidget);
    });

    // 2026-12-20 用户反馈「搜索中，输入文字后，再隐藏输入框特别慢特别卡」.
    // The device recording showed the sequence: the keyboard was dismissed
    // while the search popup was up, the popup was closed — and the keyboard
    // slid back in by itself, because Flutter hands focus back to the last
    // focused node of the scope (the chat composer, tapped once earlier)
    // when the popup's field is removed. On a touch host the popup therefore
    // releases the keyboard on its way out, through every dismissal path.
    group('closing the search popup never raises the soft keyboard', () {
      Iterable<EditableText> focusedFields(WidgetTester tester) => tester
          .widgetList<EditableText>(find.byType(EditableText))
          .where((field) => field.focusNode.hasFocus);

      /// The composer holds the focus history (it was used before the
      /// search), then the search popup opens over it with a typed query.
      Future<void> searchOverUsedComposer(WidgetTester tester,
          {bool desktopHost = false}) async {
        // flutter_smart_dialog debounces a dialog's opening (300ms) and its
        // mask tap (500ms) on the WALL CLOCK, in a process-wide table: the
        // cases above run faster than that in real time, so step past both
        // windows before this case opens its own popup.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 540)),
        );
        await _pump(tester,
            items: const [textItem], desktopHost: desktopHost);
        await tester.tap(find.byKey(const Key('assistant_input_field')));
        await tester.pump();
        expect(focusedFields(tester), hasLength(1),
            reason: 'the composer is the last focused field');

        await tester.tap(find.byKey(const Key('assistant_search_toggle')));
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const Key('assistant_search_field')), 'quarterly');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<EditableText>(find.descendant(
                  of: find.byKey(const Key('assistant_search_field')),
                  matching: find.byType(EditableText)))
              .focusNode
              .hasFocus,
          isTrue,
          reason: 'the search field owns the focus',
        );
      }

      testWidgets('close button: no field is focused afterwards',
          (tester) async {
        await searchOverUsedComposer(tester);

        await tester
            .tap(find.byKey(const Key('assistant_search_dialog_close')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('assistant_search_field')), findsNothing);
        expect(focusedFields(tester), isEmpty,
            reason: 'the composer must not take the focus back');
      });

      testWidgets('mask tap: no field is focused afterwards',
          (tester) async {
        await searchOverUsedComposer(tester);

        // The far bottom of the page — outside the top-anchored card.
        await tester.tapAt(const Offset(200, 560));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('assistant_search_field')), findsNothing);
        expect(focusedFields(tester), isEmpty,
            reason: 'the composer must not take the focus back');
      });

      testWidgets('back: no field is focused afterwards', (tester) async {
        await searchOverUsedComposer(tester);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('assistant_search_field')), findsNothing);
        expect(focusedFields(tester), isEmpty,
            reason: 'the composer must not take the focus back');
      });

      testWidgets(
          'a desktop host keeps the focus hand-back (no soft keyboard '
          'there: typing resumes where it left off)', (tester) async {
        await searchOverUsedComposer(tester, desktopHost: true);

        await tester
            .tap(find.byKey(const Key('assistant_search_dialog_close')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('assistant_search_field')), findsNothing);
        expect(focusedFields(tester), hasLength(1));
        expect(
          tester
              .widget<EditableText>(find.descendant(
                  of: find.byKey(const Key('assistant_input_field')),
                  matching: find.byType(EditableText)))
              .focusNode
              .hasFocus,
          isTrue,
        );
      });
    });

    // 2026-12-21 用户反馈「手机端还存在一个，搜索到东西后，点击空白区域关闭
    // 弹窗，搜索结果又被清空回退了」.
    //
    // The panel's `onDismiss` reset the query on EVERY close path — a
    // desktop-era rule (the field is gone with the dialog, so a filter nobody
    // can see would leave the stream looking empty). On a phone the keyboard
    // and the panel cover half the screen: tapping the blank area means "put
    // them away, let me look at the results". On a touch host only the
    // explicit close button ends the search; the results otherwise stay,
    // and never outlive the chat page that was searched.
    group('a dismissed search panel keeps its results on a touch host', () {
      const opener = Key('test_search_opener');
      final field = find.byKey(const Key('assistant_search_field'));
      final close = find.byKey(const Key('assistant_search_dialog_close'));
      Finder bubble(String hash) => find.byKey(Key('bubble_$hash'));

      /// Steps past flutter_smart_dialog's WALL-CLOCK debounces (process
      /// wide): the 500ms mask-tap window of the case before, and the one
      /// between two openings.
      Future<void> pastDebounces(WidgetTester tester) => tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 540)));

      /// The phone: touch host, FR-3 mobile shell band, search circle mounted,
      /// on a phone-sized window (the panel picks its skin from the window
      /// width — it renders above the shell, where the scope is invisible).
      Future<_Harness> pumpPhone(WidgetTester tester) async {
        await pastDebounces(tester);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        return _pump(
          tester,
          items: const [textItem, newerTextItem],
          shellMode: QCopyShellMode.mobile,
          withSearchOpener: true,
        );
      }

      /// The panel field's text (the contract key sits on either skin's
      /// widget, so read the one EditableText underneath it).
      String fieldText(WidgetTester tester) => tester
          .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)))
          .controller
          .text;

      /// …and its caret offset.
      int? fieldCaret(WidgetTester tester) => tester
          .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)))
          .controller
          .selection
          .baseOffset;

      /// Search circle → type [query] → the stream shows the match only.
      Future<void> searchFor(WidgetTester tester, String query) async {
        await tester.tap(find.byKey(opener));
        await tester.pumpAndSettle();
        expect(field, findsOneWidget, reason: 'the panel is up');
        expect(find.byKey(const Key('assistant_search_panel')), findsOneWidget,
            reason: 'the phone skin (kit `.g.sp.mob`)');
        await tester.enterText(field, query);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(bubble('t1'), findsOneWidget);
        expect(bubble('t2'), findsNothing, reason: 'filtered by "$query"');
      }

      String activeQuery(_Harness harness) => harness.container
          .read(assistantNotifierProvider)
          .value!
          .activeQuery;

      /// Taps the blank area below the panel — outside the top-anchored card.
      Future<void> tapBlank(WidgetTester tester) async {
        await tester.tapAt(const Offset(200, 560));
        await tester.pumpAndSettle();
      }

      /// Runs one phone case and closes the panel before handing over: a
      /// case that ends with the panel up — passing or failing — would leave
      /// it in flutter_smart_dialog's process-wide queue, and every later
      /// case's `openSearchPanel` would then be a silent no-op.
      Future<void> phoneCase(
        WidgetTester tester,
        Future<void> Function(_Harness harness) body,
      ) async {
        final harness = await pumpPhone(tester);
        try {
          await body(harness);
        } finally {
          if (SmartDialog.checkExist(tag: kSearchPanelTag)) {
            // Not awaited: the dismiss Future completes when the fade-out
            // has run its course, and only the pump below advances it.
            unawaited(SmartDialog.dismiss<void>(tag: kSearchPanelTag));
            await tester.pumpAndSettle();
          }
        }
      }

      testWidgets(
          'REGRESSION: a tap on the blank area hides the panel and keeps the '
          'results',
          (tester) => phoneCase(tester, (harness) async {
            await searchFor(tester, 'quarterly');

            await tapBlank(tester);

            expect(field, findsNothing, reason: 'the panel is gone');
            expect(bubble('t1'), findsOneWidget, reason: 'the result stays');
            expect(bubble('t2'), findsNothing,
                reason: 'the stream is still filtered by the query');
            expect(activeQuery(harness), 'quarterly');
          }));

      testWidgets(
          'reopening the panel shows the query the results are filtered by',
          (tester) => phoneCase(tester, (_) async {
        await searchFor(tester, 'quarterly');
        await tapBlank(tester);

        await pastDebounces(tester);
        await tester.tap(find.byKey(opener));
        await tester.pumpAndSettle();

        expect(fieldText(tester), 'quarterly',
            reason: 'an empty field over a filtered stream cannot be edited '
                'back into shape');
        expect(fieldCaret(tester), 'quarterly'.length,
            reason: 'typing continues after the query');
      }));

      testWidgets('the close button is what ends the search',
          (tester) => phoneCase(tester, (harness) async {
        await searchFor(tester, 'quarterly');

        await tester.tap(close);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();

        expect(field, findsNothing);
        expect(bubble('t1'), findsOneWidget);
        expect(bubble('t2'), findsOneWidget,
            reason: 'the whole transcript is back');
        expect(activeQuery(harness), isEmpty);
      }));

      testWidgets(
          'the back key hides the panel and keeps the results as well '
          '(it is a dismissal, not the close button)',
          (tester) => phoneCase(tester, (harness) async {
        await searchFor(tester, 'quarterly');

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(field, findsNothing, reason: 'the panel is gone');
        expect(bubble('t1'), findsOneWidget);
        expect(bubble('t2'), findsNothing);
        expect(activeQuery(harness), 'quarterly');
      }));
    });

    // 2026-12-22 用户决定「移动端增加专门的搜索页面处理搜索」: the phone's
    // search moved off the floating panel into a dedicated pushed page (kit
    // `S.pg === 'search'`). The results are the page's OWN list — entering
    // it never filters the chat stream, and the query dies with the page
    // (× or back), so there is no kept filter to indicate and no dismissal
    // semantics to explain.
    group('the dedicated mobile search page', () {
      final field = find.byKey(const Key('assistant_search_field'));
      final pageClose = find.byKey(const Key('assistant_search_page_close'));
      Finder resultRow(String hash) => find.byKey(Key('search_result_$hash'));

      Future<_Harness> pumpSearchPage(WidgetTester tester,
              {List<RecentItem> items = const []}) =>
          _pump(tester, items: items, home: const AssistantSearchPage());

      testWidgets('an empty query shows the bare page (field, no list)',
          (tester) async {
        await pumpSearchPage(tester, items: const [textItem, newerTextItem]);

        expect(field, findsOneWidget);
        expect(resultRow('t1'), findsNothing);
        expect(resultRow('t2'), findsNothing);
        expect(find.text('1 result'), findsNothing);
      });

      testWidgets('a query lists matches with the count in the field row',
          (tester) async {
        await pumpSearchPage(tester, items: const [textItem, newerTextItem]);

        await tester.enterText(field, 'quarterly');
        // Past the query's 200ms debounce (the skeleton holds until then).
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();

        expect(find.text('1 result'), findsOneWidget,
            reason: 'kit `.sp-cnt`: the count rides the field row');
        expect(find.text('quarterly report'), findsOneWidget,
            reason: 'the match, as its own result row');
        expect(resultRow('t2'), findsNothing);
      });

      testWidgets(
          'pinned matches group under favorites, the rest under recent',
          (tester) async {
        await pumpSearchPage(tester, items: const [textItem, pinnedItem]);

        await tester.enterText(field, 'r'); // matches both payloads
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();

        expect(find.text('Favorites'), findsOneWidget);
        expect(find.text('Recent'), findsOneWidget);
        expect(
          tester.getTopLeft(resultRow('p1')).dy,
          lessThan(tester.getTopLeft(resultRow('t1')).dy),
          reason: 'the pinned group lists first',
        );
        expect(find.text('2 results'), findsOneWidget);
      });

      testWidgets('tapping a text result copies it and says so',
          (tester) async {
        final harness = await pumpSearchPage(tester, items: const [textItem]);

        await tester.enterText(field, 'quarterly');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        await tester.tap(resultRow('t1'));
        await tester.pump();
        await tester.pump();

        expect(harness.clipboard.written, ['quarterly report']);
        expect(find.text('Copied'), findsOneWidget);
      });

      testWidgets('a non-matching query shows the no-match copy',
          (tester) async {
        await pumpSearchPage(tester, items: const [textItem]);

        await tester.enterText(field, 'zzz-nothing');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();

        expect(find.text('No matches found'), findsOneWidget);
        expect(find.text('0 results'), findsOneWidget);
      });

      testWidgets('the close button pops the page', (tester) async {
        await pumpSearchPage(tester, items: const [textItem]);

        await tester.tap(pageClose);
        await tester.pumpAndSettle();

        expect(find.byType(AssistantSearchPage), findsNothing);
      });

      // 2026-12-22 用户要求「搜索页面你需要做骨骼屏动效」: the skeleton rule
      // (决策④ 列表加载必须有骨架屏、占满列表高度) covers the search page —
      // while the store loads AND through the query's debounce window.
      testWidgets('the skeleton fills the page while the store loads',
          (tester) async {
        await _pump(
          tester,
          home: const AssistantSearchPage(),
          extraOverrides: [
            // Never ready: the notifier stays in AsyncLoading.
            assistantStoreReadyProvider.overrideWith(
                (ref) => Completer<LocalStore>().future),
          ],
        );

        expect(find.byKey(const Key('mobile_search_skeleton')),
            findsOneWidget);
        expect(find.byKey(const Key('assistant_search_field')),
            findsOneWidget,
            reason: 'the field is up while the list loads');
      });

      testWidgets(
          'typing holds the skeleton through the debounce, then results land',
          (tester) async {
        await pumpSearchPage(tester, items: const [textItem, newerTextItem]);

        await tester.enterText(field, 'quarterly');
        await tester.pump();

        expect(find.byKey(const Key('mobile_search_skeleton')),
            findsOneWidget,
            reason: 'the applied query lags the field by the 200ms debounce');
        expect(resultRow('t1'), findsNothing);

        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();

        expect(find.byKey(const Key('mobile_search_skeleton')), findsNothing);
        expect(resultRow('t1'), findsOneWidget);
        expect(find.text('1 result'), findsOneWidget);
      });

      testWidgets('clearing the query empties the list at once (no skeleton)',
          (tester) async {
        await pumpSearchPage(tester, items: const [textItem]);

        await tester.enterText(field, 'quarterly');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        expect(resultRow('t1'), findsOneWidget);

        await tester.enterText(field, '');
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const Key('mobile_search_skeleton')), findsNothing,
            reason: 'clearing is applied immediately');
        expect(resultRow('t1'), findsNothing);
      });
    });

    testWidgets('the TitleBar carries the status dot and no wordmark',
        (tester) async {
      await _pump(tester, items: const [textItem]);

      expect(find.byKey(const Key('titlebar_status_dot')), findsOneWidget);
      expect(find.byKey(const Key('connection_strip')), findsNothing);
      expect(find.text('QCopy'), findsNothing);

      // The dot is the drawer entry (retry / re-pair live there).
      await tester.tap(find.byKey(const Key('connection_dot_button')));
      await tester.pumpAndSettle();
      expect(find.text('Connection details'), findsOneWidget);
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

  group('bubble interactions (copy / swipe-delete / pin / downloads)', () {
    testWidgets('copy tap writes to the clipboard and pulses the bubble',
        (tester) async {
      final harness = await _pump(
        tester,
        items: const [textItem],
      );

      Color highlight(String hash) {
        final box = tester.widget<AnimatedContainer>(
          find.byKey(Key('bubble_highlight_$hash')),
        );
        return (box.decoration! as BoxDecoration).color!;
      }

      expect(highlight('t1'), Colors.transparent);

      // The meta line sits inside the bubble gesture but outside the
      // SelectionArea, so the whole-bubble tap fires.
      await tester.tap(find.byKey(const Key('bubble_meta_t1')));
      await tester.pump();

      expect(harness.clipboard.written, ['quarterly report']);
      expect(find.text('Copied'), findsOneWidget);
      expect(highlight('t1'), isNot(Colors.transparent));

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(highlight('t1'), Colors.transparent);
    });

    testWidgets(
        'tapping an image bubble opens the in-app fullscreen viewer '
        'from the local preview (AC-T31-2, 2026-10 viewer)', (tester) async {
      final previews = ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );
      await previews.write(
          'i1',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
            '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          ));
      final opener = _RecordingOpenClip();
      final harness = await _pump(
        tester,
        items: const [imageItem],
        previews: previews,
        openClip: opener,
      );

      // The caption is gone (2026-12: 图片不展示文件名) — tap the picture.
      await tester.tap(find.byType(Image));
      await tester.pump();
      await tester.pump();

      // The picture is already local → the fullscreen viewer opens on it
      // (the OS viewer route is gone), and the text-only clipboard is never
      // touched.
      expect(find.byType(ImageViewerPage), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(opener.openedBytes, isEmpty);
      expect(harness.clipboard.written, isEmpty);

      // Closing hands control back to the chat.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerPage), findsNothing);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    /// Taps a file bubble (which opens its action sheet) and one tile of it.
    Future<void> tapFileSheetTile(WidgetTester tester, IconData tile) async {
      await tester.tap(find.byKey(const Key('bubble_meta_f1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(tile));
      await tester.pump();
      await tester.pump();
    }

    testWidgets(
        'an image-shaped FILE clip (a clipboard-image delivered as a file) '
        'still opens the in-app viewer on tap', (tester) async {
      // Regression (2026-10-21): routing every file clip to the action sheet
      // swallowed the viewer for the clips that RENDER as a picture.
      final pictureFile = RecentItem(
        dedupHash: 'pf1',
        type: ClipItemType.fileSmall,
        payload: const FileMetadata(
          filename: 'clipboard-image.png',
          mime: 'image/png',
          size: 68,
          storageKey: 'sk-pf1',
        ).encodePayload(),
        serverTs: 120,
        clientTs: 120,
        sourceDevice: 'win-pc',
        sourceApp: 'watcher',
      );
      final previews = ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );
      await previews.write(
          'pf1',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
            '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          ));
      await _pump(
        tester,
        items: [pictureFile],
        previews: previews,
        openClip: _RecordingOpenClip(),
        nearbyShare: _RecordingNearbyShare(),
      );

      // The viewer animates on open (photo_view) — pump frames, don't settle.
      // 2026-12: the caption is gone; tap the picture itself.
      await tester.tap(find.byType(Image));
      await tester.pump();
      await tester.pump();

      expect(find.byType(ImageViewerPage), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('long-pressing that same clip offers the sheet with 隔空分享',
        (tester) async {
      final pictureFile = RecentItem(
        dedupHash: 'pf1',
        type: ClipItemType.fileSmall,
        payload: const FileMetadata(
          filename: 'clipboard-image.png',
          mime: 'image/png',
          size: 68,
          storageKey: 'sk-pf1',
        ).encodePayload(),
        serverTs: 120,
        clientTs: 120,
        sourceDevice: 'win-pc',
        sourceApp: 'watcher',
      );
      await _pump(
        tester,
        items: [pictureFile],
        openClip: _RecordingOpenClip(),
        nearbyShare: _RecordingNearbyShare(),
      );

      await tester.longPress(find.byKey(const Key('bubble_meta_pf1')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
            of: find.byType(BottomSheet), matching: find.text('Share nearby')),
        findsOneWidget,
      );
    });

    testWidgets(
        'tapping a file bubble opens its action sheet; 打开 downloads it first, '
        'then opens it', (tester) async {
      final opener = _RecordingOpenClip();
      final harness =
          await _pump(tester, items: const [fileItem], openClip: opener);

      await tapFileSheetTile(tester, Icons.open_in_new);

      // Nothing cached → the download starts and nothing opens yet.
      expect(harness.downloads.downloadedHashes, ['f1']);
      expect(opener.openedLocal, isEmpty);

      harness.downloads.localPaths['f1'] = '/sandbox/qcopy_downloads/f1';
      harness.downloads.emitDone('f1');
      await tester.pump();
      await tester.pump();

      expect(opener.openedLocal, ['report.zip|/sandbox/qcopy_downloads/f1']);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('a refused open reports honestly (never a fake success)',
        (tester) async {
      final opener = _RecordingOpenClip()..ok = false;
      final harness =
          await _pump(tester, items: const [fileItem], openClip: opener);
      harness.downloads.localPaths['f1'] = '/sandbox/qcopy_downloads/f1';

      await tapFileSheetTile(tester, Icons.open_in_new);

      expect(opener.openedLocal, hasLength(1));
      expect(find.textContaining("Couldn't open this file"), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'text bubbles still copy on tap (the open route is for '
        'image / file clips only)', (tester) async {
      final opener = _RecordingOpenClip();
      final harness =
          await _pump(tester, items: const [textItem], openClip: opener);

      await tester.tap(find.byKey(const Key('bubble_meta_t1')));
      await tester.pump();

      expect(harness.clipboard.written, ['quarterly report']);
      expect(opener.openedBytes, isEmpty);
      expect(opener.openedLocal, isEmpty);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('swipe-to-delete removes the bubble; undo restores it',
        (tester) async {
      final harness = await _pump(tester, items: const [textItem]);

      // A gradual swipe (timedDrag pumps between moves, like a real finger)
      // starting from the meta line: the selectable text region OWNS
      // in-text gestures (drag = text selection), so the swipe affordance
      // lives on the rest of the bubble (padding, meta line, file/image
      // content) — see QCopyItemRow's bubble layout doc.
      await tester.timedDrag(
        find.byKey(const Key('bubble_meta_t1')),
        const Offset(500, 0),
        const Duration(milliseconds: 300),
      );
      // Dismissible fires onDismissed only after BOTH the dismiss move
      // (~200ms) and the resize (~300ms) animations.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.byKey(const Key('bubble_t1')), findsNothing);
      expect(find.text('Deleted'), findsOneWidget);
      expect(harness.store.items, isEmpty);

      // The undo affordance is an IN-LAYOUT strip above the composer, not a
      // Scaffold snackbar (2026-12: the snackbar covered the input bar).
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('assistant_undo_bar')), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('assistant_undo_bar'))).dy,
        lessThan(tester.getTopLeft(find.byType(AssistantInputBar)).dy),
        reason: 'the undo strip sits ABOVE the composer, never covering it',
      );

      // The strip's entrance (AnimatedSize) must settle before its action is
      // hittable.
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('bubble_t1')), findsOneWidget);
      expect(find.byKey(const Key('assistant_undo_bar')), findsNothing,
          reason: 'undoing hides the strip');
      expect(harness.store.items, hasLength(1));
    });

    testWidgets('undo strip auto-hides when the undo window expires',
        (tester) async {
      await _pump(
        tester,
        items: const [textItem],
        undoWindow: const Duration(seconds: 2),
      );

      await tester.timedDrag(
        find.byKey(const Key('bubble_meta_t1')),
        const Offset(500, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.byKey(const Key('assistant_undo_bar')), findsOneWidget,
          reason: 'still inside the 2s window (the swipe consumed <1s)');

      // deleteItem fires after the dismiss+resize animations (~500ms into
      // the swipe pumps); the 2s window runs from THERE, so a 2.5s pump is
      // past it from every anchor.
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant_undo_bar')), findsNothing,
          reason: 'the authoritative notifier window hides the strip');
      expect(find.text('Deleted'), findsNothing);
    });

    testWidgets(
        'long-press opens the context menu; favoriting keeps the bubble '
        'at its conversation position (2026-12-07 用户决定:收藏不置顶)', (tester) async {
      final harness = await _pump(
        tester,
        items: const [textItem, newerTextItem],
      );
      // t1 (older) sits above t2 before the toggle.
      expect(
        tester.getTopLeft(find.byKey(const Key('bubble_t1'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('bubble_t2'))).dy),
      );

      await tester.longPress(find.byKey(const Key('bubble_meta_t1')));
      await tester.pumpAndSettle();

      expect(find.text('Favorite'), findsOneWidget);
      expect(find.text('Copy to clipboard'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Favorite'));
      await tester.pumpAndSettle();

      // Local-first (T-14): no frame leaves the toggle; the row carries
      // pinned + pending and rides the outbox flush.
      final row = harness.store.items.firstWhere((i) => i.dedupHash == 't1');
      expect(row.pinned, isTrue);
      expect(row.pinSync, PinSync.pending);

      // Favoriting is a marker, not a move: the bubble stays where the
      // conversation put it (the old pinned-first merge made it jump to
      // the latest end of the transcript).
      expect(find.byKey(const Key('bubble_t1')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('bubble_t1'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('bubble_t2'))).dy),
      );
    });

    testWidgets(
        'file badge lifecycle: download → done (state text only, '
        'identical to the pre-redesign tile)', (tester) async {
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

    testWidgets('pull-to-refresh replays SYNC records into the stream',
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

  group('near-field share (Android Quick Share / iOS AirDrop)', () {
    /// The sheet's own tiles only (the file card behind it has a 下载 button).
    Finder tile(WidgetTester tester, String label) => find.descendant(
        of: find.byType(BottomSheet), matching: find.text(label));

    /// Tap the file bubble → its action sheet → the 隔空分享 tile.
    Future<void> shareViaSheet(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('bubble_meta_f1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.ios_share));
      await tester.pump();
      await tester.pump();
    }

    testWidgets(
        'the action sheet hands a local file to the system sheet under the '
        'clip\'s real filename (the receiver types it by extension)',
        (tester) async {
      final share = _RecordingNearbyShare();
      final opener = _RecordingOpenClip();
      final harness = await _pump(
        tester,
        items: const [fileItem],
        openClip: opener,
        nearbyShare: share,
      );
      harness.downloads.localPaths['f1'] = '/sandbox/qcopy_downloads/f1';

      await shareViaSheet(tester);

      // One directory per clip: two clips can carry the same filename and the
      // receiver must get THIS clip's bytes under it.
      expect(
          opener.materialised, ['report.zip|f1|/sandbox/qcopy_downloads/f1']);
      expect(share.shared, ['/sandbox/qcopy_open/report.zip']);
    });

    testWidgets('sharing a clip that was never downloaded lands it first',
        (tester) async {
      final share = _RecordingNearbyShare();
      final harness = await _pump(
        tester,
        items: const [fileItem],
        openClip: _RecordingOpenClip(),
        nearbyShare: share,
      );

      await shareViaSheet(tester);

      expect(harness.downloads.downloadedHashes, ['f1']);
      expect(share.shared, isEmpty);

      harness.downloads.localPaths['f1'] = '/sandbox/qcopy_downloads/f1';
      harness.downloads.emitDone('f1');
      await tester.pump();
      await tester.pump();

      expect(share.shared, ['/sandbox/qcopy_open/report.zip']);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('a file tap lands on a sheet carrying 打开 / 隔空分享 / 下载',
        (tester) async {
      await _pump(
        tester,
        items: const [fileItem],
        openClip: _RecordingOpenClip(),
        nearbyShare: _RecordingNearbyShare(),
      );

      await tester.tap(find.byKey(const Key('bubble_meta_f1')));
      await tester.pumpAndSettle();

      expect(tile(tester, 'Open'), findsOneWidget);
      expect(tile(tester, 'Share nearby'), findsOneWidget);
      expect(tile(tester, 'Download'), findsOneWidget);
    });

    testWidgets('text gets no share tile; an image gets share but no 打开',
        (tester) async {
      await _pump(
        tester,
        items: const [textItem, imageItem],
        openClip: _RecordingOpenClip(),
        nearbyShare: _RecordingNearbyShare(),
      );

      await tester.longPress(find.byKey(const Key('bubble_meta_t1')));
      await tester.pumpAndSettle();
      expect(tile(tester, 'Share nearby'), findsNothing);
      expect(tile(tester, 'Open'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.longPress(find.byKey(const Key('bubble_meta_i1')));
      await tester.pumpAndSettle();
      expect(tile(tester, 'Share nearby'), findsOneWidget);
      expect(tile(tester, 'Download'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('a host with no system share surface offers no tile',
        (tester) async {
      await _pump(
        tester,
        items: const [fileItem],
        openClip: _RecordingOpenClip(),
        shareSurfaceAbsent: true,
      );

      await tester.tap(find.byKey(const Key('bubble_meta_f1')));
      await tester.pumpAndSettle();

      expect(tile(tester, 'Share nearby'), findsNothing);
      expect(tile(tester, 'Open'), findsOneWidget);
    });

    testWidgets('a refused sheet is reported, never dressed up as a delivery',
        (tester) async {
      final share = _RecordingNearbyShare()..ok = false;
      final harness = await _pump(
        tester,
        items: const [fileItem],
        openClip: _RecordingOpenClip(),
        nearbyShare: share,
      );
      harness.downloads.localPaths['f1'] = '/sandbox/qcopy_downloads/f1';

      await shareViaSheet(tester);

      expect(find.textContaining("Couldn't open the system share sheet"),
          findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'a share tap that could not get the file onto the device '
        'names that cause, not the share sheet', (tester) async {
      final share = _RecordingNearbyShare();
      final harness = await _pump(
        tester,
        items: const [fileItem],
        openClip: _RecordingOpenClip(),
        nearbyShare: share,
      );

      await shareViaSheet(tester);
      // The transfer settles with nothing verifiable on disk (a cleared
      // sandbox) → there is nothing to hand the OS.
      harness.downloads.emitDone('f1');
      await tester.pump();
      await tester.pump();

      expect(share.shared, isEmpty);
      expect(
          find.textContaining("Couldn't bring this file down"), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'sharing an extension-less clipboard-image materialises with .png so '
        'WeChat / Quick Share recognise it as an image', (tester) async {
      final clipImg = RecentItem(
        dedupHash: 'img-no-ext',
        type: ClipItemType.fileLarge,
        payload: const FileMetadata(
          filename: 'clipboard-image',
          mime: 'image/png',
          size: 1024,
          storageKey: 'sk-img-no-ext',
        ).encodePayload(),
        serverTs: 120,
        clientTs: 120,
        sourceDevice: 'win-pc',
        sourceApp: 'watcher',
      );
      final share = _RecordingNearbyShare();
      final opener = _RecordingOpenClip()
        ..materialiseResult = '/sandbox/qcopy_open/clipboard-image.png';
      final harness = await _pump(
        tester,
        items: [clipImg],
        openClip: opener,
        nearbyShare: share,
      );
      harness.downloads.localPaths['img-no-ext'] =
          '/sandbox/qcopy_downloads/sk-img-no-ext';

      await tester.longPress(find.byKey(const Key('bubble_meta_img-no-ext')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.ios_share));
      await tester.pump();
      await tester.pump();

      expect(
        opener.materialised,
        [
          'clipboard-image.png|img-no-ext|/sandbox/qcopy_downloads/sk-img-no-ext'
        ],
      );
      expect(share.shared, ['/sandbox/qcopy_open/clipboard-image.png']);
    });

    testWidgets(
        'sharing a bare ClipItemType.image with hash-only payload appends .png',
        (tester) async {
      final bareImage = RecentItem(
        dedupHash: 'i-bare',
        type: ClipItemType.image,
        payload: 'a' * 64,
        serverTs: 150,
        clientTs: 150,
        sourceDevice: 'win-pc',
        sourceApp: 'watcher',
      );
      final share = _RecordingNearbyShare();
      final opener = _RecordingOpenClip()
        ..materialiseResult = '/sandbox/qcopy_open/${'a' * 64}.png';
      final harness = await _pump(
        tester,
        items: [bareImage],
        openClip: opener,
        nearbyShare: share,
      );
      harness.downloads.localPaths['i-bare'] =
          '/sandbox/qcopy_downloads/i-bare';

      await tester.longPress(find.byKey(const Key('bubble_meta_i-bare')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.ios_share));
      await tester.pump();
      await tester.pump();

      expect(
        opener.materialised,
        ['${'a' * 64}.png|i-bare|/sandbox/qcopy_downloads/i-bare'],
      );
      expect(share.shared, ['/sandbox/qcopy_open/${'a' * 64}.png']);
    });

    testWidgets(
        'sharing an inline file_small image without download cache materialises '
        'from preview bytes with magic-sniffed extension', (tester) async {
      // Valid 1x1 JPEG (FF D8 FF magic header) so Image.memory decodes cleanly.
      final validJpeg = base64Decode(
        '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////'
        '////////////////////////////////////////////////////wgALCAABAAEBAREA'
        '/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=',
      );
      final inlineImg = RecentItem(
        dedupHash: 'img-inline-jpg',
        type: ClipItemType.fileSmall,
        payload: FileMetadata(
          filename: 'shared-image',
          mime: 'image/png', // deliberately wrong MIME — JPEG bytes must win
          size: validJpeg.length,
        ).encodePayload(),
        serverTs: 120,
        clientTs: 120,
        sourceDevice: 'win-pc',
        sourceApp: 'watcher',
      );
      final previews = ImagePreviewStore(
        resolveBaseDir: () async =>
            throw StateError('memory-only store in widget tests'),
      );
      await previews.write('img-inline-jpg', validJpeg);
      final share = _RecordingNearbyShare();
      final opener = _RecordingOpenClip();
      await _pump(
        tester,
        items: [inlineImg],
        previews: previews,
        openClip: opener,
        nearbyShare: share,
      );

      await tester
          .longPress(find.byKey(const Key('bubble_meta_img-inline-jpg')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.ios_share));
      await tester.pump();
      await tester.pump();

      expect(
        opener.materialisedBytes,
        ['shared-image.jpg|img-inline-jpg|${validJpeg.length}'],
      );
      expect(share.shared, ['/sandbox/qcopy_open/shared-image.jpg']);
    });
  });

  group('chat composer', () {
    // Upload-bar cases (the「上传」button /「文件」picker) run on a desktop
    // host — the P0-7 persistent bar is a desktop/tablet surface.
    testWidgets(
        'typing + send pushes the text; the composer stays mounted '
        'and cleared', (tester) async {
      final harness = await _pump(tester, desktopHost: true);

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'hello from phone');
      // The send button re-enables via a ListenableBuilder rebuild — pump a
      // frame between typing and tapping.
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant_upload_button')));
      await tester.pumpAndSettle();

      expect(harness.push.payloads.single.body.text, 'hello from phone');
      expect(find.byKey(const Key('assistant_input_field')), findsOneWidget);
    });

    testWidgets('a failed send keeps a retryable entry; retry clears it',
        (tester) async {
      final harness = await _pump(tester, desktopHost: true);
      harness.push.failWith('QUOTA_EXCEEDED');

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'boom');
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant_upload_button')));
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

    // 2026-12 用户报告「右键托盘打开文件助手就无法发送了」: 刚复制过的文字
    // (watcher 已自动推送)在窗口内手动重发会命中 deduped,气泡被移除且
    // 无任何反馈 —— 用户读作「发送失败」。门控契约: deduped 必须明说。
    testWidgets('a deduped send tells the user instead of vanishing',
        (tester) async {
      final harness = await _pump(tester, desktopHost: true);

      // First send goes out (and marks the dedup guard).
      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'same text');
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant_upload_button')));
      await tester.pumpAndSettle();
      expect(harness.push.payloads, hasLength(1));

      // The same text again inside the dedup window: the entry is removed
      // (correct — the content is already in the chat) — and the reason
      // must be visible, not silent.
      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'same text');
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant_upload_button')));
      await tester.pumpAndSettle();

      expect(harness.push.payloads, hasLength(1),
          reason: '窗口内重发不重复推送(反广播环契约不回退)');
      expect(find.text('Unchanged, skipped'), findsOneWidget,
          reason: 'deduped 必须给出可见反馈,不能静默消失读作发送失败');
    });

    testWidgets('an offline send parks in the queue with feedback',
        (tester) async {
      final harness = await _pump(tester, desktopHost: true);
      harness.push.failWith('OFFLINE');

      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'later');
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant_upload_button')));
      await tester.pumpAndSettle();

      expect(find.text('Queued — will send when back online'), findsOneWidget);
      expect(find.text('Queued'), findsWidgets);
      expect(find.text('later'), findsOneWidget);
    });

    testWidgets(
        'the 文件 button sends the picked file at once '
        '(no second send tap)', (tester) async {
      final harness = await _pump(
        tester,
        desktopHost: true,
        pickedFiles: const [PickedFile(path: '/tmp/a.pdf', name: 'a.pdf')],
      );

      await tester.tap(find.byKey(const Key('assistant_upload_file_button')));
      await tester.pumpAndSettle();

      expect(harness.picker.pickCalls, 1);
      expect(harness.push.payloads.single.body.filename, 'a.pdf');
      // Nothing is staged above the field any more — the A4 sending row is
      // the only in-flight surface.
      expect(find.byKey(const Key('assistant_file_chip_0')), findsNothing);
      // And the accepted send mirrors as this device's own bubble.
      expect(find.text('a.pdf'), findsOneWidget);
    });

    testWidgets(
        'an image-extension pick rides the image-bytes path straight '
        'after the pick', (tester) async {
      // The unified 文件 pick routes image extensions through the image
      // send path, which needs real bytes — stage the PNG on disk so the
      // bar's byte load succeeds. Every real-IO step (temp setup included)
      // runs inside a real-async window: fake async never delivers IO.
      final dir = await tester
          .runAsync(() => Directory.systemTemp.createTemp('qcopy_test'));
      addTearDown(() => dir?.delete(recursive: true));
      final pngPath = '${dir!.path}${Platform.pathSeparator}IMG_001.png';
      await tester.runAsync(() => File(pngPath).writeAsBytes(base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
            '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          )));

      final harness = await _pump(
        tester,
        desktopHost: true,
        pickedFiles: [
          PickedFile(path: pngPath, name: 'IMG_001.png'),
        ],
      );

      // The bar loads the picked PNG with real file IO — tap inside the
      // real-async window so the pick→read→send chain completes.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('assistant_upload_file_button')));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      expect(harness.picker.pickCalls, 1);
      expect(find.byKey(const Key('assistant_image_chip_0')), findsNothing);

      // sendImageBytes routes through the kernel FileRouter: the wire shape
      // is file_small whose BODY carries the image mime (the receiver maps
      // image/* back to an image item).
      final payload = harness.push.payloads.single;
      expect(payload.type, ClipType.fileSmall);
      expect(payload.body.mime, ClipSendService.kSharedImageMime);
      expect(payload.body.text, isNull);
    });

    group('phone composer (AC5 zero regression — pre-2026-10 behaviour)', () {
      // A 360×640 phone: non-desktop host under 480 → the legacy "+" sheet
      // composer, NOT the persistent upload bar.
      void pumpPhoneSurface(WidgetTester tester) {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
      }

      testWidgets(
          'the "+" sheet 发送文件 entry sends the picked file at once '
          '(no second send tap)', (tester) async {
        pumpPhoneSurface(tester);
        final harness = await _pump(
          tester,
          pickedFiles: const [PickedFile(path: '/tmp/a.pdf', name: 'a.pdf')],
        );

        await tester.tap(find.byKey(const Key('assistant_attach_menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send files'));
        await tester.pumpAndSettle();

        expect(harness.picker.pickCalls, 1);
        expect(harness.push.payloads.single.body.filename, 'a.pdf');
        // Nothing is staged above the field any more — the A4 sending row is
        // the only in-flight surface.
        expect(find.byKey(const Key('assistant_file_chip_0')), findsNothing);
        // And the accepted send mirrors as this device's own bubble.
        expect(find.text('a.pdf'), findsOneWidget);
      });

      testWidgets(
          'the "+" sheet 发送图片 entry sends the bytes straight after '
          'the pick', (tester) async {
        pumpPhoneSurface(tester);
        final harness = await _pump(
          tester,
          pickedImages: [
            PickedFile(
              path: '/tmp/IMG_001.png',
              name: 'IMG_001.png',
              bytes: base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
                '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
              ),
            ),
          ],
        );

        await tester.tap(find.byKey(const Key('assistant_attach_menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send images'));
        await tester.pumpAndSettle();

        expect(harness.picker.pickImageCalls, 1);
        expect(find.byKey(const Key('assistant_image_chip_0')), findsNothing);

        // sendImageBytes routes through the kernel FileRouter: the wire shape
        // is file_small whose BODY carries the image mime (the receiver maps
        // image/* back to an image item).
        final payload = harness.push.payloads.single;
        expect(payload.type, ClipType.fileSmall);
        expect(payload.body.mime, ClipSendService.kSharedImageMime);
        expect(payload.body.text, isNull);
      });

      testWidgets(
          'the phone keeps the "+" composer and never mounts the '
          'upload-bar chrome', (tester) async {
        pumpPhoneSurface(tester);
        await _pump(tester);

        expect(find.byKey(const Key('assistant_attach_menu')), findsOneWidget);
        expect(find.byKey(const Key('assistant_upload_file_button')),
            findsNothing);
        expect(find.byKey(const Key('assistant_upload_button')), findsNothing);
      });
    });

    testWidgets(
        'resume instant-read fills the composer as a DRAFT — the '
        'subtle hint shows and nothing is sent until the user taps send',
        (tester) async {
      final harness = await _pump(
        tester,
        reader: _ScriptedReader(const ResumeReadResult(
          outcome: ResumeReadOutcome.draftReady,
          sha256: 'hash-draft',
          draftText: 'clipboard draft text',
        )),
      );
      expect(harness.push.payloads, isEmpty);

      // The foreground return that triggers the instant read.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      // The draft landed in the text field with the subtle hint above it.
      expect(find.text('clipboard draft text'), findsOneWidget);
      expect(find.byKey(const Key('assistant_draft_hint')), findsOneWidget);
      // And critically: NO auto-send — the payload only goes out on the
      // explicit send tap.
      expect(harness.push.payloads, isEmpty);
    });

    testWidgets(
        'an inert reader leaves the composer empty (degradation '
        'when the instant-read seam cannot resolve)', (tester) async {
      await _pump(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(find.byKey(const Key('assistant_draft_hint')), findsNothing);
      expect(find.text('clipboard draft text'), findsNothing);
    });
  });

  group('AC-T31-6 filters (AppBar placement) + banner', () {
    testWidgets(
        'the filter toggle opens the dropdown; a type filter '
        'narrows the stream', (tester) async {
      await _pump(tester, items: const [textItem, fileItem]);

      // The dropdown menu is closed until the AppBar filter icon opens it.
      expect(find.text('All'), findsNothing);
      await tester.tap(find.byKey(const Key('assistant_filter_toggle')));
      await tester.pumpAndSettle();

      // Scope to the dropdown menu: the composer's 文件 button also reads
      // 'Files' (P0-7 upload bar), so the bare text finder is ambiguous.
      final menuFiles = find.descendant(
        of: find.byWidgetPredicate((w) => w is PopupMenuItem),
        matching: find.text('Files'),
      );
      expect(menuFiles, findsOneWidget);
      // The 已置顶 chip is gone — pinning is a state, not a filter.
      expect(find.textContaining('Pinned'), findsNothing);

      await tester.tap(menuFiles);
      await tester.pumpAndSettle();

      expect(find.text('report.zip'), findsOneWidget);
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

  // B4 (2026-11 user report, two rounds): the desktop / tablet chat pane is
  // chrome-free — first the whole AppBar went, then the slim type-filter row
  // that had been relocated into the pane top was rejected too. The phone
  // band (`none`) keeps the pre-shell AppBar untouched (AC5).
  group('B4 shell-band chrome (rail mounted → no AppBar, no filter row)', () {
    testWidgets(
        'mode none keeps the full AppBar chrome: dot + search + filter '
        '+ settings (AC5 zero regression)', (tester) async {
      await _pump(tester, items: const [textItem]);

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byKey(const Key('connection_dot_button')), findsOneWidget);
      expect(find.byKey(const Key('assistant_search_toggle')), findsOneWidget);
      expect(find.byKey(const Key('assistant_filter_toggle')), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    });

    testWidgets(
        'every rail mode renders NO AppBar at all — search, settings and the '
        'type filter vanish with it (rail duplicates the first two; B4 user '
        'report rejected relocating the filter)', (tester) async {
      for (final mode in const [
        QCopyShellMode.iconRail,
        QCopyShellMode.tablet,
        QCopyShellMode.desktop,
      ]) {
        await _pump(tester, items: const [textItem], shellMode: mode);

        expect(find.byType(AppBar), findsNothing,
            reason: "$mode: the E preview's chat pane has no top bar");
        expect(find.byKey(const Key('assistant_search_toggle')), findsNothing,
            reason: '$mode: search lives in the rail search field (P1-3)');
        expect(find.byIcon(Icons.settings_outlined), findsNothing,
            reason: '$mode: settings lives in the rail settings tab');
        expect(find.byKey(const Key('connection_dot_button')), findsNothing,
            reason: '$mode: the rail brand row owns the dot (B3)');
        expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing,
            reason: '$mode: the pane is chrome-free — the B4 filter row was '
                'rejected by the user, and type filtering is reachable from '
                'the Ctrl+K summary panel tabs');
      }
    });

    testWidgets(
        'the shell-band pane is bubbles + composer only: no filter control '
        'and no blank strip where the rejected row used to sit',
        (tester) async {
      await _pump(
        tester,
        items: const [textItem, fileItem],
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
      );

      expect(find.byType(AppBar), findsNothing);
      // No filter affordance of any kind: not the anchor, not its tooltip
      // (the Semantics/label contract would leak through a hidden wrapper).
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing);
      expect(find.byTooltip('Filter'), findsNothing);

      // And nothing replaces it: with the A12 banner empty (zero-height),
      // the transcript starts at the pane's very top edge — no leftover
      // spacing from the removed row.
      expect(
        tester.getTopLeft(find.byKey(const Key('assistant_history_list'))).dy,
        0.0,
        reason: 'the removed filter row must not leave a blank band above '
            'the stream',
      );
    });
  });

  group('entrance fade (fresh messages animate, the primed stream does not)',
      () {
    testWidgets(
        'a newly arrived item fades in; existing bubbles render '
        'settled', (tester) async {
      final harness = await _pump(tester, items: const [textItem]);
      harness.store.upsert(newerTextItem);

      double opacityOf(String hash) {
        // The entrance FadeTransition lives INSIDE QCopyItemRow (it wraps the
        // highlight container above the keyed bubble). 2026-12 the row is
        // additionally wrapped by the swipe-gesture stack (Fade+Slide layers),
        // so the whole-tree ancestor query matches 5 FadeTransitions — scope
        // to the row, whose entrance animation is its only one.
        final fade = tester.widget<FadeTransition>(
          find.descendant(
            of: find.ancestor(
              of: find.byKey(Key('bubble_$hash')),
              matching: find.byType(QCopyItemRow),
            ),
            matching: find.byType(FadeTransition),
          ),
        );
        return fade.opacity.value;
      }

      expect(opacityOf('t1'), 1.0);

      // The new bubble arrives (echo / receive), then the stream reloads.
      await harness.container.read(assistantNotifierProvider.notifier).reload();
      await tester.pump();

      expect(opacityOf('t2'), 0.0);

      await tester.pumpAndSettle();
      expect(opacityOf('t2'), 1.0);
      expect(opacityOf('t1'), 1.0); // untouched — no re-animation (A3)
    });
  });

  group('AC-T34-2 notification-tap focus (跳文件助手并定位)', () {
    testWidgets(
        'a focus key pulses the matching bubble, then fades and '
        'resets', (tester) async {
      final harness = await _pump(tester, items: const [textItem]);

      Color highlight(String hash) {
        final box = tester.widget<AnimatedContainer>(
          find.byKey(Key('bubble_highlight_$hash')),
        );
        return (box.decoration! as BoxDecoration).color!;
      }

      expect(highlight('t1'), Colors.transparent);

      // What the tap router writes for a tapped file receipt.
      harness.container.read(assistantFocusKeyProvider.notifier).state = 't1';
      await tester.pump();
      await tester.pump();

      expect(highlight('t1'), isNot(Colors.transparent));

      // The focus window closes: the pulse fades and the key resets so a
      // later identical tap re-triggers.
      await tester.pump(const Duration(milliseconds: 1600));
      expect(highlight('t1'), Colors.transparent);
      expect(harness.container.read(assistantFocusKeyProvider), isNull);
    });
  });

  group('AC-a11y semantics (PRD §5 / UI §2.7)', () {
    testWidgets('a bubble reads as one coherent labelled button',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, items: const [pinnedItem, textItem]);

      // Merged announcement: payload + from-device phrase + time + pin
      // state — not a component soup of separate text nodes.
      final rowFinder =
          find.bySemanticsLabel(RegExp('wifi password[\\s\\S]*Favorited'));
      expect(rowFinder, findsOneWidget);
      final row = tester.getSemantics(rowFinder);
      expect(row.hasFlag(SemanticsFlag.isButton), isTrue);

      // Unpinned bubbles are labelled buttons too (pin state absent). The
      // regex targets the composed bubble label — the bare payload Text
      // node (inside SelectionArea) does not carry the trailing comma.
      final plain = tester
          .getSemantics(find.bySemanticsLabel(RegExp('quarterly report,')));
      expect(plain.hasFlag(SemanticsFlag.isButton), isTrue);
      handle.dispose();
    });

    testWidgets(
        'the filter dropdown exposes button + selected state on '
        'the anchor and the menu items', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, items: const [textItem]);

      // Closed anchor: a labelled button, unselected under the default
      // filter.
      final anchor = tester.getSemantics(find.bySemanticsLabel('Filter'));
      expect(anchor.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
      expect(
          anchor.getSemanticsData().hasFlag(SemanticsFlag.isSelected), isFalse);

      await tester.tap(find.byKey(const Key('assistant_filter_toggle')));
      await tester.pumpAndSettle();

      // "All" is the active filter; "Files" is not.
      final all = tester.getSemantics(find.bySemanticsLabel('All'));
      expect(all.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
      expect(all.getSemanticsData().hasFlag(SemanticsFlag.isSelected), isTrue);

      // Scoped to the dropdown menu: the composer's 文件 button carries the
      // same 'Files' label (P0-7 upload bar), so the bare label finder is
      // ambiguous once the menu is open.
      final files = tester.getSemantics(find.descendant(
        of: find.byWidgetPredicate((w) => w is PopupMenuItem),
        matching: find.bySemanticsLabel('Files'),
      ));
      expect(files.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
      expect(
          files.getSemanticsData().hasFlag(SemanticsFlag.isSelected), isFalse);
      handle.dispose();
    });

    testWidgets('composer affordances are labelled buttons', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, desktopHost: true);

      // No live connection in the harness → offline queue wording.
      final send = tester.getSemantics(find.bySemanticsLabel('Add to queue'));
      expect(send.hasFlag(SemanticsFlag.isButton), isTrue);
      // The 常驻「文件」picker button is labelled too (its visible label).
      expect(find.bySemanticsLabel('Files'), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
        'phone composer affordances are labelled buttons (AC5 '
        'zero regression)', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final handle = tester.ensureSemantics();
      await _pump(tester);

      // The "+" send-entry menu button is labelled (its tooltip), and the
      // upload-bar chrome never mounts on a phone.
      expect(find.bySemanticsLabel('More ways to send'), findsOneWidget);
      expect(find.bySemanticsLabel('Files'), findsNothing);
      handle.dispose();
    });
  });

  group('FR-3 mobile shell: the stream clearance follows the keyboard', () {
    final capsuleBottomEdge = find.byKey(const Key('assistant_upload_button'));
    double capsuleBottom(WidgetTester tester) =>
        tester.getRect(capsuleBottomEdge).bottom + 6;
    double streamPadBottom(WidgetTester tester) => tester
        .widget<ListView>(find.byKey(const Key('assistant_history_list')))
        .padding!
        .resolve(TextDirection.ltr)
        .bottom;

    testWidgets(
        'REGRESSION: opening the keyboard AFTER the first build shrinks the '
        'clearance under the newest bubble with the composer', (tester) async {
      // 2026-12-19 手机截图: `View.of(context)` never notifies for an inset
      // change, so the page kept the tab-bar layout's 158px clearance while
      // the composer had already dropped to its 8px keyboard inset — ~100px
      // of blank aurora between the last bubble and the composer.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        items: const [textItem, newerTextItem],
        shellMode: QCopyShellMode.mobile,
      );

      // Keyboard down: kit `.composer.mob{bottom:86px}` / `.chat{…158px}`.
      expect(capsuleBottom(tester), 844 - 86);
      expect(streamPadBottom(tester), 158);

      // The keyboard comes up.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(capsuleBottom(tester), 844 - 300 - 8,
          reason: 'the composer hugs the keyboard');
      // clearance = 8 (inset) + 52 (composer) + 20 (gap)
      expect(streamPadBottom(tester), 80);
      // Exactly the kit's gap between the newest BUBBLE (its outer edge, not
      // the text line inside) and the composer top — no blank band.
      final newestBubble = tester.getRect(
        find
            .ancestor(
              of: find.text('newer text').first,
              matching: find.byType(Dismissible),
            )
            .first,
      );
      final composerTop = capsuleBottom(tester) - 52;
      expect(composerTop - newestBubble.bottom, closeTo(20, 0.5));

      // …and goes away again.
      tester.view.viewInsets = const FakeViewPadding(bottom: 0);
      await tester.pump();
      expect(capsuleBottom(tester), 844 - 86);
      expect(streamPadBottom(tester), 158);
    });

    testWidgets(
        'REGRESSION: a keyboard receding in steps never drags the composer '
        'below its own resting place (no drop-to-bottom and spring back)',
        (tester) async {
      // 2026-12-20 用户反馈: on close the platform reports the inset in
      // shrinking steps; with a yes/no "keyboard open" test the composer kept
      // following the keyboard to the bottom of the screen and only sprang
      // back to its resting place when the inset hit zero.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        items: const [textItem, newerTextItem],
        shellMode: QCopyShellMode.mobile,
      );
      final resting = 844 - 86;

      // Keyboard up, then receding step by step (what the platform reports).
      for (final inset in const [
        346.0,
        300.0,
        160.0,
        120.0,
        78.0,
        40.0,
        12.0,
        0.0
      ]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump();
        final bottom = capsuleBottom(tester);
        expect(bottom, lessThanOrEqualTo(resting + 0.01),
            reason: 'inset $inset: the composer never drops below its rest');
        // Still high enough to clear the keyboard by its 8px…
        final expected = inset > 78 ? 844 - inset - 8 : resting;
        expect(bottom, closeTo(expected, 0.01), reason: 'inset $inset');
        // …and the stream clearance tracks the same inset (no blank band).
        expect(
          streamPadBottom(tester),
          closeTo(844 - inset - bottom + 52 + 20, 0.01),
          reason: 'inset $inset',
        );
      }
      expect(capsuleBottom(tester), resting);
      expect(streamPadBottom(tester), 158);
    });

    test('the two insets derive from one rule (kit 158 / 86 / 52 / 20)', () {
      double insetFor(double ime, [double nav = 0]) =>
          AssistantPage.composerBottomInsetFor(imeInset: ime, navInset: nav);
      // Keyboard down / fully up.
      expect(insetFor(0), 86);
      expect(insetFor(346.6), 8);
      // Receding: follows the keyboard only until the resting place.
      expect(insetFor(120), 8);
      expect(insetFor(78), 8, reason: '78 + 8 = 86: exactly the resting spot');
      expect(insetFor(40), 46);
      expect(insetFor(1), 85);
      expect(insetFor(0), 86);
      // With a navigation inset the body only rises past it.
      expect(insetFor(30, 30), 86,
          reason: 'keyboard no higher than the nav bar');
      expect(insetFor(130, 30), 8);
      expect(insetFor(100, 30), 16);

      expect(
        AssistantPage.mobileStreamBottomPaddingFor(composerBottomInset: 86),
        QCopyGlassDimens.mobileChatBottom,
      );
      expect(
        AssistantPage.mobileStreamBottomPaddingFor(composerBottomInset: 8),
        80,
      );
    });
  });

  group('keyboard inset steps with an active search query', () {
    // 2026-12-20 真机报告「搜索中，输入文字后，再隐藏输入框特别慢特别卡」
    // (复现步骤: 点搜索 → 输入 fn → 点输入法的收起键). The page rebuilds on
    // every inset step, and with a query active each build re-ran the search
    // three times over every clip's WHOLE payload — ≈ 70 ms per frame on the
    // phone for the whole keyboard animation (an empty query short-circuits,
    // which is why only a typed query stalled). The search now resolves once
    // per snapshot and lowercases each clip once per item instance; the
    // counter pins that an inset step adds no search work at all.
    //
    // The clips mirror the real sync db: the newest `fn` hits are three
    // 13-char texts followed by 380-500k-char config texts, so the oversized
    // bubble sits in the visible set throughout.
    const configBlock = '''
mixed-port: 7890
allow-lan: true
mode: Rule
log-level: info
external-controller: 0.0.0.0:9090
# 配置 WEB UI 目录，使用 http://{{external-controller}}/ui 访问
fake-ip-filter:
  - "+.lan"
  - "+.fnos.local"
''';

    String configOf(int chars) {
      final buffer = StringBuffer();
      while (buffer.length < chars) {
        buffer.write(configBlock);
      }
      return buffer.toString();
    }

    RecentItem clip(String hash, String payload, int ts) => RecentItem(
          dedupHash: hash,
          type: ClipItemType.text,
          payload: payload,
          serverTs: ts,
          clientTs: ts,
          sourceDevice: 'watcher-pc',
          sourceApp: 'watcher',
        );

    List<RecentItem> stallItems() => [
          for (var i = 0; i < 40; i++)
            clip('p$i', 'path /vol$i/1000/Cache/Gitea item $i', 2000 + i),
          for (var g = 0; g < 4; g++)
            clip(
              'giant$g',
              configOf(const [384769, 393639, 495754, 417967][g]),
              3000 + g,
            ),
          clip('small1', 'fnos_t_1.11.1', 4001),
          clip('small2', 'fnos_t_1.11.2', 4002),
          clip('small3', 'fnos_t_1.11.3', 4003),
        ];

    testWidgets(
        'REGRESSION: an inset step with a typed query resolves no search work',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      debugSearchHaystackBuilds = 0;
      final items = stallItems();
      final harness =
          await _pump(tester, items: items, shellMode: QCopyShellMode.mobile);

      // The keyboard is up and the query has been typed (the 200ms debounce
      // has applied it) — the exact state the keyboard close starts from.
      tester.view.viewInsets = const FakeViewPadding(bottom: 346);
      await tester.pump();
      harness.container.read(assistantNotifierProvider.notifier).search('fn');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.byKey(const Key('dismiss_small3')), findsOneWidget);
      expect(find.byKey(const Key('dismiss_giant3')), findsOneWidget,
          reason: 'the oversized clip sits right above the three short ones');
      expect(debugSearchHaystackBuilds, items.length,
          reason: 'one haystack per clip, built by the query itself');
      final snapshot = harness.container
          .read(assistantNotifierProvider)
          .valueOrNull!;
      final resolved = snapshot.visibleItems;

      // The keyboard recedes step by step (what the platform reports).
      for (final inset
          in const [300.0, 250.0, 200.0, 150.0, 100.0, 50.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump();
      }

      expect(debugSearchHaystackBuilds, items.length,
          reason: 'every inset step rebuilds the page; '
              'none may re-run the search');
      expect(
        identical(snapshot.visibleItems, resolved),
        isTrue,
        reason: 'the inset steps produce no new snapshot — the transcript '
            'must still be the ONE list resolved for the typed query',
      );
      expect(find.byKey(const Key('dismiss_giant3')), findsOneWidget);
    });
  });
}
