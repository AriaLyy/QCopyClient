// T05 · Summary panel UI state (P0-4, 2026-10 scheme E).
//
// Pure presentation state for the Ctrl+K panel — the DATA stays in
// [clipHistoryNotifierProvider]; this controller only owns the panel's own
// UI choices: the type tab, the terminal filter and the ←/→ card cursor.
// Riverpod Notifier (same convention as the rest of the shell).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The panel's type tabs — 全部 / 文本 / 图片 / 文件 / 收藏 / 新建片段.
///
/// NO 链接 entry: `ClipType` has no link class (links are text in the data).
/// The snippet tab is an empty-state placeholder until a snippet store lands
/// (arch §10 待明确 3).
enum SummaryPanelTab { all, text, image, file, favorite, snippet }

/// Immutable UI state of the summary panel.
class SummaryPanelState {
  /// Creates the state (cursor at the first card).
  const SummaryPanelState({
    this.tab = SummaryPanelTab.all,
    this.terminalFilter,
    this.cursor = 0,
  });

  /// Active type tab.
  final SummaryPanelTab tab;

  /// Source-terminal filter (null = 全部终端).
  final String? terminalFilter;

  /// Index into the visible card flow for the ←/→ keyboard selection.
  final int cursor;

  /// Copies with overrides.
  SummaryPanelState copyWith({
    SummaryPanelTab? tab,
    String? terminalFilter,
    bool clearTerminal = false,
    int? cursor,
  }) {
    return SummaryPanelState(
      tab: tab ?? this.tab,
      terminalFilter:
          clearTerminal ? null : (terminalFilter ?? this.terminalFilter),
      cursor: cursor ?? this.cursor,
    );
  }
}

/// Owns [SummaryPanelState]. Every tab/terminal change resets the cursor —
/// a selection that survives a filter change would point at a different
/// card (or past the end).
class SummaryPanelController extends Notifier<SummaryPanelState> {
  @override
  SummaryPanelState build() => const SummaryPanelState();

  /// Switches the type tab (cursor resets).
  void setTab(SummaryPanelTab tab) {
    state = SummaryPanelState(tab: tab, terminalFilter: state.terminalFilter);
  }

  /// Sets the terminal filter (cursor resets); null = 全部终端.
  void setTerminal(String? terminal) {
    state = state.copyWith(terminalFilter: terminal, clearTerminal: true);
  }

  /// Moves the ←/→ cursor by [delta], clamped to [0, maxIndex].
  void moveCursor(int delta, {required int maxIndex}) {
    state = state.copyWith(
      cursor: (state.cursor + delta).clamp(0, maxIndex),
    );
  }

  /// Snaps the cursor back to the first card (filter/search changed).
  void resetCursor() {
    state = state.copyWith(cursor: 0);
  }
}

/// The summary panel's UI-state provider.
final summaryPanelStateProvider =
    NotifierProvider<SummaryPanelController, SummaryPanelState>(
  SummaryPanelController.new,
);
