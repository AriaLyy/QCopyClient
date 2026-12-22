/// AppBar search popup (assistant chat redesign): the query field lives in a
/// SmartDialog above the transcript instead of a strip under the AppBar, so
/// the message stream keeps the whole page while a search is in progress.
///
/// Shown through `SmartDialog.show` by `openSearchPanel`, which owns what a
/// dismissal (mask tap, back key, code) does to the query. The close button
/// is this widget's: on every host the × ends the search — the query leaves
/// through [AssistantSearchDialog.onChanged] before the panel does.
///
/// Two skins, one contract (field key, close key, [AssistantSearchDialog.onChanged],
/// [AssistantSearchDialog.initialQuery]):
///
///   * FR-3 mobile glass shell — the kit's phone search panel (`.g.sp.mob`):
///     a floating glass panel 70px from the top, 14px off both sides, with
///     a borderless 15px field in its 52px row (kit `.sp-field`). The Esc key
///     cap of the mock becomes the explicit close button (no Esc on a phone).
///   * every other band — the legacy full-width Material bar, untouched.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_search_bar.dart';
import 'package:qcopy_app/core/shell/shell_scaffold.dart'
    show mobileShellInForce;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart'
    show GlassOverlay;

/// The dialog card: an autofocused search field plus an explicit close.
class AssistantSearchDialog extends ConsumerWidget {
  /// Creates the popup body.
  ///
  /// [initialQuery] is what the field opens on: a panel reopened over kept
  /// results continues from the query they are filtered by.
  const AssistantSearchDialog({
    required this.onChanged,
    this.initialQuery = '',
    super.key,
  });

  /// Receives every keystroke (the notifier debounces).
  final ValueChanged<String> onChanged;

  /// The field's opening text (empty = a fresh search).
  final String initialQuery;

  /// The × ends the search, then puts the panel away.
  ///
  /// The query goes out through the field's own channel, which every host
  /// treats alike — unlike the dismissal itself, which only a desktop host
  /// reads as "the search is over" (see `openSearchPanel`). An empty field
  /// over a kept filter would be a lie, and a filter without its field is
  /// invisible.
  void _close() {
    onChanged('');
    unawaited(SmartDialog.dismiss<void>());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // The SmartDialog host renders ABOVE the shell, where QCopyShellScope is
    // not visible — resolve the band the way the shell does.
    if (mobileShellInForce(context, ref)) {
      return _MobileSearchPanel(
        onChanged: onChanged,
        initialQuery: initialQuery,
        onClose: _close,
      );
    }
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius:
          const BorderRadius.vertical(bottom: Radius.circular(QCopyRadius.lg)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            0,
            QCopySpacing.space2,
            QCopySpacing.space2,
            QCopySpacing.space2,
          ),
          child: Row(
            children: [
              Expanded(
                child: AssistantSearchBar(
                  autofocus: true,
                  initialQuery: initialQuery,
                  onChanged: onChanged,
                ),
              ),
              Semantics(
                button: true,
                label: l10n.drawerClose,
                excludeSemantics: true,
                child: IconButton(
                  key: const Key('assistant_search_dialog_close'),
                  tooltip: l10n.drawerClose,
                  icon: const Icon(Icons.close),
                  onPressed: _close,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// kit `.g.sp.mob` + `.sp-field`: the floating glass search panel of the
/// phone shell.
class _MobileSearchPanel extends StatelessWidget {
  const _MobileSearchPanel({
    required this.onChanged,
    required this.onClose,
    this.initialQuery = '',
  });

  final ValueChanged<String> onChanged;

  /// The × of the field row: ends the search, then dismisses.
  final VoidCallback onClose;

  final String initialQuery;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    // The SmartDialog host sits above the shell, so it still sees the
    // status-bar inset the shell strips from the page subtree: 70px is
    // measured below the status bar.
    final sysTop = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.only(
        top: sysTop + QCopyGlassDimens.mobileSearchPanelTop,
        left: QCopyGlassDimens.mobileSearchPanelSide,
        right: QCopyGlassDimens.mobileSearchPanelSide,
      ),
      child: GlassOverlay(
        key: const Key('assistant_search_panel'),
        radius: QCopyGlassDimens.searchPanelRadius,
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius:
                BorderRadius.circular(QCopyGlassDimens.searchPanelRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: QCopyGlassDimens.searchPanelFieldHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: QCopyGlassDimens.searchPanelFieldPadH,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.search,
                    size: 18,
                    color: isLight
                        ? QCopyColors.fgTertiaryLight
                        : QCopyColors.fgTertiaryDark,
                  ),
                  const SizedBox(width: QCopyGlassDimens.searchPanelFieldGap),
                  Expanded(
                    child: _BorderlessSearchField(
                      onChanged: onChanged,
                      hintText: l10n.searchHint,
                      initialQuery: initialQuery,
                    ),
                  ),
                  const SizedBox(width: QCopyGlassDimens.searchPanelFieldGap),
                  IconButton(
                    key: const Key('assistant_search_dialog_close'),
                    tooltip: l10n.drawerClose,
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The panel's field: borderless, 15px (kit `.sp-field{font-size:15px}`),
/// autofocused, on the contract key tests type through.
class _BorderlessSearchField extends StatefulWidget {
  const _BorderlessSearchField({
    required this.onChanged,
    required this.hintText,
    this.initialQuery = '',
  });

  final ValueChanged<String> onChanged;
  final String hintText;
  final String initialQuery;

  @override
  State<_BorderlessSearchField> createState() => _BorderlessSearchFieldState();
}

class _BorderlessSearchFieldState extends State<_BorderlessSearchField> {
  late final TextEditingController _controller =
      searchFieldController(widget.initialQuery);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return TextField(
      key: const Key('assistant_search_field'),
      controller: _controller,
      autofocus: true,
      onChanged: widget.onChanged,
      style: theme.textTheme.bodyLarge!.copyWith(
        fontSize: QCopyGlassDimens.searchPanelFieldFontSize,
        color: theme.colorScheme.onSurface,
      ),
      cursorColor: theme.colorScheme.primary,
      decoration: InputDecoration(
        hintText: widget.hintText,
        isDense: true,
        filled: false,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        hintStyle: TextStyle(
          fontSize: QCopyGlassDimens.searchPanelFieldFontSize,
          color: isLight
              ? QCopyColors.fgTertiaryLight
              : QCopyColors.fgTertiaryDark,
        ),
      ),
    );
  }
}
