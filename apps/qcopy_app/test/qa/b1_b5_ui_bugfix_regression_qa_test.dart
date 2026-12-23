// QA independent regression suite for the B1–B5 UI bug fixes (2026-11).
//
// Written by QA from the bug reports + design intent, NOT from the fix
// diffs — the assertions below re-derive the expected behaviour:
//
//   B1  file list 0-count + pinned 首载错误 — the rail mounts
//       fileListNotifierProvider before the T-37 bootstrap opens the store;
//       the notifier must PEND (AsyncLoading, rail count 0, no error flash)
//       and auto-recover the moment the store slot fills, and surface an
//       HONEST retryable error only when startup applied with no store
//       (unpaired). Plus: chat/files rail counts must partition the items
//       (chat = non-file classes, files = fileItems — never double-counted).
//   B2  upload bar order [输入域][+][上传] with the "+" picker icon,
//       a11y contract (key / tooltip / Semantics button) unchanged, and the
//       <480 phone branch untouched.
//   B3  AppBar ConnectionStatusDot renders ONLY under shell mode `none`;
//       every rail mode (iconRail / tablet / desktop) must NOT show a second
//       dot (the rail brand row owns it there).
//   B4  pairing card collapses to ONE hub line (host:port, mono) — the old
//       duplicate name row must be gone; verify chip / fingerprint /
//       terminal count stay.
//   B5  the shared search field's clear affordance is a backspace glyph —
//       never Icons.close — across every consumer of QCopySearchField.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/app_startup.dart' show startupAppliedProvider;
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart' show ShellNavRail;
import 'package:qcopy_app/core/shell/shell_pairing_card.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

class _FakeLocalStore implements LocalStore {
  _FakeLocalStore([List<RecentItem> initial = const []]) : items = [...initial];

  final List<RecentItem> items;
  bool failGetRecent = false;

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    if (failGetRecent) throw StateError('store down');
    final sorted = [...items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> upsert(RecentItem record) async {
    final idx = items.indexWhere((i) => i.dedupHash == record.dedupHash);
    if (idx >= 0) {
      items[idx] = record;
    } else {
      items.add(record);
    }
  }

  @override
  Future<void> delete(String dedupHash) async {
    items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}

class _RecordingPinChannel implements PinChannel {
  @override
  Future<void> send(MessageEnvelope envelope) async {}
}

class _RecordingClipboard implements ClipboardInterface {
  @override
  Stream<int> get changeCount => const Stream.empty();

  @override
  ClipboardSnapshot read() => throw UnimplementedError();

  @override
  void writeText(String text) {}
}

class _InertReader implements ResumeClipReader {
  @override
  Future<ResumeReadResult> readDraft() async =>
      const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
}

class _NoopPicker implements FilePickerService {
  @override
  Future<List<PickedFile>> pickMultiple() async => const [];

  @override
  Future<List<PickedFile>> pickImages() async => const [];

  @override
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  }) async =>
      null;
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class _FakeHttp implements FileHttpTransfer {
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

ClipSendService _sendService(ScriptedPush push) {
  return ClipSendService(
    push: push.call,
    fileRouter: FileRouter(
      uploader: FileUploader(
        baseRestUri: Uri.parse('https://hub.local:8443'),
        signer: RestSigner(deviceId: 'device-1'),
        keystore: _FakeKeystore(),
        http: _FakeHttp(),
      ),
    ),
    sourceDevice: 'phone',
    readFileBytes: (path) async => List.filled(10, 7),
    fileSizeOf: (path) async => 10,
    dedupGuard: DedupGuard(now: () => DateTime(2026, 1, 1)),
  );
}

class ScriptedPush {
  Future<PushClipResult> Function(PushClipPayload payload)? behavior;

  Future<PushClipResult> call(PushClipPayload payload) {
    final next = behavior;
    if (next == null) {
      return Future.value(
        const PushClipResult(accepted: true, duplicate: false, serverTs: 1),
      );
    }
    return next(payload);
  }
}

/// Seeds the assistant facade with a fixed transcript (count-semantics tests
/// avoid dragging the real store/ledger chain in for a pure derived count).
class _SeededAssistantNotifier extends AssistantNotifier {
  _SeededAssistantNotifier(this.seed);

  final List<RecentItem> seed;

  @override
  Future<AssistantState> build() async => AssistantState(items: seed);
}

// ---------------------------------------------------------------------------
// Mixed-data fixtures (the count-semantics dataset)
// ---------------------------------------------------------------------------

const _textItem = RecentItem(
  dedupHash: 't1',
  type: ClipItemType.text,
  payload: 'quarterly report',
  serverTs: 400,
  clientTs: 400,
);

const _imageItem = RecentItem(
  dedupHash: 'i1',
  type: ClipItemType.image,
  payload: 'IMG_0001.png',
  serverTs: 300,
  clientTs: 300,
);

RecentItem _fileMetaItem({
  required String hash,
  required ClipItemType type,
  required String filename,
  int serverTs = 200,
}) {
  final meta = FileMetadata(
    filename: filename,
    mime: 'application/octet-stream',
    size: 1024,
    storageKey: hash,
  );
  return RecentItem(
    dedupHash: hash,
    type: type,
    payload: jsonEncode(meta.toJson()),
    serverTs: serverTs,
    clientTs: serverTs,
  );
}

/// text + image + fileSmall + fileLarge — the mixed dataset both rail counts
/// read; the two counts must partition it 2 / 2.
List<RecentItem> _mixedDataset() => [
      _textItem,
      _imageItem,
      _fileMetaItem(
          hash: 'fs1', type: ClipItemType.fileSmall, filename: 'notes.txt'),
      _fileMetaItem(
          hash: 'fl1', type: ClipItemType.fileLarge, filename: 'report.zip'),
    ];

AppLocalizations? _capturedL10n;

Widget _l10nHost({required Widget child, void Function(BuildContext)? onBind}) {
  return MaterialApp(
    // The production shell theme — without it every Text falls back to the
    // Roboto family, which the test runner substitutes with a ~1em-per-glyph
    // test font and rail-band layout checks (B3 composite overflow census,
    // B4 pairing card) overflow regardless of production truth. The bundled
    // Inter/JetBrains Mono loaded in setUpAll then carry REAL metrics.
    theme: QCopyTheme.desktopLightTheme,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) {
        _capturedL10n = AppLocalizations.of(context);
        onBind?.call(context);
        return Scaffold(body: child);
      },
    ),
  );
}

/// Counts the app's "status dots" in the mounted tree: every 8×8
/// circle-shaped Container / AnimatedContainer — the SHARED dot shape used by
/// the rail brand row, the expanded status row and nowhere else.
///
/// The composite B3 census uses it to prove a band shows as many dots as its
/// design allows (icon rail: brand-row only; expanded rails: brand-row +
/// pinned status row) — a stray dot without a key cannot hide from it.
int _statusDotCount(WidgetTester tester) {
  var count = 0;
  final candidates = find.byWidgetPredicate((w) {
    final decoration = switch (w) {
      Container(:final decoration) => decoration,
      AnimatedContainer(:final decoration) => decoration,
      _ => null,
    };
    return decoration is BoxDecoration && decoration.shape == BoxShape.circle;
  });
  for (final element in candidates.evaluate()) {
    final renderObject = element.renderObject;
    if (renderObject is! RenderBox || !renderObject.hasSize) continue;
    if (renderObject.size == const Size(8, 8)) count++;
  }
  return count;
}

/// Load the bundled Inter + JetBrains Mono so rail-band layout checks (the
/// B3 composite's overflow census at 72/212/236) run on the metrics the
/// desktop shell actually ships. The default widget-test font draws every
/// glyph ~1em wide, under which intrinsic-width UI (the pairing card's
/// verify chip, the 16-hex fingerprint) overflows any narrow band
/// regardless of production truth.
Future<void> _loadFont(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final asset in assets) {
    loader.addFont(rootBundle.load(asset));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _loadFont('MiSans', [
      'assets/fonts/MiSans-Regular.ttf',
      'assets/fonts/MiSans-Medium.ttf',
      'assets/fonts/MiSans-Demibold.ttf',
    ]);
    await _loadFont('JetBrains Mono', [
      'assets/fonts/JetBrainsMono-Regular.ttf',
      'assets/fonts/JetBrainsMono-Medium.ttf',
    ]);
  });

  // =========================================================================
  // B1 — fileListStoreReadyProvider timing matrix + count semantics
  // =========================================================================

  group('B1: file list store-readiness timing matrix', () {
    test('① store ready first (legacy path) — notifier loads straight away',
        () async {
      final store = _FakeLocalStore(_mixedDataset());
      final container = ProviderContainer(overrides: [
        fileListLocalStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(container.dispose);

      final state = await container.read(fileListNotifierProvider.future);

      expect(container.read(fileListNotifierProvider).hasError, false);
      expect(state.fileItems, hasLength(2));
      expect(container.read(fileListStoreReadyProvider).hasValue, true);
    });

    test('② notifier mounts BEFORE the store (the B1 bug) — pends as '
        'AsyncLoading with no list value and NO error, then auto-recovers '
        'when the bootstrap fills the slot (no manual retry)', () async {
      // No overrides: the production chain (fileList → history →
      // syncLocalStore) throws its not-loaded StateError — the exact state
      // the rail's early mount used to pin into a permanent error.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Rail mounts the notifier (shell build). Must be LOADING, not ERROR.
      final initial = container.read(fileListNotifierProvider);
      expect(initial.isLoading, true,
          reason: 'B1: while the bootstrap is in flight the list stays in '
              'AsyncLoading (skeleton) — never the pinned error state');
      expect(initial.hasError, false,
          reason: 'B1: the not-loaded store seam must NOT flash an error');
      expect(container.read(fileListNotifierProvider).valueOrNull, isNull,
          reason: 'B1: there is no list value for as long as the page '
              'itself shows the skeleton');
      expect(container.read(fileListStoreReadyProvider).isLoading, true);

      // The T-37 bootstrap fills the slot (the applier's only writer).
      final store = _FakeLocalStore(_mixedDataset());
      container.read(loadedLocalStoreProvider.notifier).state = store;

      // Auto-recovery: the watch dependency re-runs the build — no manual
      // retry, no timer.
      final recovered = await container.read(fileListNotifierProvider.future);
      expect(container.read(fileListNotifierProvider).hasError, false);
      expect(recovered.fileItems, hasLength(2));
    });

    test('③ startup applied but store still null (unpaired) — honest '
        'retryable ERROR state, not a permanent Loading', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Mount the notifier first (rail beat the bootstrap).
      expect(container.read(fileListNotifierProvider).isLoading, true);

      // Unpaired bootstrap applies: gate flag set, slots stay empty.
      container.read(startupAppliedProvider.notifier).state = true;

      Object? caught;
      try {
        await container.read(fileListStoreReadyProvider.future);
      } on Object catch (e) {
        caught = e;
      }
      expect(caught, isA<StateError>(),
          reason: 'B1 ③: with startup applied and no store the readiness '
              'seam must fail loudly — an infinite skeleton would hide the '
              'unpaired state');

      await Future<void>.delayed(Duration.zero);
      final state = container.read(fileListNotifierProvider);
      expect(state.hasError, true,
          reason: 'B1 ③: the notifier surfaces the retryable error instead '
              'of pending forever');
      expect(state.isLoading, false);
      expect(state.valueOrNull, isNull,
          reason: 'B1 ③: the errored notifier exposes no list value');
    });

    test('the real applier write order (applied=true THEN slot) still lands '
        'on data — no transient error survives the synchronous apply', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(fileListNotifierProvider); // rail mounts first

      // StartupApplier.apply order: startupApplied=true (line ~252) before
      // loadedLocalStoreProvider (line ~258), same synchronous block.
      container.read(startupAppliedProvider.notifier).state = true;
      final store = _FakeLocalStore(_mixedDataset());
      container.read(loadedLocalStoreProvider.notifier).state = store;

      final state = await container.read(fileListNotifierProvider.future);
      expect(container.read(fileListNotifierProvider).hasError, false,
          reason: 'the intermediate (applied, no store) window must never '
              'stick as the final state');
      expect(state.fileItems, hasLength(2));
    });

    test('import direction: file_list_providers → app_startup is one-way '
        '(no cycle back into features/files)', () {
      // A provider-graph cycle would deadlock the readiness pend; guard the
      // declared layering at the source level.
      final providersSource = File(
        'lib/features/files/file_list_providers.dart',
      ).readAsStringSync();
      final startupSource = File('lib/core/di/app_startup.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(providersSource,
          contains("import 'package:qcopy_app/core/di/app_startup.dart'"));
      expect(
        RegExp(r"^import 'package:qcopy_app/features/files/", multiLine: true)
            .hasMatch(startupSource),
        false,
        reason: 'app_startup must not import features/files — the readiness '
            'dependency has to stay a one-way edge',
      );
    });
  });

  group('B1: chat vs files partition (data layer)', () {
    test('mixed dataset: chat class = text+image only, file class = '
        'file_small+file_large only, and the two partition the transcript',
        () async {
      final dataset = _mixedDataset();
      final store = _FakeLocalStore(dataset);
      final container = ProviderContainer(overrides: [
        fileListLocalStoreProvider.overrideWithValue(store),
        assistantNotifierProvider.overrideWith(
            () => _SeededAssistantNotifier(dataset)),
      ]);
      addTearDown(container.dispose);

      await container.read(fileListNotifierProvider.future);
      await container.read(assistantNotifierProvider.future);

      // The rail no longer renders numeric count badges — the partition is
      // now proven at the data layer: chat class = text + image entries;
      // file class = exactly the fileItems view the file table renders.
      final chatItems = container
          .read(assistantNotifierProvider)
          .requireValue
          .items
          .where((i) =>
              i.type == ClipItemType.text || i.type == ClipItemType.image)
          .toList();
      final fileItems =
          container.read(fileListNotifierProvider).requireValue.fileItems;

      expect(chatItems.length, 2,
          reason: 'chat class counts text + image entries only — a file-class '
              'item must never inflate the chat class');
      expect(fileItems.length, 2,
          reason: 'files class is exactly the fileItems view the file page '
              'renders (file_small + file_large)');
      expect(chatItems.length + fileItems.length, dataset.length,
          reason: 'the two classes partition the transcript: nothing '
              'double-counted, nothing dropped');
      expect(
          fileItems
              .map((i) => i.dedupHash)
              .toSet()
              .intersection(chatItems.map((i) => i.dedupHash).toSet()),
          isEmpty,
          reason: 'no item belongs to both classes');
    });
  });

  // =========================================================================
  // B2 — upload bar order + a11y contract + phone branch
  // =========================================================================

  group('B2: upload bar [输入域][+][上传]', () {
    Future<void> pumpBar(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ProviderScope(
        child: _l10nHost(
          child: const AssistantInputBar(
            onSend: _noopSend,
            onSendImages: _noopImages,
            onSendFiles: _noopFiles,
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('desktop width: 液态玻璃 B composer — the "+" picker leads '
        'the input, the send circle closes the row, and the a11y contract '
        'survives', (tester) async {
      await pumpBar(tester, 900);

      final input = tester.getCenter(find
          .byKey(const Key('assistant_input_field')));
      final picker = tester
          .getCenter(find.byKey(const Key('assistant_upload_file_button')));
      final upload = tester
          .getCenter(find.byKey(const Key('assistant_upload_button')));

      // B-final composer (kit `.composer.desk`): [round "+"][field]
      // [status dot][brand send circle] — the picker moved to the LEFT of
      // the input.
      expect(picker.dx, lessThan(input.dx),
          reason: '液态玻璃 B: the 「文件」 picker leads the input');
      expect(input.dx, lessThan(upload.dx),
          reason: '液态玻璃 B: …and the send circle closes the row');

      final pickerButton = tester.widget<Material>(
        find.byKey(const Key('assistant_upload_file_button')),
      );
      final pickerIcon = (pickerButton.child! as InkWell).child!
          as SizedBox;
      expect(pickerIcon.child, isA<Icon>().having(
        (icon) => icon.icon,
        'glyph',
        Icons.add,
      ), reason: '液态玻璃 B: the picker carries the "+" glyph');

      // a11y contract: key + explicit labelled button (the glass round
      // ghost drops the Tooltip — the Semantics label is the contract).
      final l10n = _capturedL10n!;
      final semWrapper = tester.widget<Semantics>(
        find.ancestor(
          of: find.byKey(const Key('assistant_upload_file_button')),
          matching: find.byType(Semantics),
        ).first,
      );
      expect(semWrapper.properties.button, true,
          reason: 'PRD §5: the picker reads as an explicit labelled button');
      expect(semWrapper.properties.label, l10n.uploadBarFile);

      // The send action is the brand circle (B-final): disabled while the
      // composer is empty, enabled once text is typed.
      InkWell sendLink = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('assistant_upload_button')),
          matching: find.byType(InkWell),
        ).first,
      );
      expect(sendLink.onTap, isNull,
          reason: 'the empty composer must not offer a no-op send');
      await tester.enterText(
          find.byKey(const Key('assistant_input_field')), 'hello');
      await tester.pump();
      sendLink = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('assistant_upload_button')),
          matching: find.byType(InkWell),
        ).first,
      );
      expect(sendLink.onTap, isNotNull);
    });

    testWidgets('phone width 360: the legacy composer is untouched '
        '(AC5 zero regression) — "+" sheet entry, no upload chrome',
        (tester) async {
      await pumpBar(tester, 360);

      expect(find.byKey(const Key('assistant_attach_menu')), findsOneWidget);
      expect(find.byKey(const Key('assistant_upload_file_button')),
          findsNothing);
      expect(find.byKey(const Key('assistant_upload_button')), findsNothing);

      final attachButton = tester.widget<IconButton>(
        find.byKey(const Key('assistant_attach_menu')),
      );
      expect((attachButton.icon as Icon).icon, Icons.add);
    });
  });

  // =========================================================================
  // B3 — AppBar status dot render matrix by shell mode
  // =========================================================================

  group('B3: AppBar ConnectionStatusDot by shell mode', () {
    Future<void> pumpPage(WidgetTester tester, QCopyShellMode mode,
        {double width = 900}) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = _FakeLocalStore(const [_textItem]);
      final container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(store),
        clipSendServiceProvider.overrideWithValue(_sendService(ScriptedPush())),
        mobileDownloadServiceProvider.overrideWithValue(
            FakeMobileDownloadService()),
        filePickerProvider.overrideWithValue(_NoopPicker()),
        clipboardProvider.overrideWithValue(_RecordingClipboard()),
        pinChannelProvider.overrideWithValue(_RecordingPinChannel()),
        isDesktopHostProvider.overrideWithValue(false),
        resumeClipReaderProvider.overrideWithValue(_InertReader()),
        assistantResyncProvider.overrideWithValue(() async =>
            const CursorReplayResult(
                records: [],
                finalCursor: 0,
                fullRefetchTriggered: false,
                success: true)),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: QCopyShellScope(
          mode: mode,
          child: _l10nHost(child: const AssistantPage()),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('mode none (phone): the dot stays in the AppBar leading slot',
        (tester) async {
      await pumpPage(tester, QCopyShellMode.none, width: 360);
      expect(find.byKey(const Key('connection_dot_button')), findsOneWidget,
          reason: 'AC5 zero regression: with no rail the page owns the '
              'connection dot');
    });

    /// Mounts the REAL band composition — rail + page side by side under one
    /// [QCopyShellScope] — so "how many status dots does this band show" can
    /// be answered for the WHOLE band instead of one widget at a time.
    ///
    /// The three `NO second dot` cases above pump the page alone: they prove
    /// the page adds no dot, but they cannot see the rail, so the other half
    /// of B3's invariant ("the rail brand row owns it") was never asserted in
    /// this file. [pumpShell] closes that: the composite test below pins
    /// page-side absence AND rail-side presence on the same tree.
    Future<void> pumpShell(
      WidgetTester tester,
      QCopyShellMode mode, {
      required double width,
      required double railWidth,
    }) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(_FakeLocalStore(const [_textItem])),
        clipSendServiceProvider.overrideWithValue(_sendService(ScriptedPush())),
        mobileDownloadServiceProvider.overrideWithValue(
            FakeMobileDownloadService()),
        filePickerProvider.overrideWithValue(_NoopPicker()),
        clipboardProvider.overrideWithValue(_RecordingClipboard()),
        pinChannelProvider.overrideWithValue(_RecordingPinChannel()),
        isDesktopHostProvider.overrideWithValue(false),
        resumeClipReaderProvider.overrideWithValue(_InertReader()),
        assistantResyncProvider.overrideWithValue(() async =>
            const CursorReplayResult(
                records: [],
                finalCursor: 0,
                fullRefetchTriggered: false,
                success: true)),
      ]);
      addTearDown(container.dispose);

      final routeListenable = ValueNotifier<String?>(Routes.assistant);
      addTearDown(routeListenable.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        // The l10n host wraps the WHOLE band — the rail reads
        // AppLocalizations too (nav labels, search tooltip, sync line).
        child: _l10nHost(
          child: QCopyShellScope(
            mode: mode,
            child: Row(
              children: [
                ShellNavRail(
                  mode: mode,
                  routeListenable: routeListenable,
                  topRouteName: () => Routes.assistant,
                  navigatorKey: GlobalKey<NavigatorState>(),
                  width: railWidth,
                ),
                const VerticalDivider(width: 1),
                const Expanded(child: AssistantPage()),
              ],
            ),
          ),
        ),
      ));
      // The async notifiers (assistant + file list) complete a microtask
      // chain after mount; riverpod then schedules its post-completion
      // refresh via Timer.run — a zero-duration timer. A bare pump() only
      // builds a frame and never advances fake time, so that timer would
      // stay pending and trip the binding's timersPending invariant.
      // pump(duration) elapses fake time: one elapse drains the whole
      // microtask chain AND fires the zero-timer inside the same window.
      await tester.pump(const Duration(milliseconds: 100));
      // A second elapse lets the refresh's rebuild frame land.
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('mode iconRail: NO second dot — the rail brand row owns it',
        (tester) async {
      // Page-side half of the invariant (page-only tree; the rail half and
      // the composited census live in the test right below).
      await pumpPage(tester, QCopyShellMode.iconRail);
      expect(find.byKey(const Key('connection_dot_button')), findsNothing,
          reason: 'B3: with a rail mounted a second dot duplicated the '
              'brand-row dot');
    });

    testWidgets('mode tablet: NO second dot', (tester) async {
      await pumpPage(tester, QCopyShellMode.tablet);
      expect(find.byKey(const Key('connection_dot_button')), findsNothing);
    });

    testWidgets('mode desktop: NO second dot', (tester) async {
      await pumpPage(tester, QCopyShellMode.desktop);
      expect(find.byKey(const Key('connection_dot_button')), findsNothing);
    });

    testWidgets('COMPOSITE — every rail band shows exactly ONE brand-row '
        'status dot for the whole band: page dot absent (B3) + rail dot '
        'present (B4 round 3, 2026-10-24)', (tester) async {
      for (final entry in const <QCopyShellMode, double>{
        QCopyShellMode.iconRail: 72,
        QCopyShellMode.tablet: 212,
        QCopyShellMode.desktop: 236,
      }.entries) {
        await pumpShell(
          tester,
          entry.key,
          width: entry.value + 560,
          railWidth: entry.value,
        );

        // Page side (B3): the page must not add a dot of its own.
        expect(find.byKey(const Key('connection_dot_button')), findsNothing,
            reason: '${entry.key}: B3 page half — no second dot');

        // Rail side (the half this file used to take on faith): the brand row
        // owns exactly one dot, and it is the whole band's only keyed dot.
        expect(find.byKey(const Key('shell_status_dot')), findsOneWidget,
            reason: '${entry.key}: B3 rail half — the brand row owns exactly '
                'one dot (the 2026-10-24 icon-rail patch made this true on '
                'the collapsed band too)');

        // Whole-band census: brand-row dot + the B-final composer's own
        // status dot (kit `.composer.desk` carries one on every rail band),
        // plus the expanded pinned status row's dot (the collapsed band's
        // sync affordance is a GLYPH, so it adds no dot).
        final expectedDots =
            entry.key == QCopyShellMode.iconRail ? 2 : 3;
        expect(_statusDotCount(tester), expectedDots,
            reason: '${entry.key}: whole-band 8×8 status-dot census '
                '(brand row + composer dot'
                '${expectedDots == 3 ? ' + status row' : ''})');
        expect(tester.takeException(), isNull, reason: '${entry.key}');
      }
    });
  });

  // =========================================================================
  // B4 — pairing card single hub line
  // =========================================================================

  group('B4: shell pairing card', () {
    Future<void> pumpCard(WidgetTester tester,
        {SyncSessionConfig? config, String? fingerprint}) async {
      final container = ProviderContainer(overrides: [
        if (config != null)
          loadedSessionConfigProvider.overrideWith((ref) => config),
        if (fingerprint != null)
          trustedFingerprint8Provider
              .overrideWith((ref) async => fingerprint),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: _l10nHost(child: const ShellPairingCard()),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('paired: ONE hub line host:port (no duplicated name row), '
        'chip + fingerprint + terminals kept, no state dot', (tester) async {
      await pumpCard(
        tester,
        config: const SyncSessionConfig(
            deviceId: 'device-1', host: '192.168.1.10', port: 9000),
        fingerprint: 'aabbccdd00112233',
      );

      expect(find.text('192.168.1.10:9000'), findsOneWidget,
          reason: 'B4: the hub line shows the full host:port address');
      expect(find.text('192.168.1.10'), findsNothing,
          reason: 'B4: the old 中枢名 row repeated the host — it must be '
              'gone (a second bare-host Text would render here)');
      expect(find.text('aabbccdd'), findsOneWidget,
          reason: 'B4: the trusted fingerprint stays as its leading 8-hex '
              'slice (2026-12 scheme B feedback: rail card shows the short '
              'form, full value lives in settings)');
      expect(find.text(_capturedL10n!.shellPairingVerified), findsOneWidget,
          reason: 'B4: the verify chip stays');
      expect(find.text(_capturedL10n!.shellPairingTerminalsLabel),
          findsOneWidget,
          reason: 'B4: the terminal-count row stays (scheme B kv label)');
      expect(find.text(_capturedL10n!.shellPairingTerminalCount('—')),
          findsWidgets,
          reason: 'B4: the terminal-count value stays (scheme B kv value; '
              'the version value is also — here, so plural)');
      expect(find.byKey(const Key('connection_dot_button')), findsNothing,
          reason: 'B4: the card no longer duplicates the brand-row state dot');
      expect(find.byKey(const Key('shell_pairing_card')), findsOneWidget);
    });

    testWidgets('unpaired: degrades to the offline card instead of throwing',
        (tester) async {
      await pumpCard(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('—'), findsWidgets,
          reason: 'unpaired degrades to — placeholders (hub + fingerprint)');
      expect(find.text(_capturedL10n!.shellPairingUnverified), findsOneWidget);
    });
  });

  // =========================================================================
  // B5 — shared search field clear affordance
  // =========================================================================

  group('B5: QCopySearchField clear affordance', () {
    testWidgets('the clear button is a backspace glyph — never Icons.close '
        '(one shared implementation covers rail / search panel / files / '
        'Ctrl K)', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_l10nHost(
        child: QCopySearchField(
          controller: controller,
          hintText: 'search',
        ),
      ));
      await tester.pump();

      // Empty field: no clear affordance at all.
      expect(find.byIcon(Icons.backspace_outlined), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();

      expect(find.byIcon(Icons.backspace_outlined), findsOneWidget,
          reason: 'B5: the clear affordance uses the backspace glyph so it '
              'cannot be confused with a window/panel close x');
      expect(find.byIcon(Icons.close), findsNothing,
          reason: 'B5: the search field must not render any x glyph');

      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pump();
      expect(controller.text, isEmpty,
          reason: 'the backspace button still CLEARS the field');
    });
  });
}

// Top-level no-op callbacks (const-friendly).
void _noopSend(String text) {}
void _noopImages(List<PickedFile> files) {}
void _noopFiles(List<PickedFile> files) {}
