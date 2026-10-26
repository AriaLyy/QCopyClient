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

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show filePickerProvider;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show ConnectionState;

/// Extensions that route a unified pick to the image-bytes send path.
const Set<String> _kImageExtensions = {
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'heif',
};

/// The chat composer pinned above the bottom inset (phone composer on a
/// phone, the persistent upload bar on desktop / tablet).
class AssistantInputBar extends ConsumerStatefulWidget {
  /// Creates the composer.
  const AssistantInputBar({
    required this.onSend,
    required this.onSendImages,
    required this.onSendFiles,
    super.key,
  });

  /// Sends the composed text (non-empty).
  final ValueChanged<String> onSend;

  /// Sends the image bytes straight after the image pick (发送图片 flow and
  /// image-extension picks of the unified upload bar).
  final ValueChanged<List<PickedFile>> onSendImages;

  /// Sends the picked files straight after the pick (发送文件 flow).
  final ValueChanged<List<PickedFile>> onSendFiles;

  @override
  ConsumerState<AssistantInputBar> createState() => _AssistantInputBarState();
}

class _AssistantInputBarState extends ConsumerState<AssistantInputBar> {
  final TextEditingController _controller = TextEditingController();

  /// The draft sequence already consumed, so one fill is applied once.
  int _handledDraftSequence = 0;

  /// The draft text currently filled (drives the subtle hint visibility:
  /// the hint shows while the field still holds exactly the draft).
  String? _draftText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
            style:
                const TextStyle(fontSize: QCopyTypographyCompact.bodyMd),
            decoration: InputDecoration(
              hintText: l10n.inputHint,
              isDense: true,
              border: const OutlineInputBorder(
                borderRadius:
                    BorderRadius.all(Radius.circular(QCopyRadius.sm)),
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

  /// The persistent upload bar (P0-7, desktop / tablet): text field + the
  /// 「文件」"+" picker + the「上传」primary button (2026-11 user-report fix:
  /// the picker moved to the RIGHT of the input — [输入域][+][上传] — and
  /// re-iconed as "+"; its a11y key/tooltip are unchanged).
  Widget _uploadBarRow(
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
            style:
                const TextStyle(fontSize: QCopyTypographyCompact.bodyMd),
            decoration: InputDecoration(
              hintText: l10n.uploadBarHint,
              isDense: true,
              border: const OutlineInputBorder(
                borderRadius:
                    BorderRadius.all(Radius.circular(QCopyRadius.sm)),
              ),
            ),
          ),
        ),
        const SizedBox(width: QCopySpacing.space2),
        // 常驻「文件」picker (P0-7): the desktop/tablet attach entry, now on
        // the right of the input (left of 上传) with the "+" glyph. The key
        // and the label (l10n.uploadBarFile) are the a11y contract — kept.
        // PRD §5: explicit labelled buttons (icon-only affordances) — the
        // explicit Semantics label mirrors the phone branch's "+" entry.
        Semantics(
          button: true,
          label: l10n.uploadBarFile,
          child: IconButton(
            key: const Key('assistant_upload_file_button'),
            tooltip: l10n.uploadBarFile,
            icon: const Icon(Icons.add),
            onPressed: _pickAndSend,
          ),
        ),
        const SizedBox(width: QCopySpacing.space2),
        // Primary「上传」button: text uploads to the hub; offline it
        // queues (the label follows the connection state). The visible
        // label IS the semantics label (no wrapper — a duplicated label
        // would announce twice).
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => FilledButton(
            key: const Key('assistant_upload_button'),
            onPressed: _hasSomethingToSend ? _submit : null,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(
              offline ? l10n.inputSendQueued : l10n.uploadBarAction,
            ),
          ),
        ),
      ],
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
    final phoneComposer =
        MediaQuery.sizeOf(context).width < kQCopyShellNarrowBreakpoint;

    return SafeArea(
      top: false,
      child: Padding(
        // Bottom breathing room: on desktop the SafeArea inset is 0, so the
        // bar would otherwise sit flush against the window edge.
        padding: const EdgeInsets.fromLTRB(
          QCopySpacing.space3,
          0,
          QCopySpacing.space3,
          QCopySpacing.space4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _draftHint(context, l10n),
            if (phoneComposer)
              _phoneComposerRow(context, l10n, offline)
            else
              _uploadBarRow(context, l10n, offline),
          ],
        ),
      ),
    );
  }
}
