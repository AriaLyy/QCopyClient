/// The rail's search panel — the ONE opener every desktop/tablet entry
/// shares (2026-12).
///
/// The expanded rail field, its collapsed icon, the in-app search shortcut
/// ([SearchShortcut]) and the page's own search toggle all land here, so
/// they cannot drift apart. The PHONE has its own dedicated search page
/// (2026-12-22, pushed by the shell's search circle) and never opens this
/// panel. The panel is a summon surface: opening it again while it is up is
/// a no-op — never a second layer stacked on the first (the shortcut fires
/// on every press).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_search_dialog.dart';

/// SmartDialog tag of the search panel's layer.
const String kSearchPanelTag = 'assistant_search_panel';

/// Opens the rail's search panel above the current page.
///
/// The PHONE no longer comes through here (2026-12-22 用户决定「移动端增加
/// 专门的搜索页面处理搜索」): its search circle pushes the dedicated
/// `AssistantSearchPage` instead, whose results are the page's own list and
/// whose query dies with the page. What remains reachable are the desktop /
/// tablet bands (the expanded rail field, its collapsed icon, the in-app
/// search shortcut and the page's own AppBar toggle). The panel is a summon
/// surface: opening it again while it is up is a no-op — never a second
/// layer stacked on the first.
///
/// What closing the panel does to the query depends on the host:
///
///   * a desktop host resets it on every dismissal path (close button, mask
///     click, back key, code): the field is gone with the dialog, and a
///     filter nobody can see would leave the stream looking empty;
///   * a touch host (tablet band) resets it only through the panel's close
///     button. A mask tap or the back key merely puts the panel away and the
///     results stay (2026-12-21 用户反馈). A kept query never outlives the
///     chat page — leaving it ends the search — and a reopened panel starts
///     on the query the results are filtered by.
///
/// On a touch host the dismissal also releases the soft keyboard — through
/// every dismissal path at once (close button, mask tap, back key, code):
/// `onDismiss` is the one funnel they all run through, and it fires when
/// the fade-out STARTS, before the panel's field leaves the tree. Without
/// that, removing the field handed the focus back to the scope's last
/// focused node — the chat composer, which stays in the focus history from
/// one tap — and the keyboard slid in again over the page the user had just
/// dismissed it on (2026-12-20 device recording). A desktop host has no soft
/// keyboard and keeps that hand-back: typing resumes where it left off.
Future<void> openSearchPanel(WidgetRef ref) async {
  if (SmartDialog.checkExist(tag: kSearchPanelTag)) return;
  final notifier = ref.read(assistantNotifierProvider.notifier);
  // Read now: `ref` belongs to the opener's widget, which may be gone by
  // the time the panel closes.
  final touchHost = !ref.read(isDesktopHostProvider);
  await SmartDialog.show<void>(
    tag: kSearchPanelTag,
    alignment: Alignment.topCenter,
    onDismiss: () {
      if (touchHost) {
        // Unfocus with the default (scope) disposition: it also empties the
        // scope's focus history, so nothing is left to hand the focus back
        // to when the field is removed.
        FocusManager.instance.primaryFocus?.unfocus();
      } else {
        notifier.search('');
      }
    },
    builder: (context) => AssistantSearchDialog(
      // A panel reopened over kept results continues from their query.
      initialQuery: notifier.searchInForce,
      onChanged: notifier.search,
    ),
  );
}
