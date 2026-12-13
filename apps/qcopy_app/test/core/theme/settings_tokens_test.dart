// Settings redesign dimension tokens (T-1, settings redesign 2026-12).
//
// PRD AS-5 pinned the desktop density values (row 44 / control 28) and the
// UI doc pinned the anchor chip height (30) plus the inter-section gap (24).
// These live on QCopySettingsDimens so widgets never carry bare values.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

void main() {
  test('settings redesign dimension tokens match the confirmed values', () {
    expect(QCopySettingsDimens.settingsRowHeightDesktop, 44);
    expect(QCopySettingsDimens.settingsControlHeightDesktop, 28);
    expect(QCopySettingsDimens.anchorChipHeight, 30);
    expect(QCopySettingsDimens.sectionHeaderGap, 24);
  });

  test('AC-F1: promoted widget constants are formal tokens now', () {
    // The anchor dot (7) and the section glyph block (30) lived as widget-local
    // constants after T-1; the review registered their promotion to tokens.
    expect(QCopySettingsDimens.anchorStatusDotSize, 7);
    expect(QCopySettingsDimens.sectionGlyphBlock, 30);
  });

  test('AC-F1: widgets consume the tokens, widget-local copies are gone', () {
    // The other half of the promotion: a token that exists but is not
    // consumed, or a stale widget-local constant left beside it, is a
    // half-fix. Source-level guard (same idiom as android_manifest_test).
    // The member access is matched across whitespace so a formatter may wrap
    // it. Known blind spot: a fresh literal 7 / 30 written elsewhere.
    const consumers = {
      'lib/features/settings/widgets/settings_anchor_bar.dart': (
        'anchorStatusDotSize',
        'kAnchorStatusDotSize',
      ),
      'lib/features/settings/widgets/settings_section.dart': (
        'sectionGlyphBlock',
        'kSectionGlyphBlock',
      ),
    };
    for (final entry in consumers.entries) {
      final file = File(entry.key);
      expect(file.existsSync(), isTrue, reason: '${entry.key} is missing');
      final source = file.readAsStringSync();
      final readsToken = RegExp(
        'QCopySettingsDimens\\s*\\.\\s*${entry.value.$1}',
      ).hasMatch(source);
      expect(readsToken, isTrue, reason: '${entry.key} must read the token');
      expect(
        source,
        isNot(contains(entry.value.$2)),
        reason: '${entry.key} still carries the widget-local constant',
      );
    }
  });

  test('new settings tokens sit alongside the existing row metrics', () {
    // The redesign keeps the pre-existing row vocabulary intact.
    expect(QCopySettingsDimens.rowMinHeight, 56);
    expect(QCopySettingsDimens.leadingIconSize, 20);
  });
}
