/// The rail's search panel — the ONE opener every entry shares (2026-12).
///
/// The expanded rail field, its collapsed icon and the in-app search shortcut
/// ([SearchShortcut]) all land here, so they cannot drift apart. The panel is
/// a summon surface: opening it again while it is up is a no-op — never a
/// second layer stacked on the first (the shortcut fires on every press).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_search_dialog.dart';

/// SmartDialog tag of the search panel's layer.
const String kSearchPanelTag = 'assistant_search_panel';

/// Opens the rail's search panel above the current page.
///
/// Dismissal clears the active query: the field is gone with the dialog, so
/// a filter nobody can see would leave the stream looking empty.
Future<void> openSearchPanel(WidgetRef ref) async {
  if (SmartDialog.checkExist(tag: kSearchPanelTag)) return;
  final notifier = ref.read(assistantNotifierProvider.notifier);
  await SmartDialog.show<void>(
    tag: kSearchPanelTag,
    alignment: Alignment.topCenter,
    onDismiss: () => notifier.search(''),
    builder: (context) => AssistantSearchDialog(
      onChanged: notifier.search,
    ),
  );
}
