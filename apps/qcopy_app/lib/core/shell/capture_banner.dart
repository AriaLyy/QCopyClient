/// Cross-page oversized-capture banner (2026-12 size-limit iteration, T-7).
///
/// A lightweight card in the window's top-right corner that appears when a
/// file copy is queued for confirmation while the user is NOT on the queue
/// page (E11: the queue page never shows it — the rows ARE the reminder).
/// Body = file name + size; actions = 前往确认 (push the queue route) and
/// 稍后 (dismiss). Controlled by `captureBannerEnabledProvider` (A-8):
/// disabled → the layer renders nothing at all.
///
/// Mounted as a Stack sibling of the rail+Navigator in `shell_scaffold.dart`
/// (same family as the image-viewer overlay): zero-size when hidden, never
/// part of page layout.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// How long the banner stays before auto-dismissing.
const Duration _bannerAutoHide = Duration(seconds: 6);

/// The always-mounted banner layer (renders zero-size while hidden).
class CaptureBannerLayer extends ConsumerStatefulWidget {
  /// Creates the layer.
  ///
  /// [topRouteName] is the same live route reader the rail uses (E11 needs
  /// the topmost route); [navigatorKey] drives the 前往确认 push.
  const CaptureBannerLayer({
    required this.topRouteName,
    required this.navigatorKey,
    super.key,
  });

  final String? Function() topRouteName;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  ConsumerState<CaptureBannerLayer> createState() => _CaptureBannerLayerState();
}

class _CaptureBannerLayerState extends ConsumerState<CaptureBannerLayer> {
  StreamSubscription<QueuedTransfer>? _sub;
  QueuedTransfer? _pending;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(transferQueueControllerProvider);
    _sub = controller.captureEvents.listen(_onCapture);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _onCapture(QueuedTransfer transfer) {
    // A-8: the switch off → no banner, ever.
    if (!ref.read(captureBannerEnabledProvider)) return;
    // E11: on the queue page the rows themselves are the reminder.
    if (widget.topRouteName() == Routes.transferQueue) return;
    setState(() => _pending = transfer);
    _hideTimer?.cancel();
    _hideTimer = Timer(_bannerAutoHide, () {
      if (mounted) setState(() => _pending = null);
    });
  }

  void _dismiss() {
    _hideTimer?.cancel();
    if (mounted) setState(() => _pending = null);
  }

  void _goToQueue() {
    _dismiss();
    widget.navigatorKey.currentState?.pushNamed(Routes.transferQueue);
  }

  @override
  Widget build(BuildContext context) {
    final transfer = _pending;
    if (transfer == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final warn = qcopyToneColor(QCopyTone.warning, theme.brightness);
    final sizeMb = (transfer.sizeBytes / (1024 * 1024)).toStringAsFixed(1);

    return Positioned(
      top: QCopySpacing.space3,
      right: QCopySpacing.space4,
      width: 390,
      child: Material(
        key: const Key('capture_banner'),
        color: isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.md),
          side: BorderSide(
            // warnBorder — the mockup's amber outline (warning tone at low
            // emphasis; the 4px leading bar carries the strong amber).
            color: warn.withValues(alpha: 0.55),
          ),
        ),
        child: IntrinsicHeight(
          // IntrinsicHeight: the Positioned gives unbounded height; stretch
          // alone would force an infinite constraint on the 4px bar.
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 4px leading warning bar (方案 A mockup).
              Container(width: 4, color: warn),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: QCopySpacing.space3,
                    vertical: QCopySpacing.space2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.queueBannerBody(transfer.name, '$sizeMb MB'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium,
                      ),
                      const SizedBox(height: QCopySpacing.space1),
                      Row(
                        children: [
                          TextButton(
                            key: const Key('capture_banner_go'),
                            onPressed: _goToQueue,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: QCopySpacing.space2,
                              ),
                              foregroundColor: scheme.primary,
                            ),
                            child: Text(l10n.queueBannerGoToConfirm),
                          ),
                          const SizedBox(width: QCopySpacing.space1),
                          TextButton(
                            key: const Key('capture_banner_later'),
                            onPressed: _dismiss,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: QCopySpacing.space2,
                              ),
                              foregroundColor: scheme.onSurfaceVariant,
                            ),
                            child: Text(l10n.queueBannerLater),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
