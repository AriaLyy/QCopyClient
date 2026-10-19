/// Foreground light toast for clipboard receipts (T-34 / UI §2.4).
///
/// A text/image BROADCAST that lands while the app is foregrounded flashes
/// a small card in the bottom-right corner for 1.5s (closable). Background
/// receipts never toast — the write itself is silent (BR-T03).
///
/// Data-driven: the host listens to [broadcastToastEventsProvider] and
/// renders per event; the auto-dismiss timer is pure UI concern.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// How long the toast stays on screen (UI §2.4: 1.5s).
@visibleForTesting
const Duration kToastDuration = Duration(milliseconds: 1500);

/// Mounts the toast surface above [child] (MaterialApp.builder level).
class BroadcastToastHost extends ConsumerStatefulWidget {
  /// Constructs the host wrapping the app's content.
  const BroadcastToastHost({super.key, required this.child});

  /// The content below the toast overlay.
  final Widget child;

  @override
  ConsumerState<BroadcastToastHost> createState() => _BroadcastToastHostState();
}

class _BroadcastToastHostState extends ConsumerState<BroadcastToastHost> {
  String? _message;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    ref.listenManual(broadcastToastEventsProvider, (_, next) {
      next.whenData(_show);
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  void _show(BroadcastOutcome outcome) {
    if (!mounted) return;
    // Defense in depth: background receipts never toast even if a future
    // provider change forgets the filter.
    final (label, foreground) = switch (outcome) {
      BroadcastTextWritten(:final foreground) => ('text', foreground),
      BroadcastImageReceived(:final foreground) => ('image', foreground),
      _ => (null, false),
    };
    if (label == null || !foreground) return;

    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _message =
          label == 'text' ? l10n.toastReceivedText : l10n.toastReceivedImage;
    });
    _dismissTimer?.cancel();
    _dismissTimer = Timer(kToastDuration, _hide);
  }

  void _hide() {
    if (!mounted) return;
    _dismissTimer?.cancel();
    _dismissTimer = null;
    setState(() => _message = null);
  }

  @override
  Widget build(BuildContext context) {
    final message = _message;
    return Stack(
      children: [
        widget.child,
        if (message != null)
          Align(
            alignment: Alignment.bottomRight,
            child: _ToastCard(message: message, onDismiss: _hide),
          ),
      ],
    );
  }
}

/// The toast card itself — elevated surface, body-sm copy, close affordance.
class _ToastCard extends StatelessWidget {
  const _ToastCard({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return Semantics(
      liveRegion: true,
      label: message,
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(QCopyRadius.lg),
            color: theme.colorScheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.only(left: QCopySpacing.space3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.content_paste_go_outlined,
                      size: QCopyIconSize.md, color: theme.colorScheme.primary),
                  const SizedBox(width: QCopySpacing.space2),
                  Flexible(
                    child: Text(message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.onSurface)),
                  ),
                  // No Tooltip: this host is mounted at MaterialApp.builder,
                  // above the Navigator, so there is no Overlay ancestor for
                  // one — the tooltip would throw on tap and the resulting
                  // error box blows the row out. The name lives in Semantics.
                  Semantics(
                    button: true,
                    label: l10n.toastDismissTooltip,
                    child: IconButton(
                      icon: const Icon(Icons.close, size: QCopyIconSize.md),
                      onPressed: onDismiss,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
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
