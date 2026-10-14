// T-22 (UI §6.1 step-4/5/4x): handshake in-flight, success, and failure.
//
// Displays a large spinner during the SPAKE2 handshake, a success checkmark
// on completion, or a failure X with error-code-specific messaging.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Step 4/5/4x: handshake / success / failure composite view.
class StepHandshakeResult extends ConsumerWidget {
  /// Creates the handshake/result view.
  const StepHandshakeResult({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pairingGuideNotifierProvider);

    switch (state.step) {
      case PairingStep.handshake:
        return _HandshakingView(state: state);
      case PairingStep.success:
        return _SuccessView(state: state);
      case PairingStep.failure:
        return _FailureView(state: state);
      default:
        return const SizedBox.shrink();
    }
  }
}

class _HandshakingView extends StatelessWidget {
  const _HandshakingView({required this.state});
  final PairingGuideState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                strokeWidth: 4,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: QCopySpacing.space6),
            Text(l10n.pairingGuideHandshaking,
                style: theme.textTheme.titleMedium),
            const SizedBox(height: QCopySpacing.space2),
            Text(l10n.pairingGuideSpake2Status,
                style: theme.textTheme.bodySmall),
            const SizedBox(height: QCopySpacing.space1),
            Text(l10n.pairingGuideDoNotClose,
                style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _SuccessView extends ConsumerWidget {
  const _SuccessView({required this.state});
  final PairingGuideState state;

  /// Leaves the guide after a successful pair.
  ///
  /// Pushed from the tray it is an ordinary route → pop. On first run the
  /// startup gate *replaced* the root with the guide, so there is nothing to
  /// pop; re-enter the gate instead — with the trust material just persisted
  /// it runs the bootstrap and activates the resident session chain.
  void _finish(BuildContext context, WidgetRef ref) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    logPipeline(
        'pairing.guide', 'done → re-entering startup gate (first-run root)');
    ref.invalidate(needsPairingProvider);
    ref.invalidate(startupBootstrapProvider);
    navigator.pushNamedAndRemoveUntil(Routes.boot, (route) => false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final successColor =
        isLight ? QCopyColors.successLight : QCopyColors.successDark;

    final deviceId = state.result?.deviceId ?? '';
    final deviceIdShort = deviceId.length > 12
        ? '${deviceId.substring(0, 12)}…'
        : deviceId;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Success checkmark (spring-like scale-in).
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: QCopyMotion.slow,
              curve: QCopyMotion.easeOut,
              builder: (context, scale, child) {
                return Transform.scale(scale: scale, child: child);
              },
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: successColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check_circle,
                    size: 48, color: successColor),
              ),
            ),
            const SizedBox(height: QCopySpacing.space6),
            Text(l10n.pairingGuideSuccess,
                style: theme.textTheme.headlineSmall),
            const SizedBox(height: QCopySpacing.space3),
            Text(
              l10n.pairingGuideDeviceIdLabel(deviceIdShort),
              style: TextStyle(fontFamily: QCopyTypography.monoFontFamily),
            ),
            const SizedBox(height: QCopySpacing.space2),
            Text(l10n.pairingGuideFingerprintSaved,
                style: theme.textTheme.labelSmall,
                textAlign: TextAlign.center),
            const SizedBox(height: QCopySpacing.space6),
            FilledButton(
              onPressed: () => _finish(context, ref),
              child: Text(l10n.pairingGuideDone),
            ),
          ],
        ),
      ),
    );
  }
}

class _FailureView extends ConsumerWidget {
  const _FailureView({required this.state});
  final PairingGuideState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final dangerColor =
        isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark;
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    final message = _failureMessage(state, l10n);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Failure X icon (scale + fade-in).
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: QCopyMotion.normal,
              curve: QCopyMotion.easeOut,
              builder: (context, value, child) {
                return Transform.scale(
                  scale: 0.8 + 0.2 * value,
                  child: Opacity(opacity: value, child: child),
                );
              },
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: dangerColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.cancel, size: 48, color: dangerColor),
              ),
            ),
            const SizedBox(height: QCopySpacing.space6),
            Text(l10n.pairingGuideFailed,
                style: theme.textTheme.headlineSmall),
            const SizedBox(height: QCopySpacing.space3),
            Text(
              message,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: QCopySpacing.space6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () => notifier.retryFromHostInput(),
                  child: Text(l10n.pairingGuideRetryInput),
                ),
                const SizedBox(width: QCopySpacing.space3),
                FilledButton(
                  onPressed: () => notifier.retryFromDiscovery(),
                  child: Text(l10n.pairingGuideRediscover),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _failureMessage(PairingGuideState s, AppLocalizations l10n) {
    switch (s.failureCode) {
      case PairingErrorCode.spake2Fail:
        return l10n.pairingGuideFailSpake2;
      case PairingErrorCode.sigFail:
        return l10n.pairingGuideFailSig;
      case PairingErrorCode.used:
      case PairingErrorCode.expired:
        return l10n.pairingGuideFailUsed;
      case PairingErrorCode.blocked:
        return l10n.pairingGuideFailBlocked(s.blockedMinutes ?? 5);
      case PairingErrorCode.unknown:
        // Network error — if the reason looks like a socket/timeout, show
        // the network message; otherwise show unknown.
        if (s.failureReason != null &&
            (s.failureReason!.contains('Socket') ||
                s.failureReason!.contains('timeout') ||
                s.failureReason!.contains('timed out') ||
                s.failureReason!.contains('connect failed') ||
                s.failureReason!.contains('closed the connection') ||
                s.failureReason!.contains('Exception'))) {
          return l10n.pairingGuideFailNetwork;
        }
        return l10n.pairingGuideFailUnknown(s.failureReason ?? '');
      case null:
        return l10n.pairingGuideFailNetwork;
    }
  }
}
