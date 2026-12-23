/// Chat composer with an AC5 width branch (2026-10 scheme E fix).
///
/// TWO composers share this widget, resolved by the same rule the shell
/// uses for the sub-480 band (width drives layout; `resolveShellMode`
/// ignores the host below [kQCopyShellNarrowBreakpoint], so the composer
/// does too — narrow desktop windows keep the pre-shell legacy layout):
///
///   * Width < 480 (the shell's `none` mobile band — phones and narrow
///     windows): the pre-scheme-E composer, restored verbatim — "+" opens a
///     modal bottom sheet (发送文件 / 发送图片) and the pick that follows
///     SENDS IMMEDIATELY (发送图片 rides `pickImages`, 发送文件 rides
///     `pickMultiple`). AC5 zero-regression: the phone behaviour is
///     identical to the pre-2026-10 composer.
///
///   * Width ≥ 480 (desktop windows and tablet-and-up touch hosts): the
///     P0-7 persistent upload bar — text field + the「文件」"+" picker +
///     the「上传」primary button ([输入域][+][上传]). One unified
///     `pickMultiple` serves files AND images: image-extension picks are
///     routed to the image-bytes send path, everything else streams as files.
///
/// Both branches send immediately — a picked attachment is already a
/// decision (its progress rides the A4 sending section above). Text goes to
/// the hub on send — there is no target-device selection (the hub forwards,
/// A-ARCH).
///
/// The resume instant-read fills the text field as a DRAFT (never
/// auto-sends): a fresh clipboard text arrives through
/// [composerDraftProvider] and, when the composer is empty, is typed into
/// the field with the subtle `assistantClipboardDraftHint` above it.
library;

import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show filePickerProvider;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show ConnectionState;

/// Extensions that route a unified pick to the image-bytes send path.
const Set<String> _kImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'heic',
  'heif',
};

/// The chat composer pinned above the bottom inset (phone composer on a
/// phone, the persistent upload bar on desktop / tablet).
class AssistantInputBar extends ConsumerStatefulWidget {
  /// Creates the composer.
  const AssistantInputBar({
    required this.onSend,
    required this.onSendImages,
    required this.onSendFiles,
    this.bottomInset,
    super.key,
  });

  /// Sends the composed text (non-empty).
  final ValueChanged<String> onSend;

  /// Sends the image bytes straight after the image pick (发送图片 flow and
  /// image-extension picks of the unified upload bar).
  final ValueChanged<List<PickedFile>> onSendImages;

  /// Sends the picked files straight after the pick (发送文件 flow).
  final ValueChanged<List<PickedFile>> onSendFiles;

  /// Bottom inset on the FR-3 mobile shell, handed down by the page so the
  /// composer and the stream's clearance below it share ONE keyboard-aware
  /// value. Null = derived here from the keyboard (standalone use).
  final double? bottomInset;

  /// Bottom inset of the composer on the FR-3 mobile shell when the
  /// keyboard inset is [imeInset] (dp) and the navigation inset is
  /// [navInset] (dp), both read off the FlutterView.
  ///
  /// Keyboard up: 8px above it (the tab bar is covered). Keyboard coming
  /// down or going away: the platform reports the inset in shrinking steps,
  /// and the composer follows it only as far as its OWN resting place — kit
  /// `.composer.mob{bottom:86px}` — and stops there. A plain "inset > 0"
  /// test kept the keyboard spacing until the very last step, so the
  /// capsule dropped to the bottom of the screen and sprang back up when
  /// the inset hit zero (2026-12-20 用户反馈: 先移到最下面再弹起来).
  ///
  /// Geometry: the page body's bottom edge sits `bodyAboveRest` above its
  /// resting height (the IME inset beyond the navigation inset it covers),
  /// so the resting inset minus that keeps the capsule's on-screen position
  /// at exactly where it rests.
  static double mobileBottomInsetFor({
    required double imeInset,
    required double navInset,
  }) {
    final bodyAboveRest = math.max(0.0, imeInset - navInset);
    return math.max(
      QCopySpacing.space2,
      QCopyGlassDimens.mobileComposerBottom - bodyAboveRest,
    );
  }

  @override
  ConsumerState<AssistantInputBar> createState() => _AssistantInputBarState();
}

class _AssistantInputBarState extends ConsumerState<AssistantInputBar>
    with WidgetsBindingObserver {
  final TextEditingController _controller = TextEditingController();

  /// The draft sequence already consumed, so one fill is applied once.
  int _handledDraftSequence = 0;

  /// The draft text currently filled (drives the subtle hint visibility:
  /// the hint shows while the field still holds exactly the draft).
  String? _draftText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  /// The keyboard came or went: rebuild so [build] reads the fresh insets.
  ///
  /// The keyboard check reads the FlutterView, and `View.of(context)` never
  /// notifies its dependents for an inset change (same view instance), while
  /// the Scaffold strips the bottom `viewInsets` from the body's MediaQuery
  /// — so nothing else in this subtree rebuilds the bar when the keyboard
  /// opens. Without this the bar kept its pre-keyboard spacing forever.
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  // -- Draft fill (resume instant-read → composer, never auto-send) ----------

  void _consumeDraft(ComposerDraft? draft) {
    if (draft == null) return;
    if (draft.sequence == _handledDraftSequence) return;
    _handledDraftSequence = draft.sequence;
    // The draft never clobbers an in-progress composition.
    if (_controller.text.isNotEmpty) return;
    setState(() {
      _controller.text = draft.text;
      _controller.selection =
          TextSelection.collapsed(offset: draft.text.length);
      _draftText = draft.text;
    });
  }

  // -- Send-entry sheet (phone branch) ----------------------------------------

  Future<void> _openAttachSheet() {
    final l10n = AppLocalizations.of(context)!;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              key: const Key('assistant_sheet_send_file'),
              leading: const Icon(Icons.attach_file),
              title: Text(l10n.sheetSendFile),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pickFiles();
              },
            ),
            ListTile(
              key: const Key('assistant_sheet_send_image'),
              leading: const Icon(Icons.image_outlined),
              title: Text(l10n.sheetSendImage),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pickImages();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickFiles() async {
    final files = await ref.read(filePickerProvider).pickMultiple();
    if (files.isEmpty || !mounted) return;
    // Pick == send: no second confirm step.
    widget.onSendFiles(files);
  }

  Future<void> _pickImages() async {
    final images = await ref.read(filePickerProvider).pickImages();
    if (images.isEmpty || !mounted) return;
    widget.onSendImages([
      for (final image in images)
        if (image.bytes != null) image,
    ]);
  }

  // -- Unified pick → send (upload-bar branch) --------------------------------

  bool _isImagePick(PickedFile file) {
    final extension = file.name != null
        ? file.name!.split('.').last.toLowerCase()
        : file.path.split('.').last.toLowerCase();
    return _kImageExtensions.contains(extension);
  }

  /// The 「文件」 button: one system multi-pick, split by byte type —
  /// image-extension picks are loaded (the image send path rides bytes,
  /// same as the phone branch's 发送图片 entry) and everything else streams
  /// by path so large files never land in the Dart heap.
  Future<void> _pickAndSend() async {
    final picks = await ref.read(filePickerProvider).pickMultiple();
    if (picks.isEmpty || !mounted) return;

    final images = <PickedFile>[];
    final files = <PickedFile>[];
    for (final pick in picks) {
      if (_isImagePick(pick)) {
        try {
          final bytes = await File(pick.path).readAsBytes();
          images.add(
            PickedFile(
              path: pick.path,
              name: pick.name,
              size: bytes.length,
              bytes: bytes,
            ),
          );
        } on Object {
          // Unreadable pick → fall back to the streamed file path rather
          // than silently dropping the user's selection.
          files.add(pick);
        }
      } else {
        files.add(pick);
      }
    }
    if (!mounted) return;
    if (images.isNotEmpty) widget.onSendImages(images);
    if (files.isNotEmpty) widget.onSendFiles(files);
  }

  // -- Submit -------------------------------------------------------------------

  bool get _hasSomethingToSend => _controller.text.isNotEmpty;

  void _submit() {
    if (!_hasSomethingToSend) return;
    final text = _controller.text;
    widget.onSend(text);
    setState(() {
      _controller.clear();
      _draftText = null;
    });
  }

  // -- Build --------------------------------------------------------------------

  /// The subtle draft hint: visible only while the field still holds
  /// exactly the instant-read draft (shared by both branches).
  Widget _draftHint(BuildContext context, AppLocalizations l10n) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final showing = _draftText != null &&
            _draftText == _controller.text &&
            _controller.text.isNotEmpty;
        if (!showing) return const SizedBox.shrink();
        return Padding(
          key: const Key('assistant_draft_hint'),
          padding: const EdgeInsets.only(
            left: QCopySpacing.space2,
            top: QCopySpacing.space1,
          ),
          child: Row(
            children: [
              Icon(
                Icons.content_paste,
                size: QCopyTypographyCompact.caption,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              SizedBox(width: QCopySpacing.space1),
              Expanded(
                child: Text(
                  l10n.assistantClipboardDraftHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: QCopyTypographyCompact.caption,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The pre-scheme-E phone composer (AC5, restored verbatim): text field +
  /// "+" send-entry menu + send.
  Widget _phoneComposerRow(
    BuildContext context,
    AppLocalizations l10n,
    bool offline,
  ) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('assistant_input_field'),
            controller: _controller,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: QCopyTypographyCompact.bodyMd),
            decoration: InputDecoration(
              hintText: l10n.inputHint,
              isDense: true,
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(QCopyRadius.sm)),
              ),
            ),
          ),
        ),
        const SizedBox(width: QCopySpacing.space2),
        // PRD §5: explicit labelled buttons (icon-only affordances).
        // "+" opens the send-entry sheet (发送文件 / 发送图片) — it
        // replaces the old single-purpose 📎 attach button.
        Semantics(
          button: true,
          label: l10n.inputAttachMenuTooltip,
          child: IconButton(
            key: const Key('assistant_attach_menu'),
            tooltip: l10n.inputAttachMenuTooltip,
            icon: const Icon(Icons.add),
            onPressed: _openAttachSheet,
          ),
        ),
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => Semantics(
            button: true,
            label: offline ? l10n.inputSendQueued : l10n.inputSend,
            child: IconButton(
              tooltip: offline ? l10n.inputSendQueued : l10n.inputSend,
              icon: const Icon(Icons.send),
              onPressed: _hasSomethingToSend ? _submit : null,
            ),
          ),
        ),
      ],
    );
  }

  /// The persistent upload bar (P0-7, desktop / tablet), 液态玻璃 B restyle:
  /// the B-final composer capsule — a 56px glass bar (radius 28) holding
  /// [round "+" picker][transparent field][status dot][brand send circle]
  /// (kit `.composer.desk`). The mobile shell reuses it with the mob dims
  /// (height 52, radius 26) and the phone send-entry sheet on "+".
  /// The input keys / semantics labels are the same contract as before; only
  /// the chrome is glass.
  Widget _uploadBarRow(
    BuildContext context,
    AppLocalizations l10n,
    bool offline, {
    double? height,
    double? radius,
    VoidCallback? onPlus,
    bool showStatusDot = true,
  }) {
    final composerHeight = height ?? QCopyGlassDimens.composerHeight;
    final composerRadius = radius ?? QCopyGlassDimens.composerRadius;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final round = QCopyGlassDimens.composerRoundButton;

    Widget roundGhost({
      required String tooltip,
      required String testKey,
      required VoidCallback? onTap,
      required IconData icon,
    }) {
      return Semantics(
        button: true,
        label: tooltip,
        // kit `.ibtn.round`: `--wash2` fill + a 1px `--hair` inset ring. The
        // ring is a real border, not a boxShadow — on this Flutter fork a
        // shadow on a filled box paints INTO the box. The contract key stays
        // on the Material (tests cast it and read its InkWell > SizedBox).
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              width: 1,
              color: isLight
                  ? QCopyGlassColors.hairLight
                  : QCopyGlassColors.hairDark,
            ),
          ),
          child: Material(
            key: Key(testKey),
            color: isLight
                ? QCopyGlassColors.wash2Light
                : QCopyGlassColors.wash2Dark,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              hoverColor: isLight
                  ? QCopyGlassColors.hoverLight
                  : QCopyGlassColors.hoverDark,
              onTap: onTap,
              child: SizedBox(
                width: round - 2,
                height: round - 2,
                child: Icon(icon, size: 18, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      );
    }

    return GlassBar(
      radius: composerRadius,
      child: SizedBox(
        height: composerHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
          child: Row(
            children: [
              roundGhost(
                tooltip: onPlus != null
                    ? l10n.inputAttachMenuTooltip
                    : l10n.uploadBarFile,
                testKey: 'assistant_upload_file_button',
                onTap: onPlus ?? _pickAndSend,
                icon: Icons.add,
              ),
              // kit `.composer{gap:6px}`.
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('assistant_input_field'),
                  controller: _controller,
                  onSubmitted: (_) => _submit(),
                  // kit `.cfield{font-size:14px}`.
                  style: TextStyle(
                    fontSize: QCopyGlassDimens.composerFieldFontSize,
                    color: scheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    // The phone composer carries the keyboard-oriented hint
                    // (no "Enter uploads" — there is no Enter key there).
                    hintText:
                        onPlus != null ? l10n.inputHint : l10n.uploadBarHint,
                    // kit `.cfield{color:var(--tx3)}`.
                    hintStyle: TextStyle(
                      fontSize: QCopyGlassDimens.composerFieldFontSize,
                      color: isLight
                          ? QCopyColors.fgTertiaryLight
                          : QCopyColors.fgTertiaryDark,
                    ),
                    isDense: true,
                    // 液态玻璃 B (kit `.cfield{padding:0 8px}`, borderless
                    // and transparent): every border slot must be nulled
                    // EXPLICITLY — the theme's OutlineInputBorder wins over
                    // a bare `border: none`, which drew a hairline box
                    // inside the capsule.
                    filled: false,
                    fillColor: Colors.transparent,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: QCopySpacing.space2,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // kit `.composer.mob` has no `.cstat` — on the phone the live
              // status already sits in the top hub pill.
              if (showStatusDot) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: offline
                          ? QCopyTheme.statusColor(
                              ConnectionStatusColor.offline, theme.brightness)
                          : QCopyTheme.statusColor(
                              ConnectionStatusColor.online, theme.brightness),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => Semantics(
                  button: true,
                  label: offline ? l10n.inputSendQueued : l10n.uploadBarAction,
                  child: Material(
                    key: const Key('assistant_upload_button'),
                    color: scheme.primary,
                    shape: const CircleBorder(),
                    elevation: 0,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _hasSomethingToSend ? _submit : null,
                      child: SizedBox(
                        width: round,
                        height: round,
                        child: Icon(
                          Icons.arrow_upward,
                          size: 18,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // Resume instant-read → draft fill (see [_consumeDraft]).
    ref.listen<ComposerDraft?>(composerDraftProvider, (_, next) {
      _consumeDraft(next);
    });

    // valueOrNull, not .value: while the session-config seam is not loaded
    // (unpaired / bootstrap pending) the derived provider degrades to
    // AsyncError by convention, and the composer must render as offline —
    // not throw (US-T11 progressive degradation).
    final connection =
        ref.watch(liveConnectionStatusProvider).valueOrNull?.state ??
            ConnectionState.offline;
    final offline = connection != ConnectionState.online;

    // AC5 width branch — the same sub-480 rule the shell uses:
    // [kQCopyShellNarrowBreakpoint] below it renders the bare mobile layout
    // (shell `none`, host-independent), so the composer keeps the
    // pre-2026-10 phone interaction there; at ≥480 (desktop windows and
    // tablet-and-up touch hosts) the P0-7 persistent upload bar stands. No
    // Platform.isX hard checks — pure width, like [resolveShellMode].
    // FR-3 (2026-12): the mobile glass shell overrides the width rule — a
    // phone host at ANY width gets the glass composer capsule
    // (kit `.composer.mob`: left / right 12, bottom 86, height 52, radius
    // 26), "+" keeps the phone send-entry sheet.
    final mobileShell =
        QCopyShellScope.modeOf(context) == QCopyShellMode.mobile;
    final phoneComposer =
        MediaQuery.sizeOf(context).width < kQCopyShellNarrowBreakpoint;

    // kit `.composer.mob{bottom:86px}` = 12 + 58 (tab bar) + 16 clearance.
    // The shell already reserves the gesture-nav inset and the body rides
    // the keyboard resize, so with the IME up the tab bar is covered and the
    // capsule hugs the keyboard instead. The keyboard is read off the
    // FlutterView, NOT MediaQuery: the Scaffold strips the bottom viewInsets
    // from its body before they reach this widget.
    //
    // The value is only fresh because this state rebuilds on every metrics
    // change (see [didChangeMetrics]): `View.of(context)` does not notify
    // its dependents when only the insets change — the view instance is the
    // same — so a build-only read would keep the "no keyboard" spacing from
    // the last build and float the capsule above the open keyboard
    // (2026-12-19 手机截图: 116dp of aurora between the two).
    final view = View.of(context);
    final mobileBottom = widget.bottomInset ??
        AssistantInputBar.mobileBottomInsetFor(
          imeInset: view.viewInsets.bottom / view.devicePixelRatio,
          navInset: view.viewPadding.bottom / view.devicePixelRatio,
        );

    return SafeArea(
      top: false,
      // The shell owns the bottom spacing on the mobile band (it strips the
      // nav-bar inset from the subtree) — a nested inset would double it.
      bottom: !mobileShell,
      child: Padding(
        // 液态玻璃 B (vB sheet fix): the composer capsule hugs the pane's
        // left/right/bottom edges with the 12px inset (the float shell's
        // 88px dock offset does not apply inside the sheet).
        padding: EdgeInsets.fromLTRB(
          mobileShell
              ? QCopyGlassDimens.mobileComposerInset
              : phoneComposer
                  ? QCopySpacing.space3
                  : QCopyGlassDimens.composerInset,
          0,
          mobileShell
              ? QCopyGlassDimens.mobileComposerInset
              : phoneComposer
                  ? QCopySpacing.space3
                  : QCopyGlassDimens.composerInset,
          mobileShell
              ? mobileBottom
              : phoneComposer
                  ? QCopySpacing.space4
                  : QCopyGlassDimens.composerInset,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _draftHint(context, l10n),
            if (mobileShell)
              _uploadBarRow(
                context,
                l10n,
                offline,
                height: QCopyGlassDimens.mobileComposerHeight,
                radius: QCopyGlassDimens.mobileComposerRadius,
                onPlus: _openAttachSheet,
                showStatusDot: false,
              )
            else if (phoneComposer)
              _phoneComposerRow(context, l10n, offline)
            else
              _uploadBarRow(context, l10n, offline),
          ],
        ),
      ),
    );
  }
}
