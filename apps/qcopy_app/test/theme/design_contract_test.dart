// T-9 gate tests (AC-T9-1/AC-T9-2): the design contract's typography and
// iconography are real, not aspirational.
//
// MiSans must resolve on EVERY core component (the #176 bug: TextButton's
// textStyle override dropped the font family). The Lucide table must match
// the design's extracted table byte-for-byte (regeneration guard).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/icons/lucide_icons.dart';
import 'package:qcopy_app/presentation/shared/icons/lucide_table.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MiSans resolves on core components (AC-T9-1, #176)', () {
    String? renderedFontFamily(WidgetTester tester, Finder finder) {
      final richTexts = tester.widgetList<RichText>(
        find.descendant(of: finder, matching: find.byType(RichText)),
      );
      for (final rich in richTexts) {
        final family = rich.text.style?.fontFamily;
        if (family != null) return family;
      }
      return null;
    }

    testWidgets('TextButton label renders MiSans in the light theme',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: QCopyTheme.lightTheme, home: const Scaffold(
          body: Center(child: TextButton(onPressed: null, child: Text('X'))),
        )),
      );
      expect(
        renderedFontFamily(tester, find.byType(TextButton)),
        'MiSans',
        reason: '#176: the TextButton textStyle override dropped MiSans',
      );
    });

    testWidgets('TextButton label renders MiSans in the dark theme',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: QCopyTheme.darkTheme, home: const Scaffold(
          body: Center(child: TextButton(onPressed: null, child: Text('X'))),
        )),
      );
      expect(renderedFontFamily(tester, find.byType(TextButton)), 'MiSans');
    });

    test('the theme font constant is MiSans', () {
      expect(QCopyTypography.fontFamily, 'MiSans');
    });
  });

  group('Lucide table matches the design (AC-T9-2)', () {
    final design = jsonDecodeGoldens();

    test('icon count and keys match the design table', () {
      expect(kLucideSvg.keys.length, design.keys.length,
          reason: 'design icons: ${design.keys.toList()}');
      expect(kLucideSvg.keys.toSet(), design.keys.toSet());
    });

    test('every path is byte-identical to the design table', () {
      design.forEach((name, svg) {
        expect(kLucideSvg[name], svg, reason: 'icon "$name" drifted');
      });
    });

    testWidgets('LucideIcon renders the design stroke geometry', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: const Scaffold(
            body: Center(child: LucideIcon('chat', size: 24)),
          ),
        ),
      );
      final painter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(LucideIcon),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter! as LucidePainter;
      expect(painter.viewBox, 24);
      expect(painter.strokeWidth, 1.75);
      expect(painter.shapes, isNotEmpty);
    });

    test('unknown icon name throws a helpful error', () {
      expect(
        () => LucideIcons.shapes('material-does-not-exist'),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}

/// Reads the extracted design table (plain `test` real-IO convention).
Map<String, String> jsonDecodeGoldens() {
  final file = File(
    'test/goldens/lucide_design_table.json',
  );
  return Map<String, String>.from(
    jsonDecode(file.readAsStringSync()) as Map,
  );
}
