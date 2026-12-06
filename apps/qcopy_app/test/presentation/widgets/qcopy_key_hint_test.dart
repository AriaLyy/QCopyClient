// QCopyKeyHint — the search shortcut follows the HOST, not the locale, and
// reads the SEARCH shortcut (2026-12 用户报告「搜索框角标的 Ctrl K 不生效」).
//
// The badge used to read the popup hotkey (`cmd+k` on macOS, `ctrl+k`
// elsewhere) — pressing it summoned the history strip, never the search
// panel the chip sits on. The search panel now has its own in-app shortcut
// (`searchHotkeySetting`, default ⌘F / Ctrl+F) and the chip reads exactly
// that; the popup hotkey no longer has any say over it. Key names are not
// translatable, so the platform decides and the caps render one per key.
//
// `debugDefaultTargetPlatformOverride` must be cleared inside the test body:
// the binding's invariant check runs before `addTearDown`.
import 'package:flutter/foundation.dart';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';

/// The cap labels the hint renders for [platform].
Future<List<String>> _capsFor(
  WidgetTester tester,
  TargetPlatform platform,
) async {
  debugDefaultTargetPlatformOverride = platform;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: Center(child: QCopyKeyHint.search())),
  ));
  final caps = tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? '')
      .toList();
  debugDefaultTargetPlatformOverride = null;
  return caps;
}

Future<List<String>> _capsNow(WidgetTester tester) async {
  await tester.pump();
  return tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? '')
      .toList();
}

void main() {
  tearDown(() {
    // Both accelerator notifiers are process-wide; leave the defaults behind.
    searchHotkeySetting.value = searchHotkeyAccelerator;
    popupHotkeySetting.value = popupHotkeyAccelerator;
  });

  testWidgets('macOS shows the Command glyph, other hosts spell Ctrl',
      (tester) async {
    expect(await _capsFor(tester, TargetPlatform.macOS), ['⌘', 'F']);
    expect(await _capsFor(tester, TargetPlatform.linux), ['Ctrl', 'F']);
    expect(await _capsFor(tester, TargetPlatform.windows), ['Ctrl', 'F']);
  });

  test('the announced label matches the caps of the host', () {
    expect(
      QCopyKeyHint.searchShortcutLabel(platformOverride: TargetPlatform.macOS),
      '⌘F',
    );
    expect(
      QCopyKeyHint.searchShortcutLabel(
          platformOverride: TargetPlatform.windows),
      'Ctrl F',
    );
  });

  testWidgets('a customized search shortcut spells exactly what was recorded',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: QCopyKeyHint.search())),
    ));

    // 设置 → 快捷键 changed the SEARCH shortcut: the chip must follow, live.
    searchHotkeySetting.value = 'cmd+shift+p';

    // acceleratorKeyCaps spells the host's own modifier names: the Command
    // glyph on macOS, 「Win」 for a cmd token on Windows.
    expect(
      await _capsNow(tester),
      Platform.isWindows ? ['Win', '⇧', 'P'] : ['⌘', '⇧', 'P'],
    );
  });

  testWidgets('the popup hotkey has NO say over the search chip (2026-12)',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: QCopyKeyHint.search())),
    ));
    expect(await _capsNow(tester), Platform.isWindows ? ['Ctrl', 'F'] : ['⌘', 'F']);

    // ⌘P summons the history strip — it never opens the search panel, so it
    // must never appear on the search field.
    popupHotkeySetting.value = 'cmd+shift+p';

    expect(await _capsNow(tester),
        Platform.isWindows ? ['Ctrl', 'F'] : ['⌘', 'F'],
        reason: 'the chip advertises the shortcut that actually opens search');
  });
}
