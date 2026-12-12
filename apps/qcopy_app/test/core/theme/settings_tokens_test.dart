// Settings redesign dimension tokens (T-1, settings redesign 2026-12).
//
// PRD AS-5 pinned the desktop density values (row 44 / control 28) and the
// UI doc pinned the anchor chip height (30) plus the inter-section gap (24).
// These live on QCopySettingsDimens so widgets never carry bare values.

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

void main() {
  test('settings redesign dimension tokens match the confirmed values', () {
    expect(QCopySettingsDimens.settingsRowHeightDesktop, 44);
    expect(QCopySettingsDimens.settingsControlHeightDesktop, 28);
    expect(QCopySettingsDimens.anchorChipHeight, 30);
    expect(QCopySettingsDimens.sectionHeaderGap, 24);
  });

  test('new settings tokens sit alongside the existing row metrics', () {
    // The redesign keeps the pre-existing row vocabulary intact.
    expect(QCopySettingsDimens.rowMinHeight, 56);
    expect(QCopySettingsDimens.leadingIconSize, 20);
  });
}
