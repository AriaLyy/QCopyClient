// QCopyKeyHint — the search shortcut follows the HOST, not the locale.
//
// The shell arms `cmd+k` on macOS and `ctrl+k` elsewhere
// (kHistoryHotkeyAccelerator); the badge used to be one localized 'Ctrl K'
// string, which taught macOS users a shortcut that does nothing there. Key
// names are not translatable, so the platform decides and the caps render one
// per key.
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

void main() {
  tearDown(() {
    // The accelerator notifier is process-wide; leave the default behind.
    popupHotkeySetting.value = popupHotkeyAccelerator;
  });

  testWidgets('macOS shows the Command glyph, other hosts spell Ctrl',
      (tester) async {
    expect(await _capsFor(tester, TargetPlatform.macOS), ['⌘', 'K']);
    expect(await _capsFor(tester, TargetPlatform.linux), ['Ctrl', 'K']);
    expect(await _capsFor(tester, TargetPlatform.windows), ['Ctrl', 'K']);
  });

  test('the announced label matches the caps of the host', () {
    expect(
      QCopyKeyHint.searchShortcutLabel(platformOverride: TargetPlatform.macOS),
      '⌘K',
    );
    expect(
      QCopyKeyHint.searchShortcutLabel(
          platformOverride: TargetPlatform.windows),
      'Ctrl K',
    );
  });

  testWidgets('a customized accelerator spells exactly what was registered',
      (tester) async {
    // 设置 → 快捷键 changed the popup hotkey: the badge must follow, live.
    popupHotkeySetting.value = 'cmd+shift+p';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: QCopyKeyHint.search())),
    ));
    await tester.pump();

    // acceleratorKeyCaps spells the host's own modifier names: the Command
    // glyph on macOS, 「Win」 for a cmd token on Windows.
    expect(
      tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data ?? '')
          .toList(),
      Platform.isWindows ? ['Win', '⇧', 'P'] : ['⌘', '⇧', 'P'],
    );
  });
}
