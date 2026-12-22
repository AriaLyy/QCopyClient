// QA independent regression suite — B4 (2026-11 user report):
// the desktop/tablet chat page kept the WHOLE AppBar strip rendered above
// the chat pane (an empty title bar with search + filter + settings that
// the rail already duplicates). The fix: with a rail mounted
// (shell mode iconRail / tablet / desktop) the assistant page renders NO
// Scaffold.appBar at all. A first round relocated the one non-duplicated
// action — the type filter — into a slim right-aligned row at the top of
// the chat pane; the user then rejected that row too, so the shell-band
// pane is now chrome-free: bubbles (A12 banner included) + composer, and
// type filtering for the shell band lives in the Ctrl+K summary panel's
// tabs. Shell `none` (phones) keeps the full legacy AppBar untouched.
//
// Written by QA from the bug report + design intent, NOT from the fix
// diff — every assertion below re-derives the expected behaviour:
//
//   ① mode matrix: none → AppBar + dot + search + filter + settings;
//      every rail mode → NO AppBar, NO search toggle, NO settings icon,
//      NO connection dot and NO filter control of any kind.
//   ② pane-top geometry (desktop mode): no AppBar-sized strip above the
//      pane and no control hugging the top edge — the A12 banner (the
//      pane's first real content) starts at the very top.
//   ③ the shell-band stream is unfiltered by default and exposes no
//      filter anchor / tooltip (the a11y contract is verified on the band
//      that still owns the anchor — see ⑤).
//   ④ layout completeness: with a rail + populated banner + transcript,
//      the pane lays out clean (no overflow, no empty strip, composer +
//      stream + banner all mounted).
//   ⑤ phone zero regression (360×640, shell none): full AppBar chrome
//      (filter included, as a labelled button) and the legacy composer,
//      untouched.
library;

import 'dart:ui' show SemanticsFlag;

// `ConnectionState` names two different types (Flutter's async wrapper vs the
// kernel's connection lifecycle); this probe speaks the kernel one.
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart'
    show missedFilesBannerProvider;
import 'package:qcopy_app/core/di/instant_read_providers.dart'
    show resumeClipReaderProvider;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart'
    show clipSendServiceProvider;
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart' show ShellNavRail;
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/shell/shell_sync_status.dart' show ShellSyncStatus;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart'
    show ConnectionStatusColor, QCopyTheme;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart'
    show QCopyKeyHint;
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_app/presentation/shared/widgets/missed_files_banner.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart'
    show MissedFileEntry, MissedFilesBannerState;
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test doubles (minimal harness — the page renders, nothing more)
// ---------------------------------------------------------------------------

class _FakeLocalStore implements LocalStore {
  _FakeLocalStore([List<RecentItem> initial = const []])
      : items = [...initial];

  final List<RecentItem> items;

  @override
  Future<void> close() async {}

  @override
  Future<void> delete(String dedupHash) async {
    items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [...items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<void> upsert(RecentItem record) async {
    final idx = items.indexWhere((i) => i.dedupHash == record.dedupHash);
    if (idx < 0) {
      items.add(record);
    } else {
      items[idx] = record;
    }
  }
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

class _ScriptedPush {
  Future<PushClipResult> call(PushClipPayload payload) async =>
      const PushClipResult(accepted: true, duplicate: false, serverTs: 1);
}

ClipSendService _sendService() {
  return ClipSendService(
    push: _ScriptedPush().call,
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

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const _textItem = RecentItem(
  dedupHash: 't1',
  type: ClipItemType.text,
  payload: 'quarterly report',
  serverTs: 300,
  clientTs: 300,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

const _fileItem = RecentItem(
  dedupHash: 'f1',
  type: ClipItemType.fileLarge,
  payload: 'report.zip',
  serverTs: 200,
  clientTs: 200,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

Future<ProviderContainer> _pumpInto(
  WidgetTester tester, {
  required QCopyShellMode shellMode,
  bool desktopHost = false,
  double width = 800,
  double height = 800,
  List<RecentItem> items = const [],
  Locale? locale,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: [
    syncLocalStoreProvider.overrideWithValue(_FakeLocalStore(items)),
    clipSendServiceProvider.overrideWithValue(_sendService()),
    mobileDownloadServiceProvider.overrideWithValue(FakeMobileDownloadService()),
    filePickerProvider.overrideWithValue(_NoopPicker()),
    clipboardProvider.overrideWithValue(_RecordingClipboard()),
    pinChannelProvider.overrideWithValue(_RecordingPinChannel()),
    isDesktopHostProvider.overrideWithValue(desktopHost),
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
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: QCopyShellScope(
        mode: shellMode,
        child: const AssistantPage(),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
  return container;
}

void main() {
  // =========================================================================
  // ① Mode matrix
  // =========================================================================

  group('B4-QA ① shell-mode chrome matrix', () {
    testWidgets('mode none: the full legacy AppBar stays — dot + search + '
        'filter + settings, one AppBar, nothing lost', (tester) async {
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.none,
        desktopHost: false,
        width: 360,
        height: 640,
        items: const [_textItem],
      );

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.appBar, isA<AppBar>(),
          reason: 'AC5 zero regression: with no rail the page keeps its '
              'AppBar');

      expect(find.byKey(const Key('connection_dot_button')), findsOneWidget);
      expect(find.byKey(const Key('assistant_search_toggle')), findsOneWidget);
      expect(find.byKey(const Key('assistant_filter_toggle')), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    });

    testWidgets('every rail mode: NO AppBar, NO search / settings / dot / '
        'filter — and the Scaffold appBar slot is literally null (no empty '
        'strip)', (tester) async {
      for (final mode in QCopyShellMode.values.where((m) => m != QCopyShellMode.none)) {
        await _pumpInto(
          tester,
          shellMode: mode,
          desktopHost: true,
          width: 1200,
          height: 800,
          items: const [_textItem],
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.appBar, isNull,
            reason: '$mode: the user report is an EMPTY TITLE STRIP — the '
                'appBar slot itself must be null, not a hollow AppBar');

        expect(find.byKey(const Key('assistant_search_toggle')), findsNothing,
            reason: '$mode: search lives in the rail search field (P1-3)');
        expect(find.byIcon(Icons.settings_outlined), findsNothing,
            reason: '$mode: settings lives in the rail tab');
        expect(find.byKey(const Key('connection_dot_button')), findsNothing,
            reason: '$mode: the rail brand row owns the dot (B3 dedup)');

        // No filter control survives either: the user rejected the
        // relocated body row (2026-11 follow-up) — the pane is chrome-free.
        expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing,
            reason: '$mode: the type filter must NOT float over the chat '
                'pane — the shell band is bubbles + composer only, and '
                'filtering lives in the Ctrl+K summary panel tabs');
        expect(tester.takeException(), isNull, reason: '$mode');
      }
    });
  });

  // =========================================================================
  // ② Pane-top geometry (no strip above the pane, no floating control)
  // =========================================================================

  group('B4-QA ② shell-band pane top (desktop mode)', () {
    testWidgets('nothing sits above the transcript — the stream starts at '
        'the very TOP of the chat pane', (tester) async {
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
        width: 1200,
        height: 800,
        items: const [_textItem],
      );

      final streamTop = tester.getTopLeft(
        find.byKey(const Key('assistant_history_list')),
      ).dy;

      // An AppBar (56px+) left above the pane would push the stream down by
      // at least that much, and the rejected filter row reserved ~40 more.
      expect(streamTop, lessThan(24),
          reason: 'B4: no AppBar-sized strip and no relocated row may '
              'reserve height above the stream (got dy=$streamTop, an AppBar '
              'strip would put it at ≥56)');
    });

    testWidgets('the pane top-right corner belongs to the stream itself — '
        'no floating control', (tester) async {
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
        width: 1200,
        height: 800,
        items: const [_textItem],
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantPage)),
      )!;

      // 2026-11 follow-up: the right-aligned filter row was rejected — no
      // anchor and no tooltip may appear on the shell band.
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing);
      expect(find.byTooltip(l10n.assistantFilterTooltip), findsNothing);

      // …and that corner is filled by the transcript, edge to edge.
      final stream = tester.getRect(
        find.byKey(const Key('assistant_history_list')),
      );
      expect(stream.top, lessThan(24),
          reason: 'no strip above the stream (top=${stream.top})');
      expect(stream.right, greaterThan(1200 - 1),
          reason: 'the stream owns the pane width — the old right-aligned '
              'row is gone (right=${stream.right} of a 1200-wide pane)');
    });

    testWidgets('the A12 banner is the pane\'s first row — nothing renders '
        'above it', (tester) async {
      final container = await _pumpInto(
        tester,
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
        width: 1200,
        height: 800,
        items: const [_textItem],
      );

      container.read(missedFilesBannerProvider.notifier).state =
          MissedFilesBannerState.empty.append(const MissedFileEntry(
        filename: 'big.bin',
        size: 1024,
        storageKey: 'key-1',
      ));
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantPage)),
      )!;

      expect(find.text(l10n.bannerMissedFilesTitle(1)), findsOneWidget);

      // The banner now takes the pane top; nothing (AppBar strip, filter
      // row) sits above it.
      final bannerRect = tester.getRect(find.byType(MissedFilesBanner));
      expect(bannerRect.top, lessThan(24),
          reason: 'B4: the banner is the chat pane\'s first row '
              '(top=${bannerRect.top})');
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing);
      expect(find.byTooltip(l10n.assistantFilterTooltip), findsNothing);

      // 液态玻璃 B (float chat stage): the stream runs full-bleed — the
      // banner floats over its top edge, the list stays at the pane top.
      final streamTop = tester.getTopLeft(
        find.byKey(const Key('assistant_history_list')),
      ).dy;
      expect(streamTop, lessThan(1),
          reason: 'the stream stays at the pane top under the floating '
              'banner (stream=$streamTop, banner.bottom=${bannerRect.bottom})');
    });
  });

  // =========================================================================
  // ③ The shell band exposes no filter surface at all
  // =========================================================================

  group('B4-QA ③ shell-band filter surface is absent', () {
    testWidgets('no filter anchor / tooltip appears, and the shared filter '
        'state is untouched (the stream shows every type)', (tester) async {
      final container = await _pumpInto(
        tester,
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
        width: 1200,
        height: 800,
        items: const [_textItem, _fileItem],
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantPage)),
      )!;

      // No anchor and no tooltip → there is no dropdown to open.
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing);
      expect(find.byTooltip(l10n.assistantFilterTooltip), findsNothing);
      expect(
          find.descendant(
            of: find.byWidgetPredicate((w) => w is PopupMenuItem),
            matching: find.text(l10n.filterFile),
          ),
          findsNothing,
          reason: 'no filter menu can be opened on the shell band');

      // The notifier state is the default: the pane never narrows behind
      // the user's back — type filtering is the Ctrl+K panel's job.
      expect(
          container.read(assistantNotifierProvider).value!.filter,
          AssistantFilter.all,
          reason: 'the shell band carries no hidden filter state');
      expect(find.text('quarterly report'), findsOneWidget);
      expect(find.text('report.zip'), findsOneWidget);
    });
  });

  // =========================================================================
  // ④ Layout completeness with a rail (no empty strip, no overflow)
  // =========================================================================

  group('B4-QA ④ shell-band layout completeness', () {
    testWidgets('banner + transcript + composer all lay out clean at '
        'desktop width with the AppBar gone', (tester) async {
      final container = await _pumpInto(
        tester,
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
        width: 1200,
        height: 800,
        items: const [_textItem, _fileItem],
      );

      container.read(missedFilesBannerProvider.notifier).state =
          MissedFilesBannerState.empty.append(const MissedFileEntry(
        filename: 'big.bin',
        size: 1024,
        storageKey: 'key-1',
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'no overflow / layout exception with the AppBar removed');

      // Every pane section is mounted and inside the visible pane.
      expect(find.byType(MissedFilesBanner), findsOneWidget);
      expect(find.byKey(const Key('assistant_history_list')), findsOneWidget);
      expect(find.byKey(const Key('assistant_input_field')), findsOneWidget);

      // The banner is VISIBLE (non-zero height) — no zero-size placeholder
      // hiding a broken column, and no gap where the AppBar used to be.
      final bannerRect = tester.getRect(find.byType(MissedFilesBanner));
      expect(bannerRect.height, greaterThan(0));

      // And the composer is reachable at the pane bottom (not pushed off
      // by a phantom top strip).
      final composerRect =
          tester.getRect(find.byKey(const Key('assistant_input_field')));
      expect(composerRect.bottom, lessThanOrEqualTo(800),
          reason: 'the composer must stay fully inside the pane');
      expect(composerRect.top, greaterThan(bannerRect.top));
    });

    testWidgets('empty transcript + rail mode: the empty placeholder '
        'renders without the AppBar and without exceptions', (tester) async {
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.tablet,
        desktopHost: true,
        width: 900,
        height: 800,
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing,
          reason: 'the shell band renders no filter control (2026-11 '
              'follow-up: the relocated row was rejected too)');
      expect(find.byKey(const Key('assistant_input_field')), findsOneWidget);
      // No phantom chrome: nothing AppBar-shaped anywhere.
      expect(find.byType(AppBar), findsNothing);
    });
  });

  // =========================================================================
  // ⑤ Phone zero regression (360×640, shell none)
  // =========================================================================

  group('B4-QA ⑤ phone zero regression (360×640, none)', () {
    testWidgets('the phone keeps the full AppBar chrome and the legacy '
        'composer — the fix changes NOTHING below 480', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.none,
        desktopHost: false,
        width: 360,
        height: 640,
        items: const [_textItem],
      );

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byKey(const Key('connection_dot_button')), findsOneWidget);
      expect(find.byKey(const Key('assistant_search_toggle')), findsOneWidget);
      expect(find.byKey(const Key('assistant_filter_toggle')), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);

      // The AppBar filter is IN the AppBar: it renders inside the AppBar
      // strip (<56px) and exactly ONE instance exists (findsOneWidget
      // above) — the shell band renders no filter control at all.
      final filterTop = tester.getTopLeft(
        find.byKey(const Key('assistant_filter_toggle')),
      ).dy;
      expect(filterTop, lessThan(56),
          reason: 'AC5: on the phone band the filter stays an AppBar action '
              '(got dy=$filterTop — a body row would render below the '
              '56px AppBar strip)');

      // The anchor's a11y contract (B4-QA ③ probed it on the shell band
      // while the relocated row existed; the row is gone, the contract is
      // not) — a labelled button on the band that still owns the control.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantPage)),
      )!;
      final anchor = tester.getSemantics(
        find.bySemanticsLabel(l10n.assistantFilterTooltip),
      );
      expect(anchor.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue,
          reason: 'AC5: the AppBar filter stays a labelled button');

      // Legacy phone composer: "+" sheet entry, no desktop upload chrome.
      expect(find.byKey(const Key('assistant_attach_menu')), findsOneWidget);
      expect(find.byKey(const Key('assistant_upload_button')), findsNothing);
      expect(find.byKey(const Key('assistant_upload_file_button')),
          findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });

  // =========================================================================
  // ⑥ Per-band pane-top geometry (all four bands, one test each)
  //
  // ①/② already prove the two ends of the matrix on the widest band; this
  // group re-derives the geometry on EVERY band so the 480–640 icon-rail and
  // the tablet band cannot silently keep a strip the desktop band dropped.
  // =========================================================================

  group('B4-QA ⑥ per-band pane-top geometry', () {
    const cases = <QCopyShellMode, Size>{
      QCopyShellMode.none: Size(360, 640),
      QCopyShellMode.iconRail: Size(560, 800),
      QCopyShellMode.tablet: Size(900, 800),
      QCopyShellMode.desktop: Size(1200, 800),
    };

    for (final entry in cases.entries) {
      final mode = entry.key;
      final size = entry.value;
      final isPhoneBand = mode == QCopyShellMode.none;

      testWidgets(
          '$mode @ ${size.width.toInt()}×${size.height.toInt()}: '
          '${isPhoneBand ? "AppBar strip retained" : "no strip above the pane"}'
          ' and the pane reads [banner][stream]', (tester) async {
        final container = await _pumpInto(
          tester,
          shellMode: mode,
          desktopHost: !isPhoneBand,
          width: size.width,
          height: size.height,
          items: const [_textItem, _fileItem],
          // The phone band runs in zh: under the FlutterTest font every glyph
          // is a square em box, so the A12 banner's EN action label ("Turn on
          // notifications", 21 chars ≈ 294px at labelLarge) overflows a 360dp
          // row by 123px and inflates the banner to ~700px tall — a
          // measurement artifact of the test font (measured: en overflows
          // 360…480dp, 2.5px left at 480; zh clean at every width), not a
          // product defect and not part of the B4 change (missed_files_banner
          // / qcopy_banner are untouched by it). zh — the app's primary
          // locale — renders the banner in one line, which is what this
          // geometry probe needs.
          locale: isPhoneBand ? const Locale('zh') : null,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AssistantPage)),
        )!;

        // (a) the top strip: present on the phone band, literally absent once
        //     a rail is mounted — verified by widget presence, not by height.
        expect(find.byType(AppBar),
            isPhoneBand ? findsOneWidget : findsNothing,
            reason: '$mode: AppBar presence');
        expect(find.byKey(const Key('assistant_filter_toggle')),
            isPhoneBand ? findsOneWidget : findsNothing,
            reason: '$mode: filter anchor');
        expect(find.byTooltip(l10n.assistantFilterTooltip),
            isPhoneBand ? findsOneWidget : findsNothing,
            reason: '$mode: filter tooltip');

        // (b) stream top before the banner is populated: below the 56px
        //     AppBar on the phone band, at the pane's very edge otherwise.
        final emptyBannerStreamTop = tester.getTopLeft(
          find.byKey(const Key('assistant_history_list')),
        ).dy;
        if (isPhoneBand) {
          expect(emptyBannerStreamTop, greaterThanOrEqualTo(kToolbarHeight),
              reason: 'none: the AppBar strip stays (top=$emptyBannerStreamTop)');
        } else {
          expect(emptyBannerStreamTop, 0.0,
              reason: '$mode: the stream must start at the pane top edge '
                  '(got dy=$emptyBannerStreamTop)');
        }

        // (c) pane order [banner][stream] with the A12 banner populated —
        //     adjacent, nothing wedged between them.
        container.read(missedFilesBannerProvider.notifier).state =
            MissedFilesBannerState.empty.append(const MissedFileEntry(
          filename: 'big.bin',
          size: 1024,
          storageKey: 'key-1',
        ));
        await tester.pump();

        final bannerRect = tester.getRect(find.byType(MissedFilesBanner));
        expect(bannerRect.height, greaterThan(0.0),
            reason: '$mode: the banner really renders');
        expect(bannerRect.top,
            moreOrLessEquals(isPhoneBand ? kToolbarHeight : 0.0, epsilon: 0.6),
            reason: '$mode: the banner is the pane\'s first row '
                '(top=${bannerRect.top})');

        final streamTop = tester.getTopLeft(
          find.byKey(const Key('assistant_history_list')),
        ).dy;
        if (isPhoneBand) {
          // Phone flow layout: the stream starts right below the banner.
          expect(streamTop, greaterThanOrEqualTo(bannerRect.bottom - 1),
              reason: 'none: the stream starts right below the banner '
                  '(stream=$streamTop, banner.bottom=${bannerRect.bottom})');
        } else {
          // 液态玻璃 B (float chat stage): the stream runs FULL-BLEED and
          // the banner FLOATS over its top edge — the stream stays at the
          // pane top regardless of the banner's height.
          expect(streamTop, moreOrLessEquals(0.0, epsilon: 0.6),
              reason: '$mode: the stream stays at the pane top under the '
                  'floating banner (stream=$streamTop, '
                  'banner.bottom=${bannerRect.bottom})');
        }
        expect(tester.takeException(), isNull, reason: '$mode');
      });
    }
  });

  // =========================================================================
  // ⑦ The pane top-right strip hosts no control at all
  //
  // ② proves the filter anchor specifically is gone; this one probes the
  // whole strip the user pointed at (a 200×56 corner block) for ANY
  // interactive control, so a differently-shaped float cannot slip through.
  // =========================================================================

  group('B4-QA ⑦ pane top-right strip is transcript, not chrome', () {
    testWidgets('desktop: no IconButton / PopupMenuButton / InkWell / FAB '
        'overlaps the top-right 200×56 strip', (tester) async {
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.desktop,
        desktopHost: true,
        width: 1200,
        height: 800,
        items: const [_textItem, _fileItem],
      );

      const strip = Rect.fromLTWH(1000, 0, 200, kToolbarHeight);

      // Possession: the transcript itself spans that corner…
      final stream = tester.getRect(
        find.byKey(const Key('assistant_history_list')),
      );
      expect(stream.contains(const Offset(1190, 8)), isTrue,
          reason: 'the transcript must own the pane top-right corner '
              '(stream=$stream)');

      // …and no interactive control is rendered over it.
      void expectNoControl(Finder finder, String kind) {
        for (final element in finder.evaluate()) {
          final renderObject = element.renderObject;
          if (renderObject is! RenderBox || !renderObject.hasSize) continue;
          final rect =
              renderObject.localToGlobal(Offset.zero) & renderObject.size;
          expect(rect.overlaps(strip), isFalse,
              reason: 'a $kind (${element.widget.runtimeType}) floats over '
                  'the pane top-right strip (rect=$rect)');
        }
      }

      expectNoControl(find.byType(IconButton), 'button');
      expectNoControl(
          find.byWidgetPredicate((w) => w is PopupMenuButton), 'menu anchor');
      expectNoControl(find.byType(InkWell), 'tap target');
      expectNoControl(find.byType(FloatingActionButton), 'FAB');

      // The exact reported affordance, by key / icon / strip.
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing);
      expect(find.byIcon(Icons.filter_list), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // ⑧ What the AppBar carried must still be reachable on the shell band
  //
  // Deleting the AppBar on every rail band also deletes its entries. The
  // design's answer is "the rail owns search + settings + connection state,
  // Ctrl+K owns the filter" — ⑧ proves the rail half of that claim on BOTH
  // rail layouts (the Ctrl+K half lives in b4_ctk…: see
  // b4_ctrl_k_filter_entry_qa_test.dart).
  //
  // Round 3 (2026-10-24): the icon-rail gap ⑧ originally DOCUMENTED (collapsed
  // rail rendered no search trigger, no brand-row dot, no sync status) was
  // closed by the engineer's shell_nav_rail patch. Those three are now
  // asserted as REQUIRED behaviour on every band — if the icon rail loses them
  // again, ⑧ goes red.
  // =========================================================================

  group('B4-QA ⑧ shell-band reachability of the removed entries', () {
    Future<void> pumpRail(
      WidgetTester tester,
      QCopyShellMode mode, {
      required double width,
      double height = 800,
      ConnectionStatus? connection,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final routeListenable = ValueNotifier<String?>(Routes.assistant);
      addTearDown(routeListenable.dispose);

      await tester.pumpWidget(
        ProviderScope(
          // The rail no longer renders count badges (removed together with
          // the desktop/tablet status bars) — nothing to pin for them.
          // Always overridden (Riverpod forbids changing the override
          // count between pumps of one ProviderScope); default = the
          // offline snapshot the rail would fall back to anyway.
          overrides: [
            liveConnectionStatusProvider.overrideWith(
              (ref) => Stream<ConnectionStatus>.value(
                connection ?? const ConnectionStatus.offline(),
              ),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            // The rail's search entry and status glyph open SmartDialog
            // panels — the same wiring the app installs.
            navigatorObservers: [FlutterSmartDialog.observer],
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: QCopyShellScope(
                mode: mode,
                child: ShellNavRail(
                  mode: mode,
                  routeListenable: routeListenable,
                  topRouteName: () => Routes.assistant,
                  navigatorKey: GlobalKey<NavigatorState>(),
                  width: width,
                ),
              ),
            ),
          ),
        ),
      );
      // Two pumps: the connection-status StreamProvider delivers its first
      // event on a microtask, so one frame would still render the fallback.
      await tester.pump();
      await tester.pump();
    }

    testWidgets('every rail band keeps the settings entry the AppBar lost',
        (tester) async {
      for (final entry in const <QCopyShellMode, double>{
        QCopyShellMode.iconRail: 72,
        QCopyShellMode.tablet: 212,
        QCopyShellMode.desktop: 236,
      }.entries) {
        await pumpRail(tester, entry.key, width: entry.value + 400);

        expect(find.byKey(const Key('shell_nav_settings')), findsOneWidget,
            reason: '${entry.key}: settings must stay reachable once the '
                'AppBar settings icon is gone');
        expect(find.byKey(const Key('shell_nav_chat')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_files')), findsOneWidget);
      }
    });

    testWidgets('the search entry survives on EVERY band — the icon rail '
        'degrades the field to an icon button, the expanded rail keeps the '
        'field', (tester) async {
      // Expanded (tablet): the full field, labelled by its placeholder.
      await pumpRail(tester, QCopyShellMode.tablet, width: 900);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ShellNavRail)),
      )!;
      expect(find.byKey(const Key('shell_search_field')), findsOneWidget,
          reason: 'P1-3: the rail search field opens the same SmartDialog as '
              'the removed AppBar search icon');
      expect(find.text(l10n.shellSearchPlaceholder), findsOneWidget,
          reason: 'expanded: the field carries its placeholder');
      expect(find.byType(QCopyKeyHint), findsOneWidget,
          reason: 'expanded: the ⌘K / Ctrl K caps are still part of the field '
              '(the collapse variant must not leak into the wide rail)');

      // Expanded field still opens the panel (the round-3 change added the
      // `collapsed` flag to the shared trigger — the wide path must not rot).
      await tester.tap(find.byKey(const Key('shell_search_field')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant_search_dialog_close')),
          findsOneWidget,
          reason: 'expanded: the field opens the same panel');
      // Close it again before tearing the tree down. SmartDialog's layer
      // registry is process-wide: a panel left open here still "exists" for
      // the next test, whose opener is idempotent by tag (2026-12: the rail
      // field and the in-app shortcut share ONE panel and never stack) —
      // the leaked layer would turn its tap into a silent no-op.
      await tester.tap(find.byKey(const Key('assistant_search_dialog_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant_search_dialog_close')),
          findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());

      // Collapsed (icon rail, the 480–640 desktop band): the SAME key, an
      // icon-only button; its affordance is carried by the tooltip because
      // 72px has no room for the placeholder.
      await pumpRail(tester, QCopyShellMode.iconRail, width: 560);
      expect(find.byKey(const Key('shell_search_field')), findsOneWidget,
          reason: 'B4 round 3: the band whose AppBar was removed must keep a '
              'search entry — the collapsed rail renders it as an icon');
      expect(
        find.byTooltip(l10n.assistantSearchTooltip),
        findsOneWidget,
        reason: 'collapsed: the icon button needs its tooltip to be '
            'discoverable',
      );
      expect(find.text(l10n.shellSearchPlaceholder), findsNothing,
          reason: 'collapsed: no placeholder in a 72px strip');

      // And on the desktop band too (the widest expanded layout).
      await pumpRail(tester, QCopyShellMode.desktop, width: 1200);
      expect(find.byKey(const Key('shell_search_field')), findsOneWidget);
    });

    testWidgets('tapping the collapsed search icon really opens the shared '
        'search panel (reachability, not just a rendered button)',
        (tester) async {
      await pumpRail(tester, QCopyShellMode.iconRail, width: 560);

      await tester.tap(find.byKey(const Key('shell_search_field')));
      await tester.pumpAndSettle();

      // The SmartDialog panel the removed AppBar icon used to open.
      expect(find.byKey(const Key('assistant_search_dialog_close')),
          findsOneWidget,
          reason: 'the collapsed entry must open the panel, not a dead tap');
      expect(find.byKey(const Key('assistant_search_field')), findsOneWidget,
          reason: 'the panel carries the real query field');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the brand row owns exactly ONE connection dot on every band',
        (tester) async {
      for (final entry in const <QCopyShellMode, double>{
        QCopyShellMode.iconRail: 72,
        QCopyShellMode.tablet: 212,
        QCopyShellMode.desktop: 236,
      }.entries) {
        await pumpRail(tester, entry.key, width: entry.value + 400);

        final dot = find.byKey(const Key('shell_status_dot'));
        expect(dot, findsOneWidget,
            reason: '${entry.key}: with no AppBar dot, the rail must carry '
                'the connection state (B3 holds on the icon rail too)');
        expect(
          find.descendant(
              of: find.byKey(const Key('shell_brand_row')), matching: dot),
          findsOneWidget,
          reason: '${entry.key}: the dot lives in the brand row',
        );

        // It really is the 8×8 status dot (a circle), not a stray container.
        final rect = tester.getRect(dot);
        expect(rect.width, 8.0, reason: '${entry.key}: dot width');
        expect(rect.height, 8.0, reason: '${entry.key}: dot height');
        final box = tester.widget<Container>(dot);
        expect((box.decoration! as BoxDecoration).shape, BoxShape.circle);
      }
    });

    testWidgets('the collapsed status chrome is LIVE, not a static '
        'decoration — the dot colour and the glyph follow the connection '
        'state', (tester) async {
      // One tree, one state: Riverpod forbids changing the override set
      // between pumps of a scope, so the online run is its own pump.
      await pumpRail(
        tester,
        QCopyShellMode.iconRail,
        width: 560,
        connection: const ConnectionStatus(state: ConnectionState.online),
      );

      final box = tester.widget<Container>(
        find.byKey(const Key('shell_status_dot')),
      );
      final dotColor = (box.decoration! as BoxDecoration).color!;
      final brightness =
          Theme.of(tester.element(find.byType(ShellNavRail))).brightness;
      expect(
        dotColor,
        QCopyTheme.statusColor(ConnectionStatusColor.online, brightness),
        reason: 'online: the brand-row dot uses the shared status mapping',
      );
      expect(
        dotColor,
        isNot(QCopyTheme.statusColor(
            ConnectionStatusColor.offline, brightness)),
        reason: 'the dot must be driven by the state, not painted once',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('shell_sync_status_button')),
          matching: find.byIcon(Icons.cloud_done_outlined),
        ),
        findsOneWidget,
        reason: 'online → the online glyph',
      );

      // Expanded band answers to the same state (no drift between layouts).
      // (Fresh tree: same provider override, so no override-set change.)
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpRail(
        tester,
        QCopyShellMode.tablet,
        width: 900,
        connection: const ConnectionStatus(state: ConnectionState.online),
      );
      final expandedBox = tester.widget<Container>(
        find.byKey(const Key('shell_status_dot')),
      );
      expect(
        (expandedBox.decoration! as BoxDecoration).color,
        QCopyTheme.statusColor(ConnectionStatusColor.online, brightness),
        reason: 'expanded brand-row dot follows the state too',
      );
      expect(find.byType(ShellSyncStatus), findsOneWidget);
    });

    testWidgets('the sync status stays one affordance per band — a status '
        'button when collapsed, the full line when expanded', (tester) async {
      // Collapsed: a status GLYPH button (not a second dot / second row).
      await pumpRail(tester, QCopyShellMode.iconRail, width: 560);
      expect(find.byKey(const Key('shell_sync_status_button')), findsOneWidget,
          reason: 'the icon rail must keep the sync state reachable');
      expect(find.byType(ShellSyncStatus), findsNothing,
          reason: 'collapsed: no second status row in a 72px strip');
      expect(
        find.descendant(
          of: find.byKey(const Key('shell_sync_status_button')),
          matching: find.byIcon(Icons.cloud_off_outlined),
        ),
        findsOneWidget,
        reason: 'offline snapshot → the offline glyph',
      );

      // Expanded: the full line, and the collapsed-only button is gone.
      await pumpRail(tester, QCopyShellMode.tablet, width: 900);
      expect(find.byKey(const Key('shell_sync_status')), findsOneWidget);
      expect(find.byType(ShellSyncStatus), findsOneWidget);
      expect(find.byKey(const Key('shell_sync_status_button')), findsNothing,
          reason: 'expanded: no duplicate collapsed glyph');
    });

    testWidgets('the collapsed rail fits its 480–640 band without overflow',
        (tester) async {
      for (final width in const [481.0, 560.0, 639.0]) {
        await pumpRail(tester, QCopyShellMode.iconRail,
            width: width, height: 640);
        expect(tester.takeException(), isNull,
            reason: 'icon rail @ ${width.toInt()}×640 must not overflow');
        expect(find.byKey(const Key('shell_search_field')), findsOneWidget);
        expect(find.byKey(const Key('shell_status_dot')), findsOneWidget);
        expect(find.byKey(const Key('shell_sync_status_button')),
            findsOneWidget);
      }
    });

    testWidgets('the collapsed status button opens the SAME sync copy the '
        'expanded line prints (tap + tooltip, no second wording)',
        (tester) async {
      await pumpRail(tester, QCopyShellMode.iconRail, width: 560);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ShellNavRail)),
      )!;
      // Offline snapshot in this harness → syncStatusLine(0, 1).
      final line = l10n.syncStatusLine(0, 1);

      expect(find.byTooltip(line), findsOneWidget,
          reason: 'collapsed: the glyph carries the line as its tooltip');

      await tester.tap(find.byKey(const Key('shell_sync_status_button')));
      await tester.pumpAndSettle();
      expect(find.text(line), findsWidgets,
          reason: 'collapsed: the tap opens a SmartDialog printing the exact '
              'same syncStatusLine copy');
      expect(tester.takeException(), isNull);

      // The expanded band prints that very string in its pinned status row —
      // one copy source, two layouts.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpRail(tester, QCopyShellMode.tablet, width: 900);
      expect(find.text(line), findsOneWidget,
          reason: 'expanded: the pinned line reads the same string');
      expect(
        find.descendant(
          of: find.byKey(const Key('shell_sync_status')),
          matching: find.text(line),
        ),
        findsOneWidget,
        reason: 'expanded: the copy lives in the status row itself',
      );
    });

    testWidgets('dot census per band: ONE dot on the icon rail, brand-row + '
        'status-row dots on the expanded rail, ONE AppBar dot on the phone',
        (tester) async {
      // Counts every 8×8 circular status dot in the tree — the shared shape
      // used by the rail brand row, the expanded status row and the phone
      // AppBar, so a stray 4th dot cannot hide behind a different key.
      int dotCount() {
        var count = 0;
        final candidates = find.byWidgetPredicate((w) {
          final decoration = switch (w) {
            Container(:final decoration) => decoration,
            AnimatedContainer(:final decoration) => decoration,
            _ => null,
          };
          return decoration is BoxDecoration &&
              decoration.shape == BoxShape.circle;
        });
        for (final element in candidates.evaluate()) {
          final renderObject = element.renderObject;
          if (renderObject is! RenderBox || !renderObject.hasSize) continue;
          if (renderObject.size == const Size(8, 8)) count++;
        }
        return count;
      }

      // Collapsed icon rail: the brand row owns the only dot (the sync
      // affordance is a GLYPH, not a second dot).
      await pumpRail(tester, QCopyShellMode.iconRail, width: 560);
      expect(dotCount(), 1, reason: 'icon rail: exactly one dot');
      expect(find.byKey(const Key('shell_status_dot')), findsOneWidget);

      // Expanded rails: brand row dot + the status row's own dot.
      for (final entry in const <QCopyShellMode, double>{
        QCopyShellMode.tablet: 900,
        QCopyShellMode.desktop: 1200,
      }.entries) {
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpRail(tester, entry.key, width: entry.value);
        expect(dotCount(), 2,
            reason: '${entry.key}: brand-row dot + status-row dot, no more');
        expect(find.byKey(const Key('shell_status_dot')), findsOneWidget,
            reason: '${entry.key}: only the brand-row dot carries the key');
      }

      // Phone band (shell none): the AppBar dot is the only one — no rail dot
      // exists because no rail is mounted. (The phone dot is a 12px
      // `titlebar_status_dot` inside its 48px touch target, not the rail's
      // 8px shape, so it is asserted by key rather than by size.)
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpInto(
        tester,
        shellMode: QCopyShellMode.none,
        width: 360,
        height: 640,
        items: const [_textItem],
      );
      expect(find.byKey(const Key('connection_dot_button')), findsOneWidget,
          reason: 'phone: the AppBar owns its single dot button');
      expect(find.byKey(const Key('titlebar_status_dot')), findsOneWidget,
          reason: 'phone: exactly one painted dot');
      expect(find.byKey(const Key('shell_status_dot')), findsNothing,
          reason: 'phone: no rail dot without a rail');
      expect(find.byKey(const Key('shell_sync_status_button')), findsNothing,
          reason: 'phone: no rail status button without a rail');
    });

    testWidgets('collapsed controls keep the a11y contract of the band that '
        'still had them (button + the same labels)', (tester) async {
      final semantics = tester.ensureSemantics();

      await pumpRail(tester, QCopyShellMode.iconRail, width: 560);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ShellNavRail)),
      )!;

      final search = tester
          .getSemantics(find.byKey(const Key('shell_search_field')))
          .getSemanticsData();
      expect(search.hasFlag(SemanticsFlag.isButton), isTrue,
          reason: 'collapsed search is a button');
      expect(search.label, contains(l10n.assistantSearchTooltip),
          reason: 'collapsed search is labelled like the AppBar icon was');

      final status = tester
          .getSemantics(find.byKey(const Key('shell_sync_status_button')))
          .getSemanticsData();
      expect(status.hasFlag(SemanticsFlag.isButton), isTrue,
          reason: 'the collapsed status glyph is a button');
      expect(status.label, l10n.syncStatusLine(0, 1),
          reason: 'its label is the same sync line');

      // The expanded field keeps the identical search label.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpRail(tester, QCopyShellMode.tablet, width: 900);
      final expandedSearch = tester
          .getSemantics(find.byKey(const Key('shell_search_field')))
          .getSemanticsData();
      expect(expandedSearch.hasFlag(SemanticsFlag.isButton), isTrue);
      expect(expandedSearch.label, contains(l10n.assistantSearchTooltip));
      semantics.dispose();
    });
  });
}
