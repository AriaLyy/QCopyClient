/// File assistant page (home) — chat-style surface (2026-10 redesign,
/// Microsoft-Edge-Drop-like).
///
/// Composition: A12 missed-files banner + the message STREAM (each history
/// item renders as a chat bubble: this device's sends right-aligned in the
/// primary container colour, other devices' items left-aligned in
/// surfaceVariant; swipe-delete with undo, long-press / right-click context
/// menu, lazy-download badges, entrance fade on fresh messages, AC-T34-2
/// notification-tap focus) + the A4 sending partition pinned above the
/// composer + the chat composer (text field + "+" send-entry sheet + send).
///
/// Phone band (shell `none`): the AppBar carries the connection dot
/// (leading), the search icon, the type-filter dropdown and the settings
/// icon — the full pre-shell chrome, zero drift.
///
/// Shell band (rail mounted): NO AppBar and NO top strip of any kind — the
/// chat pane is exactly the bubble stream (A12 banner included) + composer,
/// from the pane's very top edge down (B4 2026-11 user report). Search
/// (P1-3) and settings are rail entries already, and the type filter has
/// its entry in the Ctrl+K summary panel's type tabs, so nothing needs
/// relocating: the desktop / tablet pane stays chrome-free. The M-F06
/// connection state keeps its TitleBar leading slot on the phone band only
/// — the rail brand row owns the dot on desktop / tablet (B3 dedup).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show imagePreviewStoreProvider, openClipProvider, StoreUnavailableError;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_effects.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_sending_section.dart'
    show AssistantSendingSection;
import 'package:qcopy_app/features/assistant/widgets/assistant_filter_dropdown.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_undo_bar.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_placeholders.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/mobile_shell.dart' show MobileLargeTitle;
import 'package:qcopy_app/core/shell/search_panel.dart' show openSearchPanel;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_unpaired_state.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer_overlay.dart';
import 'package:qcopy_app/presentation/shared/widgets/missed_files_banner.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_text_viewer.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_context_menu.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Home page of the app: the chat-style file assistant (route `/assistant`).
class AssistantPage extends ConsumerStatefulWidget {
  /// Constructs the page.
  const AssistantPage({super.key});

  /// Bottom inset of the composer on the FR-3 mobile shell for a keyboard
  /// inset of [imeInset] and a navigation inset of [navInset] (dp): kit
  /// `.composer.mob{bottom:86px}` with the keyboard down, 8px above it
  /// while it is up — and never below its own resting place while the
  /// keyboard recedes (see [AssistantInputBar.mobileBottomInsetFor]).
  static double composerBottomInsetFor({
    required double imeInset,
    required double navInset,
  }) =>
      AssistantInputBar.mobileBottomInsetFor(
        imeInset: imeInset,
        navInset: navInset,
      );

  /// Bottom clearance of the mobile stream for a composer inset: the
  /// composer's inset + the composer itself + the kit's gap to the newest
  /// bubble (158 − 86 − 52 = 20px with the keyboard down), following the
  /// composer while the keyboard is up — otherwise ~100px of blank aurora
  /// stays under the last bubble.
  static double mobileStreamBottomPaddingFor({
    required double composerBottomInset,
  }) =>
      composerBottomInset +
      QCopyGlassDimens.mobileComposerHeight +
      (QCopyGlassDimens.mobileChatBottom -
          QCopyGlassDimens.mobileComposerBottom -
          QCopyGlassDimens.mobileComposerHeight);

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage>
    with WidgetsBindingObserver {
  // -- Entrance fade for freshly arrived messages (A10 chat equivalent) -------

  bool _streamPrimed = false;
  Set<String> _knownHashes = {};
  Set<String> _freshHashes = {};

  /// The keyboard inset (dp) at the previous metrics change — tracked as a
  /// VALUE, not a yes/no: the platform reports a receding keyboard in
  /// shrinking steps, and the composer follows each one.
  double _imeInset = 0;

  // -- Notification-tap focus (AC-T34-2: 跳文件助手并定位) --------------------

  /// Bubble identity (GlobalKey per dedup hash) so the located bubble can
  /// be scrolled into view; pruned against the visible items each build.
  final Map<String, GlobalKey> _rowKeys = {};

  /// The bubble currently holding the focus pulse (null = none).
  String? _activeFocusHash;

  /// How long the located bubble stays highlighted before the pulse fades
  /// and the focus key resets (the bubble's own copy pulse runs 700ms; the
  /// focus window is longer so the target is unmistakable).
  static const Duration _focusWindow = Duration(milliseconds: 1500);

  Timer? _focusResetTimer;

  /// Completers of in-flight [_downloadToLocalPath] waits; released (false) on
  /// dispose so a never-settling download can't strand the caller (open /
  /// save-as / share all wait on one).
  final Set<Completer<bool>> _downloadWaiters = {};

  /// One near-field share at a time: the card button and the long-press menu
  /// both reach [_shareItem], and a second pending share_plus call tears the
  /// first sheet down and reports it as a failure.
  bool _shareInFlight = false;

  /// The notifier behind the stream, held from [initState]: on a touch host
  /// the page's lifetime bounds the search ([_endSearchIfTouch]).
  late final AssistantNotifier _notifier =
      ref.read(assistantNotifierProvider.notifier);

  /// Read once, in [initState]: the host does not change under a mounted
  /// page. Held in a field so the dispose path never touches `ref`.
  late final bool _touchHost = !ref.read(isDesktopHostProvider);

  /// Ends the search on a touch host only.
  ///
  /// On a phone the search panel's query survives its dismissal (mask tap /
  /// back key keep the results), so the query now outlives the PANEL — the
  /// page is the thing that must not carry it across. A query left on the
  /// notifier while the page is away (the search circle sits on every phone
  /// tab but filters THIS page's notifier) must not start filtering the
  /// moment the page comes back either. A desktop host resets the query on
  /// every dismissal already and keeps its focus-hand-back; untouched.
  void _endSearchIfTouch() {
    if (_touchHost) _notifier.endSearch();
  }

  /// The leave-path variant: ends the search OUTSIDE the unmount pass.
  ///
  /// `endSearch` writes the notifier's state and riverpod notifies listeners
  /// SYNCHRONOUSLY with the write. During the page's own unmount that
  /// notification can never reach a build-legal target: from dispose() the
  /// element is already defunct (markNeedsBuild's defunct assert), and from
  /// deactivate() the subtree has already been detached — deactivateChild
  /// nulls the parent chain BEFORE the State hook runs — so the notification
  /// lands on an element that is active but no longer a descendant of the
  /// current build target ("setState() or markNeedsBuild() called during
  /// build"; 2026-12-21 test log, both shapes observed, the teardown of every
  /// test pumping a fresh root included). A microtask runs after the unmount
  /// has finished: the page's subscription is closed and the notification
  /// finds no dead listener (flutter_test's asyncBarrier drains it before the
  /// pending-timer checks, and on the device it drains at the next event).
  void _endSearchOnLeave() {
    if (!_touchHost) return;
    scheduleMicrotask(_notifier.endSearch);
  }

  @override
  void dispose() {
    _focusResetTimer?.cancel();
    // Release any download waiters whose transfer never reached a terminal
    // state — a disposed page must not keep futures suspended.
    for (final waiter in _downloadWaiters) {
      if (!waiter.isCompleted) waiter.complete(false);
    }
    _downloadWaiters.clear();
    _rowKeys.clear();
    WidgetsBinding.instance.removeObserver(this);
    _endSearchOnLeave();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Direct, not deferred: the page IS the element being built here — the
    // notification lands while it is already dirty, which markNeedsBuild
    // folds into the build in progress. On a phone shell this wipes a query
    // left on the notifier while the page was away, so the transcript
    // arrives unfiltered (and cannot flash one filtered frame).
    _endSearchIfTouch();
  }

  /// The keyboard came or went: rebuild, so the mobile stream's bottom
  /// clearance follows the composer.
  ///
  /// The keyboard state is read off the FlutterView, and `View.of(context)`
  /// never notifies for an inset change (same view instance) — the Scaffold
  /// re-lays the body out, but nothing rebuilt THIS page: with the keyboard
  /// up the composer had already moved down to its 8px inset while the
  /// stream kept the 158px clearance of the tab-bar layout, leaving ~100px
  /// of blank aurora under the newest bubble (2026-12-19 手机截图).
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = View.of(context);
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    if (inset != _imeInset) setState(() => _imeInset = inset);
  }

  /// Consumes [assistantFocusKeyProvider]: matches it against the loaded
  /// items, scrolls the match into view and pulses it for [_focusWindow],
  /// then resets the provider so a later identical tap re-triggers.
  ///
  /// Reached both via build (cold path — the router set the key before the
  /// page was pushed, so no change fires after listen-registration) and via
  /// ref.listen (page already open, foreground tap). A key with no match
  /// stays pending until the data arrives or the window clears it.
  void _consumeFocus(String? key) {
    if (key == null || key.isEmpty) return;
    if (_activeFocusHash != null) return;
    final items = ref.read(assistantNotifierProvider).valueOrNull?.items;
    if (items == null) return;
    String? hash;
    for (final item in items) {
      if (item.dedupHash == key || item.payload == key) {
        hash = item.dedupHash;
        break;
      }
    }
    if (hash == null) return;
    _activeFocusHash = hash;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {}); // reveal the highlight
      final rowContext = _rowKeys[hash]?.currentContext;
      if (rowContext != null) {
        unawaited(Scrollable.ensureVisible(
          rowContext,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ));
      }
      _focusResetTimer?.cancel();
      _focusResetTimer = Timer(_focusWindow, () {
        if (!mounted) return;
        setState(() => _activeFocusHash = null);
        ref.read(assistantFocusKeyProvider.notifier).state = null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // AC-T34-2: consume the tap router's locator (both orders — see
    // [_consumeFocus]).
    final focusKey = ref.watch(assistantFocusKeyProvider);
    ref.listen<String?>(assistantFocusKeyProvider, (_, next) {
      _consumeFocus(next);
    });

    final asyncState = ref.watch(assistantNotifierProvider);
    final assistantData = asyncState.valueOrNull;
    final downloads = ref.watch(downloadStatesProvider).value ??
        const <String, DownloadState>{};

    // Chat alignment rule input: THIS device's id; null while unpaired /
    // not loaded — the direction still goes through [isOwnClip], which
    // treats the unpaired local-first marker as mine (本地的消息永远在右边).
    final myDeviceId = ref.watch(myDeviceIdProvider);

    // B3 (2026-11 user report): with the shell rail mounted, the rail brand
    // row already carries the live status dot — a second one here duplicated
    // it on desktop / tablet. The page keeps its own dot only when NO rail
    // exists (shell `none`: phones and sub-480 windows, AC5 zero-regression).
    // B4: the same rail presence removes the whole AppBar — hence the dot,
    // search, filter and settings below all live strictly in the phone band.
    final shellMode = QCopyShellScope.modeOf(context);
    final hasRail = shellMode != QCopyShellMode.none;
    // FR-3 mobile shell: ONE source for the composer's bottom inset and the
    // stream's clearance under it — both follow the keyboard
    // ([_AssistantPageState.didChangeMetrics]).
    final composerBottom = AssistantPage.composerBottomInsetFor(
      imeInset: _imeInset,
      navInset: MediaQuery.viewPaddingOf(context).bottom,
    );

    _consumeFocus(focusKey);
    return QCopyStyleScope.fluent(
      child: Scaffold(
        // 液态玻璃 B: with a glass shell mounted (desktop bands AND the
        // FR-3 mobile shell) the page must let the aurora show through —
        // the compact theme's scaffold colour is opaque and would hide it
        // on a phone. The `none` band keeps the theme colour.
        backgroundColor: hasRail ? Colors.transparent : null,
        // Shell band: NO AppBar at all — `null` lets the body take the full
        // pane height (no empty title strip above the bubbles). The phone
        // band keeps the full legacy AppBar, untouched.
        appBar: hasRail
            ? null
            : AppBar(
                // Chat redesign: the TitleBar carries no app wordmark — the
                // connection state is the dot in the leading slot (phone
                // band only; the rail brand row owns it once a rail is
                // mounted).
                leading: ConnectionStatusDot(
                  // 2026-12 手动重试连接: the session-level reconnect this
                  // stub was waiting on (T-37) landed as session.retryNow.
                  onRetry: () => ref.read(connectionRetryProvider)(),
                  onRepair: () =>
                      Navigator.of(context).pushNamed(Routes.pairingGuide),
                ),
                actions: [
                  Semantics(
                    label: l10n.assistantSearchTooltip,
                    button: true,
                    child: IconButton(
                      key: const Key('assistant_search_toggle'),
                      icon: const Icon(Icons.search),
                      tooltip: l10n.assistantSearchTooltip,
                      onPressed: _openSearchDialog,
                    ),
                  ),
                  // The type filter is a phone-band AppBar action only: the
                  // shell band (desktop / tablet) keeps its chat pane
                  // chrome-free, and filtering there is reachable through the
                  // Ctrl+K summary panel's type tabs.
                  //
                  // Flexible + scale-down: at narrow phone widths the toolbar's
                  // trailing slot can shrink below the dropdown's natural size
                  // (two 40px buttons + label text) — scaling beats the striped
                  // overflow, both in tests and on real narrow windows.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AssistantFilterDropdown(
                        filter: assistantData?.filter ?? AssistantFilter.all,
                        onSelected: _applyFilter,
                      ),
                    ),
                  ),
                  Semantics(
                    label: l10n.assistantSettingsTooltip,
                    button: true,
                    child: IconButton(
                      icon: const Icon(Icons.settings_outlined),
                      tooltip: l10n.assistantSettingsTooltip,
                      onPressed: () =>
                          Navigator.of(context).pushNamed(Routes.settings),
                    ),
                  ),
                ],
              ),
        // 液态玻璃 B (vB chat stage): on the shell band the stream runs
        // FULL-BLEED and the composer block FLOATS over it (kit chat stage)
        // — the bottom fade then softens content genuinely passing under
        // the glass. The phone band keeps the flow Column verbatim (AC5):
        // its composer rides the keyboard resize in flow.
        body: QCopyShellScope.modeOf(context) != QCopyShellMode.none
            ? Stack(
                children: [
                  Positioned.fill(
                    child: asyncState.when(
                      loading: () => _loadingSkeleton(),
                      error: (error, _) => _betweenMobileChrome(
                        // 桌面端允许未配对: the unpaired graph is a
                        // supported state — surface the pairing CTA, not a
                        // fake cache error. Every other failure keeps the
                        // honest retryable placeholder.
                        error is StoreUnavailableError && error.unpaired
                            ? QCopyUnpairedState(
                                onPair: () => Navigator.of(context)
                                    .pushNamed(Routes.pairingGuide),
                              )
                            : AssistantErrorPlaceholder(
                                onRetry: () => ref
                                    .read(assistantNotifierProvider.notifier)
                                    .reload(),
                              ),
                      ),
                      data: (state) => _buildStream(
                          context, l10n, state, myDeviceId, downloads),
                    ),
                  ),
                  // FR-3 mobile shell: the banner sits below the top chrome
                  // (the stream passes under the chrome; the banner must not
                  // collide with the hub pill / title).
                  Positioned(
                    top:
                        QCopyShellScope.modeOf(context) == QCopyShellMode.mobile
                            ? QCopyGlassDimens.mobileContentTop
                            : 0,
                    left: 0,
                    right: 0,
                    child: const MissedFilesBanner(),
                  ),
                  // The floating bottom block: A4 sending partition + the
                  // delete-undo strip + the composer, all glass panels over
                  // the stream.
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSize(
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                          alignment: Alignment.bottomCenter,
                          child: assistantData == null
                              ? const SizedBox(width: double.infinity)
                              : AssistantSendingSection(
                                  entries: assistantData.sending,
                                  onRetry: ref
                                      .read(assistantNotifierProvider.notifier)
                                      .retrySend,
                                ),
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                          alignment: Alignment.bottomCenter,
                          child: assistantData?.canUndo ?? false
                              ? AssistantUndoBar(
                                  onUndo: () => unawaited(ref
                                      .read(assistantNotifierProvider.notifier)
                                      .undoDelete()),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                        AssistantInputBar(
                          onSend: _sendText,
                          onSendImages: _sendImages,
                          onSendFiles: _sendFiles,
                          bottomInset: shellMode == QCopyShellMode.mobile
                              ? composerBottom
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  const MissedFilesBanner(),
                  asyncState.when(
                    loading: () => const Expanded(child: AssistantSkeleton()),
                    error: (error, _) => Expanded(
                      // 桌面端允许未配对: the unpaired graph is a supported
                      // state — surface the pairing CTA, not a fake cache
                      // error. Every other failure keeps the honest
                      // retryable placeholder.
                      child: error is StoreUnavailableError && error.unpaired
                          ? QCopyUnpairedState(
                              onPair: () => Navigator.of(context)
                                  .pushNamed(Routes.pairingGuide),
                            )
                          : AssistantErrorPlaceholder(
                              onRetry: () => ref
                                  .read(assistantNotifierProvider.notifier)
                                  .reload(),
                            ),
                    ),
                    data: (state) => Expanded(
                      child: _buildStream(
                          context, l10n, state, myDeviceId, downloads),
                    ),
                  ),
                  // The composer lives INSIDE the body on purpose: Scaffold
                  // only shrinks the body by the keyboard and leaves
                  // bottomNavigationBar pinned at the screen bottom — on a
                  // phone the IME covered it completely. As a body row it
                  // rides the resize and stays above the keyboard.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    alignment: Alignment.bottomCenter,
                    child: assistantData == null
                        ? const SizedBox(width: double.infinity)
                        : AssistantSendingSection(
                            entries: assistantData.sending,
                            onRetry: ref
                                .read(assistantNotifierProvider.notifier)
                                .retrySend,
                          ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    alignment: Alignment.bottomCenter,
                    child: assistantData?.canUndo ?? false
                        ? AssistantUndoBar(
                            onUndo: () => unawaited(ref
                                .read(assistantNotifierProvider.notifier)
                                .undoDelete()),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  AssistantInputBar(
                    onSend: _sendText,
                    onSendImages: _sendImages,
                    onSendFiles: _sendFiles,
                  ),
                ],
              ),
      ),
    );
  }

  /// 类型筛选: hands a dropdown choice to the shared notifier — the one
  /// filter state the stream, the empty / no-results placeholders and the
  /// Ctrl+K summary panel's tabs all read, so the surfaces can never
  /// disagree. A no-op while the stream is still loading (nothing to
  /// narrow) and for the already-active option.
  void _applyFilter(AssistantFilter next) {
    final current = ref.read(assistantNotifierProvider).valueOrNull?.filter;
    if (current != null && next != current) {
      ref.read(assistantNotifierProvider.notifier).applyFilter(next);
    }
  }

  Widget _buildStream(
    BuildContext context,
    AppLocalizations l10n,
    AssistantState state,
    String? myDeviceId,
    Map<String, DownloadState> downloads,
  ) {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    final hasQueryOrFilter =
        state.activeQuery.isNotEmpty || state.filter != AssistantFilter.all;

    if (!state.hasVisibleItems) {
      if (hasQueryOrFilter) {
        return _betweenMobileChrome(
          AssistantNoResultsPlaceholder(
            onClear: () {
              notifier.search('');
              notifier.applyFilter(AssistantFilter.all);
            },
          ),
        );
      }
      return _betweenMobileChrome(const AssistantEmptyPlaceholder());
    }

    // Entrance fade: bubbles that arrived after the initial stream load
    // (send echo / receive) fade in; the primed population never re-animates.
    final liveHashes = <String>{
      for (final item in state.visibleItems) item.dedupHash,
    };
    if (!_streamPrimed) {
      _streamPrimed = true;
      _knownHashes = liveHashes;
      _freshHashes = const {};
    } else {
      _freshHashes = liveHashes.difference(_knownHashes);
      _knownHashes = liveHashes;
    }

    // Focus bubbles live as long as their items do (GlobalKey hygiene).
    _rowKeys.removeWhere((hash, _) => !liveHashes.contains(hash));

    // Chat order: favorites keep their conversation position (2026-12-07
    // 用户决定「收藏的条目不要置顶」— the old pinned-first merge dragged every
    // favorited row to the latest end of the transcript). Newest-first
    // state order rendered in a REVERSE list so index 0 is the bottom —
    // the stream opens scrolled to the latest message, exactly like a
    // chat transcript.
    final merged = state.visibleItems;

    return RefreshIndicator(
      onRefresh: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        await notifier.refresh();
        if (!mounted) return;
        messenger?.showSnackBar(
          SnackBar(content: Text(l10n.syncedSnackbar)),
        );
      },
      // 液态玻璃 B §3.3: on the shell band the composer FLOATS over the
      // stream, so the list reserves the composer zone (chatPaddingBottom)
      // and fades through the glass edge (bottom band only — the title bar
      // is in flow, nothing passes under it). The phone band is plain flow:
      // no glass over the content, no fade.
      //
      // FR-3 mobile shell: [_mobileStream] (full-bleed stream + large title).
      // The composer inset is recomputed here from the same rule the page's
      // own build uses — a single source for both.
      child: QCopyShellScope.modeOf(context) == QCopyShellMode.mobile
          ? _mobileStream(
              l10n,
              merged,
              myDeviceId,
              downloads,
              AssistantPage.composerBottomInsetFor(
                imeInset: _imeInset,
                navInset: MediaQuery.viewPaddingOf(context).bottom,
              ),
            )
          : QCopyShellScope.modeOf(context) != QCopyShellMode.none
              ? GlassScrollFade.bottom(
                  child: ListView.builder(
                    key: const Key('assistant_history_list'),
                    reverse: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(
                      bottom: QCopyGlassDimens.chatPaddingBottom,
                    ),
                    itemCount: merged.length,
                    itemBuilder: (context, index) => _dismissible(
                        context, l10n, merged[index], myDeviceId, downloads),
                  ),
                )
              : ListView.builder(
                  key: const Key('assistant_history_list'),
                  reverse: true,
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: merged.length,
                  itemBuilder: (context, index) => _dismissible(
                      context, l10n, merged[index], myDeviceId, downloads),
                ),
    );
  }

  /// FR-3 mobile shell stream (kit `.frame.mobile .chat{padding:66px 14px
  /// 158px}`): the list spans the FULL window — older bubbles pass under
  /// the top chrome, the newest ones under the composer and tab bar (fading
  /// through the glass edge). The large title (kit `.ltitle`) sits at the
  /// very top of the scrolling content, i.e. the LAST index of a reverse
  /// list; the capsule title is always revealed on this page (pinned to the
  /// newest message = "scrolled").
  Widget _mobileStream(
    AppLocalizations l10n,
    List<RecentItem> merged,
    String? myDeviceId,
    Map<String, DownloadState> downloads,
    double composerBottom,
  ) {
    return GlassScrollFade.bottom(
      // kit `.frame.mobile .chat{mask-image:linear-gradient(180deg,#000
      // calc(100% - 178px),rgba(0,0,0,.2) calc(100% - 126px))}`.
      near: QCopyGlassDimens.mobileChatFadeNear,
      far: QCopyGlassDimens.mobileChatFadeFar,
      floor: QCopyGlassDimens.mobileChatFadeFloor,
      child: ListView.builder(
        key: const Key('assistant_history_list'),
        reverse: true,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          QCopyGlassDimens.mobileChatSide,
          QCopyGlassDimens.mobileContentTop,
          QCopyGlassDimens.mobileChatSide,
          // kit 158px with the keyboard down (86 + 52 + 20); the same
          // composer + gap measured from the keyboard while it is up.
          AssistantPage.mobileStreamBottomPaddingFor(
            composerBottomInset: composerBottom,
          ),
        ),
        itemCount: merged.length + 1,
        itemBuilder: (context, index) => index == merged.length
            ? MobileLargeTitle(l10n.shellTabChat)
            : _dismissible(context, l10n, merged[index], myDeviceId, downloads),
      ),
    );
  }

  /// Keeps a centred non-stream state (loading / error / unpaired) between
  /// the mobile chrome zones instead of the full-window centre — the page
  /// body spans the whole window under the floating chrome there. A no-op on
  /// every other band.
  Widget _betweenMobileChrome(Widget child) =>
      QCopyShellScope.modeOf(context) == QCopyShellMode.mobile
          ? Padding(
              padding: const EdgeInsets.only(
                top: QCopyGlassDimens.mobileContentTop,
                bottom: QCopyGlassDimens.mobileTabBarBottom +
                    QCopyGlassDimens.mobileTabBarHeight,
              ),
              child: child,
            )
          : child;

  /// The loading state. On the phone shell (2026-12-19 用户要求「列表加载
  /// 增加骨架屏」) it is bubble-shaped placeholders laid out in the
  /// transcript's own zone — the same top / bottom insets as the stream —
  /// so the real bubbles land on an identical frame; every other band keeps
  /// the stock row skeleton.
  Widget _loadingSkeleton() {
    if (QCopyShellScope.modeOf(context) != QCopyShellMode.mobile) {
      return const AssistantSkeleton();
    }
    return const Padding(
      key: Key('assistant_mobile_skeleton'),
      padding: EdgeInsets.only(
        top: QCopyGlassDimens.mobileContentTop,
        bottom: QCopyGlassDimens.mobileChatBottom,
      ),
      child: MobileChatSkeleton(),
    );
  }

  Widget _dismissible(
    BuildContext context,
    AppLocalizations l10n,
    RecentItem item,
    String? myDeviceId,
    Map<String, DownloadState> downloads,
  ) {
    final rowKey = _rowKeys.putIfAbsent(item.dedupHash, GlobalKey.new);
    // Image preview: the stored bytes when they exist, otherwise (image-shaped
    // records only) pulled through the lazy download. Null = the bubble's
    // glyph placeholder.
    final preview = ref.watch(bubblePreviewProvider(item)).valueOrNull;
    return Dismissible(
      key: Key('dismiss_${item.dedupHash}'),
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.horizontal: QCopyCompactDimens.swipeDismissRatio,
      },
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: QCopySpacing.space6),
        child: Icon(Icons.delete_outline,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      secondaryBackground: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: QCopySpacing.space6),
        child: Icon(Icons.delete_outline,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      onDismissed: (_) => _delete(l10n, item),
      child: QCopyItemRow(
        key: rowKey,
        layout: QCopyItemRowLayout.bubble,
        direction: isOwnClip(item, myDeviceId)
            ? QCopyItemDirection.mine
            : QCopyItemDirection.other,
        keySeed: item.dedupHash,
        animateEntrance: _freshHashes.contains(item.dedupHash),
        highlighted: _activeFocusHash == item.dedupHash,
        data: _bubbleData(l10n, item, downloads[item.dedupHash], preview),
        semanticLabel: _bubbleLabel(l10n, item, downloads[item.dedupHash]),
        // Text bubbles route through onAction(copy) with the pulse; a FILE
        // bubble opens its action sheet (打开 / 隔空分享 / 下载); an image
        // bubble goes straight to the fullscreen viewer.
        onTap: () => _tapBubble(l10n, item, preview),
        onOpenText: () => _openTextViewer(item),
        onLongPress: (position) => _openMenu(l10n, item, position),
        onAction: (action) => switch (action) {
          QCopyItemAction.copy => _copy(l10n, item),
          QCopyItemAction.download => unawaited(_downloadThenSaveAs(item)),
          QCopyItemAction.cancel => unawaited(
              ref.read(mobileDownloadServiceProvider).cancel(item),
            ),
          QCopyItemAction.retry => unawaited(
              ref.read(mobileDownloadServiceProvider).download(item),
            ),
          _ => {},
        },
      ),
    );
  }

  /// Maps one history record (plus its kernel download snapshot and preview
  /// bytes) onto the shared row's normalized data — the row itself never
  /// learns about [DownloadState] (2026-10 consolidation).
  QCopyItemRowData _bubbleData(
    AppLocalizations l10n,
    RecentItem item,
    DownloadState? download,
    List<int>? preview,
  ) {
    final label = clipBubbleDisplayLabel(item);
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;
    final previewBytes = stablePreviewBytes(preview);
    final status = download == null
        ? null
        : switch (download.status) {
            DownloadStatus.idle => null,
            DownloadStatus.queued => QCopyItemStatus(
                label: l10n.itemFileQueued,
                icon: Icons.schedule,
                tone: QCopyTone.brand,
              ),
            DownloadStatus.running => QCopyItemStatus(
                label: l10n.itemFileDownloading(
                  ((download.fraction ?? 0) * 100).round(),
                ),
                icon: Icons.download,
                tone: QCopyTone.brand,
                progress: (download.fraction ?? 0).clamp(0.0, 1.0),
              ),
            DownloadStatus.done => QCopyItemStatus(
                label: l10n.itemFileDone,
                icon: Icons.check_circle_outline,
                tone: QCopyTone.success,
              ),
            DownloadStatus.failed => QCopyItemStatus(
                label: l10n.itemFileFailed,
                icon: Icons.error_outline,
                tone: QCopyTone.danger,
              ),
          };
    final primaryAction = isFile
        ? switch (download?.status ?? DownloadStatus.idle) {
            DownloadStatus.idle => QCopyItemAction.download,
            DownloadStatus.running => QCopyItemAction.cancel,
            DownloadStatus.failed => QCopyItemAction.retry,
            DownloadStatus.queued || DownloadStatus.done => null,
          }
        : null;
    return QCopyItemRowData(
      type: item.type,
      primary: label,
      // 长文本 (2026-11-28 卡死报告): 气泡只渲染截断串（排版预算有界），
      // 超限条目点击打开滚动查看器看全文；复制入口保留在右键菜单与查看器内。
      opensTextViewer: item.type == ClipItemType.text &&
          clipTextExceedsBubbleCap(item.payload ?? ''),
      // The bubble meta line carries the time only — the sender identity
      // stays in the screen-reader label.
      secondary: _formatTs(item.serverTs),
      primaryMono: isFile,
      kind: switch (item.type) {
        ClipItemType.image => FileClipKind.image,
        ClipItemType.fileSmall ||
        ClipItemType.fileLarge =>
          FileMetadata.fromItem(item).kind,
        ClipItemType.text => FileClipKind.other,
      },
      imagePreview: previewBytes,
      imageLabel: label.isEmpty ? null : label,
      status: status,
      primaryAction: primaryAction,
    );
  }

  /// PRD §5: the whole bubble reads as ONE coherent screen-reader
  /// announcement — payload (or type), the from-device phrase (chat
  /// redesign copyability contract), time, pin state and the file download
  /// state.
  String _bubbleLabel(
    AppLocalizations l10n,
    RecentItem item,
    DownloadState? download,
  ) {
    final label = clipBubbleDisplayLabel(item);
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;
    return [
      if (label.isEmpty) _bubbleTypeLabel(l10n, item) else label,
      _sourcePhrase(l10n, item),
      _formatTs(item.serverTs),
      if (item.pinned) l10n.a11yItemPinnedState,
      if (isFile) _fileStateLabel(l10n, download),
    ].join(', ');
  }

  /// PRD §5: the from-device phrase — this device's sends vs other
  /// devices' messages — spoken with the copyability contract.
  String _sourcePhrase(AppLocalizations l10n, RecentItem item) {
    final isMine = isOwnClip(item, ref.read(myDeviceIdProvider));
    return switch (item.type) {
      ClipItemType.text => isMine
          ? l10n.bubbleA11yMineText
          : l10n.bubbleA11yOtherText(item.sourceDevice ?? ''),
      ClipItemType.image => isMine
          ? l10n.bubbleA11yMineImage
          : l10n.bubbleA11yOtherImage(item.sourceDevice ?? ''),
      ClipItemType.fileSmall || ClipItemType.fileLarge => isMine
          ? l10n.bubbleA11yMineFile
          : l10n.bubbleA11yOtherFile(item.sourceDevice ?? ''),
    };
  }

  /// PRD §5: the file download state spoken for screen readers (file rows).
  String _fileStateLabel(AppLocalizations l10n, DownloadState? download) {
    return switch (download?.status ?? DownloadStatus.idle) {
      DownloadStatus.idle => l10n.itemFileDownload,
      DownloadStatus.queued => l10n.itemFileQueued,
      DownloadStatus.running => l10n.itemFileDownloading(
          ((download?.fraction ?? 0) * 100).round(),
        ),
      DownloadStatus.done => l10n.itemFileDone,
      DownloadStatus.failed => l10n.itemFileFailed,
    };
  }

  String _bubbleTypeLabel(AppLocalizations l10n, RecentItem item) {
    return switch (item.type) {
      ClipItemType.image => l10n.itemImageLabel,
      ClipItemType.fileSmall || ClipItemType.fileLarge => '',
      ClipItemType.text => '',
    };
  }

  String _formatTs(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(dt.hour)}:${two(dt.minute)}';
    return sameDay ? clock : '${two(dt.month)}-${two(dt.day)} $clock';
  }

  // -- Actions ------------------------------------------------------------------

  /// Opens the SmartDialog search popup above the transcript.
  ///
  /// Dismissal clears the active query: the field is gone with the dialog, so
  /// a filter nobody can see would leave the stream looking empty. The page's
  /// toggle shares the shell's one opener with it (2026-12-20): the rail, the
  /// shortcut and this button cannot drift apart, and closing the popup
  /// releases the soft keyboard on a touch host instead of raising it again
  /// over the page (see [openSearchPanel]).
  Future<void> _openSearchDialog() => openSearchPanel(ref);

  /// Save/open name of [item]: the real filename for file clips (whose
  /// payload is metadata JSON), the hash when nothing name-like came through.
  String _displayName(RecentItem item) {
    final label = clipDisplayLabel(item);
    return label.isEmpty ? item.dedupHash : label;
  }

  void _copy(AppLocalizations l10n, RecentItem item) {
    // Text only — image / file bubbles route to [_openItem] instead (the
    // system clipboard is text-only, A-ARCH-4).
    final payload = item.payload ?? '';
    if (item.type != ClipItemType.text || payload.isEmpty) return;
    ref.read(clipboardProvider).writeText(payload);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.copiedSnackbar)),
    );
  }

  /// 超限长文本的全文查看器（2026-11-28 交互定稿）：滚动弹窗展示完整
  /// payload，弹窗内带复制入口。
  Future<void> _openTextViewer(RecentItem item) async {
    await showClipTextViewer(context, text: item.payload ?? '');
  }

  /// 点击气泡的分流（2026-10-21 交互定稿）：文件 → 弹操作菜单，「打开 /
  /// 隔空分享 / 下载」都在那一次点击之后；看得见图的那一类（图片，以及带图片
  /// 预览的图片型文件卡）→ 应用内全屏查看器，不弹菜单。文本由共享行自己走
  /// onAction(copy)。
  void _tapBubble(AppLocalizations l10n, RecentItem item, List<int>? preview) {
    final showsPicture =
        preview != null && preview.isNotEmpty && isImageShapedClip(item);
    final isPlainFile = (item.type == ClipItemType.fileSmall ||
            item.type == ClipItemType.fileLarge) &&
        !showsPicture;
    if (isPlainFile) {
      // No pointer position on the tap route: the desktop menu falls back
      // to its centred placement (AC17's cursor anchor applies to the
      // pointer routes — long-press / right-click, which carry a position).
      unawaited(_openMenu(l10n, item, null));
      return;
    }
    unawaited(_openItem(item, preview));
  }

  /// 打开（菜单项 / 图片分流）：图片 → 全屏查看器（会话内左右翻页 + 双指缩放，
  /// 不再跳系统相册）；其它文件 → 系统默认程序打开。
  ///
  /// Inline content (image previews) resolves straight from the local cache; a
  /// file that was never downloaded is fetched first and opens the moment it
  /// lands. Failures are reported, never faked into success.
  Future<void> _openItem(RecentItem item, List<int>? preview) async {
    final l10n = AppLocalizations.of(context)!;
    if (preview != null && preview.isNotEmpty) {
      if (isImageShapedClip(item)) {
        await _showImageViewer(item);
        return;
      }
      final name = clipExportFilename(item, headerBytes: preview);
      final ok =
          await ref.read(openClipProvider).openBytes(preview, filename: name);
      if (!ok) _showOpenFailed(l10n);
      return;
    }
    final path = await ref.read(mobileDownloadServiceProvider).localPath(item);
    if (path != null) {
      // Already on disk: open it — a refused launch is reported, never
      // retried through the network.
      final exportName = clipExportFilename(item, sourcePath: path);
      final ok = await ref
          .read(openClipProvider)
          .openLocalFile(path, filename: exportName);
      if (!ok) _showOpenFailed(l10n);
      return;
    }
    // Not local yet: download it, then open on arrival (single tap).
    unawaited(_downloadThenOpen(item));
  }

  /// 本会话的图片画廊：聊天顺序（旧 → 新），字节由 [bubblePreviewProvider]
  /// 解析，查看器内没拉到的那张可以就地补拉。
  Future<void> _showImageViewer(RecentItem initial) async {
    final items = ref.read(assistantNotifierProvider).valueOrNull?.items ??
        const <RecentItem>[];
    final images = [
      for (final item in items)
        if (isImageShapedClip(item)) item,
    ];
    if (images.isEmpty) return;
    // rail 档走全应用蒙层（盖住左 rail），手机档仍是全屏路由（需求 4）。
    await showAppImageViewer(
      context,
      entries: [
        for (final item in images)
          ImageViewerEntry(item: item, caption: _displayName(item)),
      ],
      initialIndex: images.indexOf(initial).clamp(0, images.length - 1),
      loader: (item) => ref.read(bubblePreviewProvider(item).future),
      onDownload: (item) =>
          ref.read(mobileDownloadServiceProvider).download(item),
    );
  }

  /// Longest a tap-initiated flow waits on a lazy download (open / share).
  static const Duration _downloadWaitWindow = Duration(minutes: 10);

  /// Streams [item]'s lazy download to its terminal state and returns the
  /// verified local path — null when the transfer failed, timed out, or the
  /// page went away (the waiters in [_downloadWaiters] are released on
  /// dispose). Open / save-as / share all gate on this one landing.
  Future<String?> _downloadToLocalPath(RecentItem item,
      {Duration? timeout}) async {
    final service = ref.read(mobileDownloadServiceProvider);
    final settled = Completer<bool>();
    _downloadWaiters.add(settled);
    final sub = service.states.listen((state) {
      if (state.key != item.dedupHash || settled.isCompleted) return;
      if (state.status == DownloadStatus.done) settled.complete(true);
      if (state.status == DownloadStatus.failed) settled.complete(false);
    });
    try {
      await service.download(item);
      final arrived = timeout == null
          ? await settled.future
          : await settled.future.timeout(timeout, onTimeout: () => false);
      return arrived ? await service.localPath(item) : null;
    } on Object {
      return null;
    } finally {
      _downloadWaiters.remove(settled);
      // Cancelled, never awaited: a broadcast subscription's teardown rides
      // the stream's own event queue, and the caller's open / save / share
      // must not stall behind it.
      unawaited(sub.cancel());
    }
  }

  /// Streams one download to its terminal state, then opens the file.
  Future<void> _downloadThenOpen(RecentItem item) async {
    // Resolved before the waits: dispose() releases a pending waiter, and `ref`
    // is off-limits once the page is gone.
    final openClip = ref.read(openClipProvider);
    final path = await _downloadToLocalPath(item, timeout: _downloadWaitWindow);
    var ok = false;
    if (path != null) {
      try {
        final exportName = clipExportFilename(item, sourcePath: path);
        ok = await openClip.openLocalFile(path, filename: exportName);
      } on Object {
        // A failed copy / refused launch is a failure, never a silent crash.
        ok = false;
      }
    }
    if (!ok && mounted) _showOpenFailed(AppLocalizations.of(context)!);
  }

  /// Streams one download to its terminal state, then offers the verified
  /// file through the system save dialog (2026-10: 下载 = 选保存位置).
  /// A dialog cancel leaves the cache copy in place (tap-open keeps
  /// working); a failed transfer rides the card's own retry state.
  Future<void> _downloadThenSaveAs(RecentItem item) async {
    final path = await _downloadToLocalPath(item);
    if (!mounted) return;
    if (path == null) {
      _showSnackBar(AppLocalizations.of(context)!.fileSaveFailedSnackbar);
      return;
    }
    final name = clipExportFilename(item, sourcePath: path);
    try {
      final saved = await ref
          .read(filePickerProvider)
          .saveFileAs(fileName: name, sourcePath: path);
      if (saved != null && mounted) {
        _showSnackBar(AppLocalizations.of(context)!.fileSavedTo(name));
      }
    } on Object {
      if (mounted) {
        _showSnackBar(AppLocalizations.of(context)!.fileSaveFailedSnackbar);
      }
    }
  }

  // -- Near-field share (AirDrop equivalent) ---------------------------------

  /// 隔空分享: hands the clip to the OS share sheet, which is where Android's
  /// Quick Share lists the devices physically nearby (and where iOS AirDrop
  /// will live). This is the exit for a device the hub has never met — QCopy's
  /// own transport is not involved.
  ///
  /// A clip that was never downloaded lands first (single tap, like opening).
  /// The cache blob is content-addressed and extension-less, so it is
  /// materialised under the clip's real filename — in a directory of its own,
  /// because two clips can share a name and the receiver must get THIS clip's
  /// bytes under it. Images whose filename lacks an extension (e.g. legacy
  /// `clipboard-image` / `shared-image` or hash-only `ClipItemType.image`) get
  /// their real extension sniffed from magic bytes / MIME so receivers like
  /// WeChat can open them.
  Future<void> _shareItem(RecentItem item) async {
    // One sheet at a time: a second pending share_plus call tears the first
    // one down and reports it as a failure.
    if (_shareInFlight) return;
    _shareInFlight = true;
    try {
      // All seams resolve before the waits: `ref` is off-limits after a
      // dispose, and the download wait below is exactly what dispose releases.
      final share = ref.read(nearbyShareProvider);
      final openClip = ref.read(openClipProvider);
      // No surface on this host — the sheet does not offer the tile either.
      if (share == null) return;
      final service = ref.read(mobileDownloadServiceProvider);
      final previews = ref.read(imagePreviewStoreProvider);

      String? path = await service.localPath(item);
      if (!mounted) return;
      List<int>? inlineBytes;
      if (path == null &&
          item.type == ClipItemType.fileSmall &&
          isImageShapedClip(item)) {
        // Inline image (<= 512 KB): full bytes live in ImagePreviewStore; a
        // pure inline file_small carries no hub blob to download.
        final preview = await previews.read(item.dedupHash);
        if (!mounted) return;
        if (preview != null && preview.isNotEmpty) {
          inlineBytes = preview;
        }
      }
      if (path == null && inlineBytes == null) {
        path = await _downloadToLocalPath(item, timeout: _downloadWaitWindow);
        if (!mounted) return;
        if (path == null &&
            item.type != ClipItemType.image &&
            isImageShapedClip(item)) {
          // Own-sent image (> 512 KB, <= 8 MB) persists full bytes in
          // ImagePreviewStore before upload — still shareable when offline.
          final preview = await previews.read(item.dedupHash);
          if (!mounted) return;
          if (preview != null && preview.isNotEmpty) {
            inlineBytes = preview;
          }
        }
      }
      if (path == null && inlineBytes == null) {
        // The bytes never arrived; that is not a share-sheet problem.
        _showSnackBar(AppLocalizations.of(context)!.shareNotLocalSnackbar);
        return;
      }
      String? named;
      try {
        if (path != null) {
          final name = clipExportFilename(item, sourcePath: path);
          named = await openClip.materialise(path,
              filename: name, folder: item.dedupHash);
        } else {
          final bytes = inlineBytes!;
          final name = clipExportFilename(item, headerBytes: bytes);
          named = await openClip.materialiseBytes(bytes,
              filename: name, folder: item.dedupHash);
        }
      } on Object {
        named = null;
      }
      final presented = named == null ? false : await share.shareFile(named);
      if (!presented && mounted) {
        _showSnackBar(AppLocalizations.of(context)!.shareFailedSnackbar);
      }
    } finally {
      _shareInFlight = false;
    }
  }

  /// SnackBar on the page's messenger — a no-op once the page is gone.
  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _showOpenFailed(AppLocalizations l10n) =>
      _showSnackBar(l10n.openFailedSnackbar);

  void _delete(AppLocalizations l10n, RecentItem item) {
    // No Scaffold snackbar here (2026-12 这提示不要挡住输入框): the snackbar
    // anchors to the scaffold bottom — where the composer row lives — and
    // covered the input box. The notifier flips AssistantState.canUndo and
    // the in-layout strip above the composer (the page's body column renders
    // it) carries the affordance instead.
    unawaited(ref.read(assistantNotifierProvider.notifier).deleteItem(item));
  }

  /// The clip's context menu — what a tap on a file bubble (or a long-press /
  /// right-click on any bubble) offers. The action set is the SHARED one
  /// (P0-6): desktop hosts get a cursor-positioned menu, touch hosts the
  /// bottom sheet, both rendering `clipItemActionsFor` so the chat, the file
  /// table and the summary panel can never drift apart. [position] is the
  /// global pointer position (AC17: the desktop menu anchors at the cursor;
  /// touch hosts ignore it). Null on the tap route — no pointer position
  /// there, the menu uses the centred fallback.
  Future<void> _openMenu(
    AppLocalizations l10n,
    RecentItem item,
    Offset? position,
  ) {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    return showClipItemMenu(
      context,
      ref,
      item: item,
      position: position,
      handlers: ClipItemActionHandlers(
        onOpen: (_) => _openItem(item, null),
        onShareNearby: (_) => _shareItem(item),
        onDownload: (_) => _downloadThenSaveAs(item),
        onTogglePin: (_) => notifier.togglePin(item),
        onCopyText: (_) async {
          _copy(l10n, item);
        },
        onDelete: (_) async {
          _delete(l10n, item);
        },
      ),
    );
  }

  Future<void> _sendText(String text) async {
    final l10n = AppLocalizations.of(context)!;
    final result =
        await ref.read(assistantNotifierProvider.notifier).sendText(text);
    if (!mounted) return;
    if (result.status == SendStatus.queuedOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    } else if (result.status == SendStatus.deduped) {
      // 2026-12: deduped = 这条内容刚被剪贴板监听自动同步过、已在聊天里,
      // 气泡被移除是正确语义 —— 但静默等于「发送失败」。明说。
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.shareDeduped)),
      );
    }
  }

  /// 发送图片 flow: the composer staged the picked images; bytes go out
  /// through `ClipSendService.sendImageBytes` on the send action.
  Future<void> _sendImages(List<PickedFile> images) async {
    final l10n = AppLocalizations.of(context)!;
    final results = await ref
        .read(assistantNotifierProvider.notifier)
        .sendImageAttachments(images);
    if (!mounted) return;
    if (results.any((result) => result.status == SendStatus.queuedOffline)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    }
  }

  /// 发送文件 flow (the "+" sheet's file entry).
  Future<void> _sendFiles(List<PickedFile> files) async {
    final l10n = AppLocalizations.of(context)!;
    final results =
        await ref.read(assistantNotifierProvider.notifier).sendFiles(files);
    if (!mounted) return;
    if (results.any((result) => result.status == SendStatus.queuedOffline)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    }
  }
}
