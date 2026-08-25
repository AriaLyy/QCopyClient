/// T-31 bottom input bar (UI design §3): text field + 📎 multi-select
/// attach + send. The send affordance reflects the connection state
/// (direct send vs queue-while-offline).
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show ConnectionState;

/// The composer pinned above the bottom inset.
class AssistantInputBar extends ConsumerStatefulWidget {
  /// Creates the bar.
  const AssistantInputBar({
    required this.onSend,
    required this.onAttach,
    super.key,
  });

  /// Sends the composed text (non-empty).
  final ValueChanged<String> onSend;

  /// Opens the system multi-select file picker.
  final VoidCallback onAttach;

  @override
  ConsumerState<AssistantInputBar> createState() => _AssistantInputBarState();
}

class _AssistantInputBarState extends ConsumerState<AssistantInputBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text;
    if (text.isEmpty) return;
    widget.onSend(text);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final connection = ref.watch(liveConnectionStatusProvider).value?.state ??
        ConnectionState.offline;
    final offline = connection != ConnectionState.online;

    return SafeArea(
      top: false,
      child: SizedBox(
        height: QCopyMobileDimens.bottomBarHeight,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('assistant_input_field'),
                  controller: _controller,
                  onSubmitted: (_) => _submit(),
                  style: const TextStyle(
                      fontSize: QCopyTypographyMobile.bodyMd),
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
              IconButton(
                tooltip: l10n.inputAttachTooltip,
                icon: const Icon(Icons.attach_file),
                onPressed: widget.onAttach,
              ),
              ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => IconButton(
                  tooltip: offline ? l10n.inputSendQueued : l10n.inputSend,
                  icon: const Icon(Icons.send),
                  onPressed:
                      _controller.text.isEmpty ? null : _submit,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
