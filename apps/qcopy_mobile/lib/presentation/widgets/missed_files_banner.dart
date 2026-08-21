/// A12 degraded-mode missed-files banner (T-34 / PM decision 3 / UI §2.4).
///
/// Rendered at the top of the assistant page the NEXT time the user enters
/// it (never a real-time popup): notification permission denied means file
/// receipts were kept in-app instead of notified. Warning-toned surface,
/// bell-off icon, the kept count, [查看] acknowledging the notice and
/// [去开启] re-requesting the permission.
///
/// Data-driven (Riverpod): the widget only renders
/// [missedFilesBannerProvider]; hiding is state-driven (count == 0 →
/// zero-size), not visibility flag-driven.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/di/broadcast_providers.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/services/mobile_broadcast_service.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// How long a banner action stays locked after firing (flutter-dev 规范:
/// 按钮防抖). The timer is State-owned and canceled on dispose.
@visibleForTesting
const Duration kBannerThrottleWindow = Duration(milliseconds: 500);

/// The in-app fallback surface for file receipts that could not be
/// notified (A12). Hidden while [missedFilesBannerProvider] is empty.
class MissedFilesBanner extends ConsumerStatefulWidget {
  /// Constructs the banner.
  const MissedFilesBanner({super.key});

  @override
  ConsumerState<MissedFilesBanner> createState() => _MissedFilesBannerState();
}

class _MissedFilesBannerState extends ConsumerState<MissedFilesBanner> {
  Timer? _throttleTimer;
  bool _actionAllowed = true;

  @override
  void dispose() {
    _throttleTimer?.cancel();
    super.dispose();
  }

  /// Leading-edge throttle: the first tap fires, further taps inside the
  /// window are dropped (both actions are idempotent, so no trailing call).
  void _runThrottled(VoidCallback action) {
    if (!_actionAllowed) return;
    _actionAllowed = false;
    _throttleTimer?.cancel();
    _throttleTimer = Timer(kBannerThrottleWindow, () => _actionAllowed = true);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(missedFilesBannerProvider);
    if (state.count == 0) return const SizedBox.shrink();

    // Resolved below the early return so tests without the T-27 seam
    // never touch the platform provider.
    final requestPermission = ref.watch(requestNotificationsProvider);

    return Semantics(
      container: true,
      child: _BannerSurface(
        onAcknowledge: () => _runThrottled(() {
          // Viewing keeps the files (they live in the receive outcomes); the
          // banner itself is acknowledged.
          ref.read(missedFilesBannerProvider.notifier).state =
              MissedFilesBannerState.empty;
        }),
        onEnable: () => _runThrottled(() {
          unawaited(requestPermission());
        }),
        count: state.count,
      ),
    );
  }
}

/// The visual banner card — split out so the semantic shell stays readable.
class _BannerSurface extends StatelessWidget {
  const _BannerSurface({
    required this.count,
    required this.onAcknowledge,
    required this.onEnable,
  });

  final int count;
  final VoidCallback onAcknowledge;
  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final warning = theme.brightness == Brightness.dark
        ? QCopyColors.warningDark
        : QCopyColors.warningLight;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space3,
        QCopySpacing.space4,
        0,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space3,
        vertical: QCopySpacing.space2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
        border: Border.all(color: warning),
      ),
      child: Row(
        children: [
          Icon(Icons.notifications_off_outlined, color: warning),
          const SizedBox(width: QCopySpacing.space2),
          Expanded(
            child: Text(
              l10n.bannerMissedFilesTitle(count),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurface),
            ),
          ),
          _BannerAction(label: l10n.bannerMissedFilesView, onTap: onAcknowledge),
          _BannerAction(
              label: l10n.bannerMissedFilesEnable, onTap: onEnable),
        ],
      ),
    );
  }
}

/// Compact 48dp-minimum action button.
class _BannerAction extends StatelessWidget {
  const _BannerAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: Theme.of(context).colorScheme.primary,
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      child: Text(label),
    );
  }
}
