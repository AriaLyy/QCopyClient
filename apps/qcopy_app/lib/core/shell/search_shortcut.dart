/// The in-app search shortcut (搜索快捷键, 2026-12).
///
/// A `Focus` node ABOVE the Navigator: key events bubble from whatever is
/// focused up through its ancestors, so this node only ever sees a key that
/// nothing on the page handled — the files page focuses its own search box on
/// Ctrl+F and wins; the history strip, the pairing wizard and dialogs are not
/// rail destinations and keep their keys. It never takes focus itself
/// (`canRequestFocus: false`): at a fresh start the Navigator scope holds the
/// focus and its events still bubble through this node, so the shortcut works
/// before the first click.
///
/// A `HardwareKeyboard` handler cannot do this job — every handler receives
/// every key event regardless of whether the focus tree already handled it.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/shell/search_panel.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart' show shellTabForRoute;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart'
    show isAcceleratorPress, searchHotkeySetting;

/// Opens the rail's search panel on the in-app search shortcut.
class SearchShortcut extends ConsumerStatefulWidget {
  /// Constructs the listener.
  const SearchShortcut({
    required this.topRouteName,
    required this.child,
    super.key,
  });

  /// Reads the VISIBLE route off the live route stack (the app's
  /// `ShellRouteTracker`) — the same probe the rail derives its selection
  /// from.
  final String? Function() topRouteName;

  /// The subtree whose unhandled keys end up here (rail + Navigator).
  final Widget child;

  @override
  ConsumerState<SearchShortcut> createState() => _SearchShortcutState();
}

class _SearchShortcutState extends ConsumerState<SearchShortcut> {
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    // Only a rail destination carries the rail's search entry — whatever
    // tabs the rail has (the files page handles its own Ctrl+F before the
    // key gets this far); everything else keeps its own keyboard language.
    if (shellTabForRoute(widget.topRouteName()) == null) {
      return KeyEventResult.ignored;
    }
    if (!isAcceleratorPress(event, searchHotkeySetting.value)) {
      return KeyEventResult.ignored;
    }
    logPipeline('search.shortcut',
        'opening the search panel (${searchHotkeySetting.value})');
    unawaited(openSearchPanel(ref));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKeyEvent,
        child: widget.child,
      );
}
