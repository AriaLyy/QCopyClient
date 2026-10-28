/// Route surface of `Routes.history` — the Ctrl+K summary panel (scheme E,
/// 2026-10).
///
/// The legacy 380×480 constant-size popup content was REPLACED by the
/// screen-level summary panel ([SummaryPanelPage]): bottom-anchored, 58% of
/// the window (tablet 64%), horizontal card flow with the extended keyboard
/// contract. This class survives as the route object so the existing wiring
/// (WindowIntentShell push, blur→hide in main.dart, the `onClose` /
/// `onCopied` window callbacks) stays untouched — the old `kPopupWidth` /
/// `kPopupMaxHeight` constants are retired with the popup chrome.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/features/history/summary/summary_panel_page.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart'
    show AutoPaste;

/// The history panel route (T-20 → scheme E). Closing / copying hides the
/// window through the callbacks the router installed.
class HistoryPopupPage extends StatelessWidget {
  /// Creates the route surface.
  const HistoryPopupPage({
    super.key,
    this.onClose,
    this.onCopied,
    this.autoPaste,
  });

  /// Called when the panel dismisses (Esc / selection / hotkey toggle).
  final VoidCallback? onClose;

  /// Called after an item is copied to the clipboard (toast / window hide).
  final VoidCallback? onCopied;

  /// Auto-paste seam passthrough (tests inject a fake); null → app-wide.
  final AutoPaste? autoPaste;

  @override
  Widget build(BuildContext context) {
    return SummaryPanelPage(
      onClose: onClose,
      onCopied: onCopied,
      autoPaste: autoPaste,
    );
  }
}
