/// Chat composer (2026-10 assistant chat redesign): pinned at the bottom,
/// text field + "+" send-entry menu + send. "+" opens a modal bottom sheet
/// (发送文件 / 发送图片) and the pick that follows SENDS IMMEDIATELY — a
/// picked attachment is already a decision, so there is no second send step
/// (its progress rides the A4 sending section above).
///
/// The resume instant-read fills the text field as a DRAFT (never
/// auto-sends): a fresh clipboard text arrives through
/// [composerDraftProvider] and, when the composer is empty, is typed into
/// the field with the subtle `assistantClipboardDraftHint` above it.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show ConnectionState;

/// The chat composer pinned above the bottom inset.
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

  /// Sends the image bytes straight after the image pick (发送图片 flow).
  final ValueChanged<List<PickedFile>> onSendImages;

  /// Sends the files straight after the file pick (发送文件 flow).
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

  // -- Send-entry sheet --------------------------------------------------------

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

    return SafeArea(
      top: false,
      child: Padding(
        // Bottom breathing room: on desktop the SafeArea inset is 0, so the
        // composer would otherwise sit flush against the window edge.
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
            // Subtle draft hint: visible only while the field still holds
            // exactly the instant-read draft.
            ListenableBuilder(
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
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('assistant_input_field'),
                    controller: _controller,
                    onSubmitted: (_) => _submit(),
                    style: const TextStyle(
                        fontSize: QCopyTypographyCompact.bodyMd),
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
            ),
          ],
        ),
      ),
    );
  }
}
