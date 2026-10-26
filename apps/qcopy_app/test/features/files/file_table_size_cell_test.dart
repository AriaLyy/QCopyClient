// Regression: the fixed-width cells (大小 / 时间, 2026-10 redesign: both
// 110px) must render their label on a single line.
//
// The old `_cell()` routed fixed-width columns through an inner
// `Row(children: [Expanded(flex: 0)])`. flex:0 + FlexFit.tight hands the
// Text degenerate (≈0-width) constraints, so the label wrapped one
// character per line — the reported "vertical text" overflow in the size
// column. Fixed cells now carry a hard width + softWrap:false Text, and the
// redesign widened 大小 (88 → 110) and 时间 (96 → 110) to match the design
//稿's right-aligned numeric columns.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/widgets/file_table.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

RecentItem _fileItem({
  required String hash,
  required String filename,
  required int size,
  int serverTs = 1000,
  String sourceDevice = 'win-pc',
}) {
  final payload = FileMetadata(
    filename: filename,
    mime: 'application/octet-stream',
    size: size,
  ).encodePayload();
  return RecentItem(
    dedupHash: hash,
    type: ClipItemType.fileLarge,
    payload: payload,
    serverTs: serverTs,
    clientTs: serverTs,
    sourceDevice: sourceDevice,
  );
}

Future<void> _pumpTable(WidgetTester tester, List<RecentItem> items) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: QCopyStyleScope.fluent(
        child: Scaffold(
          body: FileTable(
            items: items,
            downloadStateFor: (_) => FileDownloadState.notDownloaded(),
            isSensitive: (_) => false,
            onRowTap: (_) {},
            onRowSecondaryTap: (_, __) {},
            // The page owns this map (keyboard scrolling); a bare table test
            // only needs the keys to exist.
            rowKeyFor: (hash) => GlobalKey(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('大小 cell renders one line — never char-per-line vertical wrap',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpTable(tester, [
      _fileItem(hash: 'h1', filename: 'big.bin', size: 294912), // 288.0 KB
      _fileItem(hash: 'h2', filename: 'tiny.bin', size: 9728), // 9.5 KB
    ]);

    expect(tester.takeException(), isNull);

    for (final label in ['288.0 KB', '9.5 KB']) {
      final text = find.text(label);
      expect(text, findsOneWidget);

      // Single line: the rendered paragraph height must stay within one
      // bodySmall line box. Char-per-line wrapping inflates it ~7×.
      final height = tester.getSize(text).height;
      expect(height, lessThan(24.0), reason: '$label wrapped vertically');

      // The label is not ellipsized away: the full string survives.
      expect(
        tester.widget<Text>(text).maxLines,
        1,
        reason: '$label must clamp to a single line',
      );
      expect(
        tester.widget<Text>(text).softWrap,
        isFalse,
        reason: '$label must not soft-wrap inside its column',
      );
    }

    // The size column is the redesign's hard 110px — wide enough for
    // "288.0 KB" without truncation at 1× DPR.
    final columnBox = tester.getSize(
      find
          .ancestor(
            of: find.text('288.0 KB'),
            matching: find.byType(SizedBox),
          )
          .first,
    );
    expect(columnBox.width, 110.0);
  });

  testWidgets('时间 cell is the same 110px right-aligned single line',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final twentyFiveMinAgo =
        DateTime.now().millisecondsSinceEpoch - 25 * 60 * 1000;
    await _pumpTable(tester, [
      _fileItem(
        hash: 'h3',
        filename: 'notes.bin',
        size: 9728,
        serverTs: twentyFiveMinAgo,
      ),
    ]);

    expect(tester.takeException(), isNull);
    final time = find.text('25 分钟前');
    expect(time, findsOneWidget);

    expect(tester.getSize(time).height, lessThan(24.0));
    expect(tester.widget<Text>(time).softWrap, isFalse);
    expect(tester.widget<Text>(time).textAlign, TextAlign.end);

    final columnBox = tester.getSize(
      find
          .ancestor(
            of: time,
            matching: find.byType(SizedBox),
          )
          .first,
    );
    expect(columnBox.width, 110.0,
        reason: '需求 3: 时间 matches 大小 at 110px');
  });

  testWidgets('the 来源 column still does not render a device cell',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpTable(tester, [
      _fileItem(
        hash: 'h4',
        filename: 'a.bin',
        size: 9728,
        sourceDevice: '0123456789abcdef',
      ),
    ]);

    expect(tester.takeException(), isNull);
    // 来源 lives in the detail pane; the table never repeats it.
    expect(find.text('01234567'), findsNothing);
    expect(find.text('来源'), findsNothing);
  });

  // 方案 B: the name cell leads with the 22px rounded type block (图片蓝 /
  // 压缩橙 …), 10px ahead of the name.
  testWidgets('名称 cell leads with the 22px type block, 10px from the name',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpTable(tester, [
      _fileItem(hash: 'i1', filename: 'clipboard.png', size: 25400),
      _fileItem(hash: 'a1', filename: 'certs.zip', size: 49561),
    ]);

    expect(tester.takeException(), isNull);
    final chips = find.byType(QCopyKindChip);
    expect(chips, findsNWidgets(2));
    for (final index in [0, 1]) {
      expect(tester.getSize(chips.at(index)), const Size(22, 22),
          reason: '方案 B: the type block is a 22px square');
    }

    // Type hues come from the file palette (图片蓝 / 压缩橙), the ONE board
    // the file surfaces read.
    expect(tester.widget<QCopyKindChip>(chips.at(0)).color,
        QCopyFilePalette.forClipKind(Brightness.light, FileClipKind.image));
    expect(tester.widget<QCopyKindChip>(chips.at(0)).icon,
        Icons.image_outlined);
    expect(tester.widget<QCopyKindChip>(chips.at(1)).color,
        QCopyFilePalette.forClipKind(Brightness.light, FileClipKind.archive));

    // Block → name gap is the preview's 10px, not the 8px spacing token.
    expect(
      tester.getRect(find.text('clipboard.png')).left -
          tester.getRect(chips.at(0)).right,
      10.0,
    );
  });

  testWidgets('an unknown kind carries its extension instead of a glyph',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpTable(tester, [
      _fileItem(hash: 'o1', filename: 'trace.bin', size: 9728),
    ]);

    final chip = tester.widget<QCopyKindChip>(find.byType(QCopyKindChip));
    expect(chip.badge, 'BIN',
        reason: 'same rule as the chat row: two unrelated files must not '
            'look identical');
    expect(find.text('BIN'), findsOneWidget);
  });
}
