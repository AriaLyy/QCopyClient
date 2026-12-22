/// The dedicated mobile search page (2026-12-22 用户决定「移动端增加专门的
/// 搜索页面处理搜索」; kit `S.pg === 'search'`).
///
/// The phone's one search surface: a glass field card in the panel's slot
/// (kit `.g.sp.mob` — top 70, side 14, 52px field row) over a full-page
/// result list. Results are the page's OWN rows (kit `.sp-body`: type icon,
/// title, device · time meta), grouped 收藏 / 近期; the count rides the
/// field row (kit `.sp-cnt`「3 条结果」).
///
/// Entering the page never filters the chat stream, and the query dies with
/// the page — the × (and the system back key) simply pop it. There is no
/// kept filter to indicate, no dismissal semantics to explain: the strange
/// interaction the page replaces.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart'
    show clipDisplayLabel, clipSearchHaystack;
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_placeholders.dart'
    show MobileSearchSkeleton;
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart'
    show GlassOverlay;
import 'package:qcopy_sync/qcopy_sync.dart' show ClipItemType, RecentItem;

/// The mobile search page, pushed above the shell (mobilePushRoute).
class AssistantSearchPage extends ConsumerStatefulWidget {
  /// Creates the search page.
  const AssistantSearchPage({super.key});

  @override
  ConsumerState<AssistantSearchPage> createState() =>
      _AssistantSearchPageState();
}

class _AssistantSearchPageState extends ConsumerState<AssistantSearchPage>
    with WidgetsBindingObserver {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  /// The query results are filtered by — the field's value after the same
  /// 200ms debounce the chat stream's search uses. While it lags [_query],
  /// the skeleton holds the list (2026-12-22 用户要求「搜索页面你需要做骨骼
  /// 屏动效」): the pulse is the page's "searching" state, and fast typing
  /// never makes rows jump between prefixes.
  String _appliedQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// The keyboard came or went: rebuild, so the result list clears the
  /// keyboard. The shell strips viewInsets from this subtree (edge-to-edge),
  /// so the inset is read off the view — the chat page's pattern.
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  /// The page's own matching — the same haystack semantics as the chat
  /// stream's search (content or source device), minus the type chips: the
  /// page is a search, not a filtered transcript.
  List<RecentItem> _results(List<RecentItem> items) {
    final q = _appliedQuery.toLowerCase();
    if (q.isEmpty) return const [];
    return items
        .where((item) =>
            clipSearchHaystack(item).contains(q) ||
            (item.sourceDevice ?? '').toLowerCase().contains(q))
        .toList(growable: false);
  }

  /// Keystroke → debounce → apply. Clearing lands at once: an empty field
  /// over stale results reads as a frozen list.
  void _onQueryChanged(String value) {
    setState(() {
      _query = value;
      if (value.isEmpty) _appliedQuery = '';
    });
    _debounce?.cancel();
    if (value.isEmpty) return;
    _debounce = Timer(AssistantNotifier.kSearchDebounce, () {
      if (mounted) setState(() => _appliedQuery = _query);
    });
  }

  void _copyText(RecentItem item) {
    final l10n = AppLocalizations.of(context)!;
    // The app's clipboard seam (not raw `Clipboard`): the same channel the
    // chat bubbles copy through, desktop and mobile.
    ref.read(clipboardProvider).writeText(item.payload ?? '');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.copiedSnackbar)));
  }

  IconData _iconFor(ClipItemType type) => switch (type) {
        ClipItemType.text => Icons.subject,
        ClipItemType.image => Icons.image_outlined,
        ClipItemType.fileSmall ||
        ClipItemType.fileLarge =>
          Icons.insert_drive_file_outlined,
      };

  /// Kit meta: 「MacBook Pro · 今天 10:42」— device, then the same compact
  /// timestamp the chat bubbles' meta line carries.
  String _formatTs(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(dt.hour)}:${two(dt.minute)}';
    return sameDay ? clock : '${two(dt.month)}-${two(dt.day)} $clock';
  }

  String _metaFor(RecentItem item) => [
        if (item.sourceDevice case final device?) device,
        _formatTs(item.serverTs),
      ].join(' · ');

  Widget _groupHeader(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall!.copyWith(
                fontSize: 12,
                color: Theme.of(context).brightness == Brightness.light
                    ? QCopyColors.fgTertiaryLight
                    : QCopyColors.fgTertiaryDark,
              ),
        ),
      );

  Widget _resultRow(RecentItem item) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return InkWell(
      key: Key('search_result_${item.dedupHash}'),
      // Kit `.sp-key`「Enter 复制到剪贴板」: on a phone, the tap IS the copy —
      // for text. Image/file rows list for now without an action (they
      // deserve the chat page's viewer / sheet, which lives there).
      onTap: item.type == ClipItemType.text ? () => _copyText(item) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Icon(
              _iconFor(item.type),
              size: 20,
              color: isLight
                  ? QCopyColors.fgTertiaryLight
                  : QCopyColors.fgTertiaryDark,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clipDisplayLabel(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium!
                        .copyWith(color: theme.colorScheme.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _metaFor(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall!.copyWith(
                      fontSize: 12,
                      color: isLight
                          ? QCopyColors.fgTertiaryLight
                          : QCopyColors.fgTertiaryDark,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The field card — the old floating panel's field row, now in-page: kit
  /// `.sp-field` (52px row) with the count where `.sp-cnt` sits. [count]
  /// null = nothing to count yet (loading / debounce) — the count hides
  /// rather than lying about a list that is not there.
  Widget _fieldCard(AppLocalizations l10n, int? count) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return GlassOverlay(
      radius: QCopyGlassDimens.searchPanelRadius,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyGlassDimens.searchPanelRadius),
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
                  child: TextField(
                    key: const Key('assistant_search_field'),
                    controller: _controller,
                    autofocus: true,
                    onChanged: _onQueryChanged,
                    style: theme.textTheme.bodyLarge!.copyWith(
                      fontSize: QCopyGlassDimens.searchPanelFieldFontSize,
                      color: theme.colorScheme.onSurface,
                    ),
                    cursorColor: theme.colorScheme.primary,
                    decoration: InputDecoration(
                      hintText: l10n.searchHint,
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
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: QCopyGlassDimens.searchPanelFieldGap),
                  Text(
                    l10n.searchResultCount(count),
                    style: theme.textTheme.bodySmall!.copyWith(
                      fontSize: 13,
                      color: isLight
                          ? QCopyColors.fgTertiaryLight
                          : QCopyColors.fgTertiaryDark,
                    ),
                  ),
                ],
                const SizedBox(width: QCopyGlassDimens.searchPanelFieldGap),
                IconButton(
                  key: const Key('assistant_search_page_close'),
                  tooltip: l10n.drawerClose,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(assistantNotifierProvider);
    final items = async.valueOrNull?.items ?? const <RecentItem>[];
    // The skeleton covers BOTH async moments: the store still loading (cold
    // open) and the query's debounce window (typing). Loading with data in
    // hand (a reload) keeps the list — no flicker.
    final loading = async.isLoading && async.valueOrNull == null;
    final pending = _query.isNotEmpty && _appliedQuery != _query;
    final results = _results(items);
    // The shell strips viewInsets from this subtree; the keyboard inset
    // comes off the view, in dp.
    final view = View.of(context);
    final ime = view.viewInsets.bottom / view.devicePixelRatio;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final tertiary = isLight
        ? QCopyColors.fgTertiaryLight
        : QCopyColors.fgTertiaryDark;

    final pinned = results.where((item) => item.pinned).toList(growable: false);
    final rest = results.where((item) => !item.pinned).toList(growable: false);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.only(
          top: QCopyGlassDimens.mobileSearchPanelTop,
          left: QCopyGlassDimens.mobileSearchPanelSide,
          right: QCopyGlassDimens.mobileSearchPanelSide,
        ),
        child: Column(
          children: [
            _fieldCard(l10n, loading || pending ? null : results.length),
            Expanded(
              child: loading || pending
                  ? const MobileSearchSkeleton()
                  : _appliedQuery.isEmpty
                      ? const SizedBox.shrink()
                      : results.isEmpty
                          ? Center(
                              child: Text(
                                l10n.noResultsTitle,
                                style: theme.textTheme.bodyMedium!
                                    .copyWith(color: tertiary),
                              ),
                            )
                          : ListView(
                              padding: EdgeInsets.only(bottom: ime + QCopySpacing.space2),
                              children: [
                                if (pinned.isNotEmpty) ...[
                                  _groupHeader(l10n.shellTabFavorites),
                                  ...pinned.map(_resultRow),
                                ],
                                if (rest.isNotEmpty) ...[
                                  _groupHeader(l10n.searchGroupRecent),
                                  ...rest.map(_resultRow),
                                ],
                              ],
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
