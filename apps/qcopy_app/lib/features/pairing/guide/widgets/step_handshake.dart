// T-22 (UI §6.1 step-3/3x): handshake in-flight, success, and failure.
//
// The handshake screen names the endpoint being connected and shows one
// indeterminate bar — no invented sub-stages. Success reports what was stored
// in a copyable summary card; failure states the cause plus the machine error
// code for support. All CTAs (Done / retry) live in the window action bar, and
// every entrance animation is skipped under reduced motion.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Leaves the guide after a successful pair.
///
/// Branches on the resident-chain state (2026-11-28 fix for 「配对成功仍显示
/// 未连接·离线」):
///  * never activated (first pairing) → re-enter the startup gate REGARDLESS
///    of whether the guide can pop — the gate is the only path that runs the
///    full [StartupApplier.apply] and routes to the assistant. The old
///    `canPop()` shortcut silently skipped activation, and a first run can
///    pop too (field log: pairing succeeded, session never started).
///  * already live (re-pair from settings / tray / status dot / revoked) →
///    re-arm the session over the fresh trust material, then pop back to
///    where the user came from.
Future<void> finishPairingRun(BuildContext context, WidgetRef ref) async {
  final navigator = Navigator.of(context);
  if (!ref.read(startupActivatedProvider)) {
    logPipeline(
        'pairing.guide', 'done → re-entering startup gate (chain not live)');
    ref.invalidate(needsPairingProvider);
    ref.invalidate(startupBootstrapProvider);
    // The fresh read must land BEFORE the gate mounts: invalidation disposes the
    // provider at the end of the frame, so a same-frame push hands the gate the
    // boot-time "unpaired" snapshot and it bounces straight back to the guide.
    bool needsPairing;
    try {
      needsPairing = await ref.read(needsPairingProvider.future);
    } catch (e, st) {
      // Host seams unavailable (broken store): the conservative answer routes
      // back to the guide rather than stranding the user on a dead success
      // screen pretending the app is paired.
      logPipelineError('pairing.guide', e, st);
      needsPairing = true;
    }
    logPipeline(
        'pairing.guide', 'post-pairing gate read: needsPairing=$needsPairing');
    if (!context.mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(Routes.boot, (route) => false);
    return;
  }
  logPipeline('pairing.guide', 'done → re-arming live session chain');
  try {
    await ref.read(startupApplierProvider).rearmAfterPairing();
  } catch (e, st) {
    // Re-arm must never block leaving the wizard — the swap stages log their
    // own failures; this only guards the call itself.
    logPipelineError('pairing.guide', e, st);
  }
  if (!context.mounted) return;
  if (navigator.canPop()) navigator.pop();
}

/// Step 3/3x: handshake / success / failure composite view.
class StepHandshakeResult extends ConsumerWidget {
  /// Creates the handshake/result view.
  const StepHandshakeResult({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pairingGuideNotifierProvider);

    final Widget child;
    switch (state.step) {
      case PairingStep.handshake:
        child = _HandshakingView(state: state);
      case PairingStep.success:
        child = _SuccessView(state: state);
      case PairingStep.failure:
        child = _FailureView(state: state);
      default:
        return const SizedBox.shrink();
    }

    // Centred column with a capped measure so result text stays readable on a
    // maximised desktop window.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: child,
        ),
      ),
    );
  }
}

/// Scale + fade entrance for the result glyphs.
class _PopIn extends StatelessWidget {
  const _PopIn({
    required this.color,
    required this.icon,
    required this.animate,
  });

  final Color color;
  final IconData icon;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final glyph = Container(
      width: QCopyGuideDimens.resultGlyphSize,
      height: QCopyGuideDimens.resultGlyphSize,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 44, color: color),
    );
    if (!animate) return glyph;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: QCopyMotion.slow,
      curve: QCopyMotion.standard,
      builder: (context, value, child) {
        return Opacity(
          opacity: ((value - 0.6) / 0.4).clamp(0.0, 1.0),
          child: Transform.scale(scale: value, child: child),
        );
      },
      child: glyph,
    );
  }
}

class _HandshakingView extends StatelessWidget {
  const _HandshakingView({required this.state});

  final PairingGuideState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: 44,
            height: 44,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(height: QCopySpacing.space5),
        Text(
          l10n.pairingGuideHandshaking,
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: QCopySpacing.space2),
        Text(
          l10n.pairingGuideSpake2Status,
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: QCopySpacing.space5),
        GuidePanel(
          tone: QCopyTone.brand,
          leading: Icon(Icons.dns, size: 18, color: theme.colorScheme.primary),
          title: l10n.pairingGuideHubAddressLabel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                state.hostPort,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: QCopyTypography.monoFontFamily,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: QCopySpacing.space3),
              if (!reduceMotion)
                const ClipRRect(
                  borderRadius:
                      BorderRadius.all(Radius.circular(QCopyRadius.pill)),
                  child: LinearProgressIndicator(minHeight: 3),
                )
              else
                const SizedBox(height: 3),
            ],
          ),
        ),
        const SizedBox(height: QCopySpacing.space4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline,
                size: 14, color: theme.colorScheme.primary),
            const SizedBox(width: QCopySpacing.space2),
            Flexible(
              child: Text(
                l10n.pairingGuideDoNotClose,
                style: theme.textTheme.labelSmall,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.state});

  final PairingGuideState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final successColor =
        isLight ? QCopyColors.successLight : QCopyColors.successDark;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    final deviceId = state.result?.deviceId ?? '';
    final fingerprint = (state.result?.serverFingerprint ?? '')
        .replaceAll(':', '')
        .replaceAll(' ', '');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: _PopIn(
            color: successColor,
            icon: Icons.check_circle_outline,
            animate: !reduceMotion,
          ),
        ),
        const SizedBox(height: QCopySpacing.space5),
        Text(
          l10n.pairingGuideSuccess,
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: QCopySpacing.space2),
        Text(
          l10n.pairingGuideFingerprintSaved,
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: QCopySpacing.space5),
        GuidePanel(
          tone: QCopyTone.success,
          leading: Icon(Icons.link, size: 18, color: successColor),
          title: l10n.pairingGuidePairedHubTitle,
          child: Column(
            children: [
              _SummaryRow(
                label: l10n.pairingGuideHubAddressLabel,
                value: state.hostPort,
                copyValue: state.hostPort,
              ),
              const SizedBox(height: QCopySpacing.space2),
              _SummaryRow(
                label: l10n.pairingGuideDeviceIdFieldLabel,
                value: deviceId,
                copyValue: deviceId,
              ),
              const SizedBox(height: QCopySpacing.space2),
              _SummaryRow(
                label: l10n.pairingGuideFingerprintLabel,
                value: _shorten(fingerprint),
                copyValue: fingerprint,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _shorten(String value) {
    if (value.length <= 16) return value;
    return '${value.substring(0, 16)}…';
  }
}

/// Label / monospace value row with an optional copy action.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.copyValue,
  });

  final String label;
  final String value;
  final String? copyValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: theme.textTheme.labelSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: QCopySpacing.space3),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: theme.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (copyValue != null && copyValue!.isNotEmpty)
          _CopyButton(value: copyValue!, tooltip: l10n.pairingGuideCopyAddress),
      ],
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({required this.value, required this.tooltip});

  final String value;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return IconButton(
      icon: const Icon(Icons.copy, size: 15),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: () {
        Clipboard.setData(ClipboardData(text: value));
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l10n.pairingGuideCopiedToast),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
            ),
          );
      },
    );
  }
}

class _FailureView extends StatelessWidget {
  const _FailureView({required this.state});

  final PairingGuideState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final dangerColor =
        isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: _PopIn(
            color: dangerColor,
            icon: Icons.error_outline,
            animate: !reduceMotion,
          ),
        ),
        const SizedBox(height: QCopySpacing.space5),
        Text(
          l10n.pairingGuideFailed,
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: QCopySpacing.space2),
        Text(
          _failureMessage(state, l10n),
          style: theme.textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: QCopySpacing.space5),
        GuidePanel(
          tone: QCopyTone.danger,
          dense: true,
          child: Row(
            children: [
              Text(
                l10n.pairingGuideErrorCodeLabel,
                style: theme.textTheme.labelSmall,
              ),
              const SizedBox(width: QCopySpacing.space2),
              Expanded(
                child: SelectableText(
                  state.failureCode?.name ?? 'unknown',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: QCopyTypography.monoFontFamily,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              if (state.failureReason != null)
                _CopyButton(
                  value: state.failureReason!,
                  tooltip: l10n.pairingGuideErrorCodeLabel,
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _failureMessage(PairingGuideState s, AppLocalizations l10n) {
    switch (s.failureCode) {
      case PairingFailureCode.invalidCode:
        return l10n.pairingGuideFailSpake2;
      case PairingFailureCode.used:
      case PairingFailureCode.expired:
        return l10n.pairingGuideFailUsed;
      case PairingFailureCode.blocked:
        return l10n.pairingGuideFailBlocked(s.blockedMinutes ?? 5);
      case PairingFailureCode.revoked:
        // The hub redeemed the code but refused the post-pair AUTH start:
        // this pubkey's device row is revoked there. Explain the WHY (the
        // same identity can never re-pair) and route to the identity reset.
        return l10n.pairingGuideFailRevoked;
      case PairingFailureCode.unknown:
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
