// QA independent verification tests (scheme E, 2026-10) — written by QA, not
// the implementing engineer. Three edge areas the engineer's suite does not
// pin:
//
//   1. shell-mode resolution matrix (AC4/AC5 + P1-1 iconRail band);
//   2. the upload bar's unified-pick routing (P0-7): image-extension picks go
//      to the byte path, everything else streams, an UNREADABLE image pick
//      must NOT be dropped;
//   3. the summary panel's horizontal card flow under many cards (AC11
//      "横向滚动卡片流"): the flow must scroll, never overflow.
library;

import 'dart:io' show Directory, File;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show filePickerProvider;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/summary/summary_card.dart';
import 'package:qcopy_app/features/history/summary/summary_panel_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('resolveShellMode matrix (AC4/AC5, P1-1)', () {
    test('below 480: desktop keeps no shell, phone gets the mobile shell '
        '(FR-3, 2026-12-17)', () {
      expect(
        resolveShellMode(479, isDesktopHost: true),
        QCopyShellMode.none,
      );
      expect(
        resolveShellMode(479, isDesktopHost: false),
        QCopyShellMode.mobile,
      );
    });

    test('the 480–640 gap band splits on the host kind only', () {
      expect(
        resolveShellMode(480, isDesktopHost: true),
        QCopyShellMode.iconRail,
      );
      expect(
        resolveShellMode(639.5, isDesktopHost: true),
        QCopyShellMode.iconRail,
      );
      // A large phone at the same width gets the mobile glass shell (FR-3):
      // top capsule + bottom tab bar, whatever the width.
      expect(
        resolveShellMode(639.5, isDesktopHost: false),
        QCopyShellMode.mobile,
      );
      expect(
        resolveShellMode(1000, isDesktopHost: false),
        QCopyShellMode.desktop,
      );
    });

    test('640 opens the tablet rail, 1000 widens to the desktop rail', () {
      // 液态玻璃 B bands (2026-12, B-final): the desktop host's 640–899 band
      // is the narrow icon dock; ≥900 is the 236px glass sidebar (the old
      // 1000 threshold is gone).
      expect(
        resolveShellMode(640, isDesktopHost: true),
        QCopyShellMode.iconRail,
      );
      expect(
        resolveShellMode(899, isDesktopHost: true),
        QCopyShellMode.iconRail,
      );
      expect(
        resolveShellMode(900, isDesktopHost: true),
        QCopyShellMode.desktop,
      );
      expect(
        resolveShellMode(1000, isDesktopHost: true),
        QCopyShellMode.desktop,
      );
      // Touch hosts keep the tablet rail for the 640–999 band (an Android
      // tablet IS a non-desktop host and still gets the two-pane rail).
      expect(
        resolveShellMode(800, isDesktopHost: false),
        QCopyShellMode.tablet,
      );
    });
  });

  group('upload bar unified-pick routing (P0-7)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('qcopy_qa_pick');
    });

    tearDown(() async {
      try {
        await tempDir.delete(recursive: true);
      } on Object {
        // Windows may briefly hold a handle; a leftover temp dir is harmless.
      }
    });

    File writeTemp(String name, List<int> bytes) {
      final file = File('${tempDir.path}/$name')..createSync(recursive: true);
      file.writeAsBytesSync(bytes);
      return file;
    }

    Future<({
      List<PickedFile> images,
      List<PickedFile> files,
      List<String> texts,
    })> pumpAndPick(
      WidgetTester tester,
      List<PickedFile> picks,
    ) async {
      final images = <PickedFile>[];
      final files = <PickedFile>[];
      final texts = <String>[];
      final picker = _ScriptedPicker(picks);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [filePickerProvider.overrideWithValue(picker)],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: AssistantInputBar(
                onSend: texts.add,
                onSendImages: images.addAll,
                onSendFiles: files.addAll,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('assistant_upload_file_button')));
      // The pick callback performs REAL file IO inside the FakeAsync zone:
      // pump flushes the fake zone's microtasks (advancing _pickAndSend),
      // runAsync opens a real-event-loop window for the IO to complete.
      // Alternate the two until both callbacks fired (or give up).
      for (var i = 0; i < 20; i++) {
        await tester.pump();
        if (images.isNotEmpty || files.isNotEmpty) break;
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        });
      }
      await tester.pump();
      return (images: images, files: files, texts: texts);
    }

    testWidgets('image-extension picks ride the byte path, others stream',
        (tester) async {
      final pngBytes = [1, 2, 3, 4, 5, 6, 7, 8];
      final png = writeTemp('shot.png', pngBytes);
      final doc = writeTemp('report.pdf', [9, 9, 9]);

      final result = await pumpAndPick(tester, [
        PickedFile(path: png.path, name: 'shot.png'),
        PickedFile(path: doc.path, name: 'report.pdf'),
      ]);

      expect(result.images, hasLength(1), reason: 'the png pick is an image');
      expect(result.images.single.bytes, pngBytes);
      expect(result.files.single.path, doc.path);
      expect(result.files.single.bytes, isNull,
          reason: 'files stream by path — no heap copy');
      expect(result.texts, isEmpty);
    });

    testWidgets('an UNREADABLE image pick falls back to the streamed path',
        (tester) async {
      // The pick claims .png but the file does not exist — readAsBytes
      // throws and the item must still reach the user (never silently
      // dropped).
      final result = await pumpAndPick(tester, [
        PickedFile(
          path: '${tempDir.path}/missing.png',
          name: 'missing.png',
        ),
      ]);

      expect(result.images, isEmpty);
      expect(result.files, hasLength(1));
      expect(result.files.single.name, 'missing.png');
    });

    testWidgets('extension matching is case-insensitive and name-first',
        (tester) async {
      final bytes = [1, 2, 3];
      final file = writeTemp('photo.JPG', bytes);

      final result = await pumpAndPick(tester, [
        PickedFile(path: file.path, name: 'photo.JPG'),
      ]);

      expect(result.images, hasLength(1));
      expect(result.files, isEmpty);
    });
  });

  group('summary panel card flow under load (AC11)', () {
    testWidgets('many cards scroll horizontally — never overflow',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.now().millisecondsSinceEpoch;
      RecentItem text(String hash, {required bool pinned, required int ts}) =>
          RecentItem(
            dedupHash: hash,
            type: ClipItemType.text,
            payload: 'content $hash',
            serverTs: ts,
            clientTs: ts,
            pinned: pinned,
            sourceDevice: 'terminal-a',
          );

      // 3 pinned + 11 today — far more than a 1200px-wide panel can show
      // at the card's 216px width; the flow MUST scroll.
      final items = [
        for (var i = 0; i < 3; i++)
          text('pin$i', pinned: true, ts: now - 1000 - i),
        for (var i = 0; i < 11; i++)
          text('today$i', pinned: false, ts: now - 2000 - i),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            clipHistoryNotifierProvider
                .overrideWith(() => _ManyHistoryNotifier(items)),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: SummaryPanelPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull,
          reason: 'the card flow must be horizontally scrollable — a '
              'RenderFlex overflow here means the Row has no scroll view');

      // AC12 link-up: moving the ←/→ cursor onto a card far outside the
      // viewport must scroll the flow (ensureVisible finds the viewport).
      // Anchor on the scrollable that OWNS a summary card, not just any
      // Scrollable inside the panel.
      await tester.pump(const Duration(milliseconds: 300));
      final scrollable = find
          .ancestor(
            of: find.byKey(const Key('summary_card_today0')),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(scrollable, findsOneWidget,
          reason: 'the card flow must expose a Scrollable for ensureVisible');
      // Hold the POSITION, not the finder: the flow is lazy (ListView.builder),
      // so once the cursor scrolls away the anchoring card is recycled and a
      // card-anchored finder can no longer reach the same Scrollable.
      final position = tester.state<ScrollableState>(scrollable).position;
      final before = position.pixels;
      for (var i = 0; i < 13; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 400));
      // Diagnostic gate: the cursor really moved onto the far card.
      expect(
        tester
            .widget<SummaryCard>(
              find.ancestor(
                of: find.byKey(const Key('summary_card_today10')),
                matching: find.byType(SummaryCard),
              ).first,
            )
            .selected,
        isTrue,
        reason: 'keyboard events must move the cursor before scrolling',
      );
      final after = position.pixels;
      // (Round-2 root-cause probe removed: it asserted
      // GlobalObjectKey('summary_flow_today10').currentContext != null, which
      // contradicts the fix mechanism — GlobalObjectKey.== is identity on the
      // value, so a test-side constructed key can NEVER match a widget key.
      // The behavioural contract below (cursor scrolls the off-screen card
      // into view) pins the same guarantee without key-introspection.)
      expect(after, greaterThan(before),
          reason: 'keyboard cursor on an off-screen card must scroll the '
              'flow into view (AC11+AC12 combined)');
    });
  });
}

class _ScriptedPicker implements FilePickerService {
  _ScriptedPicker(this.picks);

  final List<PickedFile> picks;

  @override
  Future<List<PickedFile>> pickMultiple() async => picks;

  @override
  Future<List<PickedFile>> pickImages() async => const [];

  @override
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  }) async =>
      null;
}

class _ManyHistoryNotifier extends ClipHistoryNotifier {
  _ManyHistoryNotifier(this.items);

  final List<RecentItem> items;

  @override
  Future<ClipHistoryState> build() async => ClipHistoryState(items: items);
}
