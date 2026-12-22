/// Startup pairing gate for the QCopy mobile shell (AC-T25-2 / AC-T32-6).
///
/// On first launch the app must branch by pairing state: unpaired →
/// /pairing, already paired → /assistant (UI design §2.3.3 entry states).
///
/// [needsPairingProvider] is the single decision seam. Since T-32 it runs
/// the real kernel `PairDeviceUseCase.needsPairing()` (keystore key +
/// persisted fingerprint) extended with the stored device_id (US-T08 AC5);
/// tests override the provider or its backing seams to exercise branches.
///
/// T-37 wiring: a paired device additionally awaits the startup bootstrap
/// ([startupBootstrapProvider]) and applies it ([StartupApplier] — slots +
/// session + broadcast + lifecycle + share entry) in the same post-frame as
/// the redirect, so the assistant lands with the resident chain live. A
/// failed bootstrap degrades: routing still reaches /assistant, nothing
/// activates, and pages keep their placeholder behaviour.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/shell/shell_scaffold.dart'
    show mobileShellInForce;
import 'package:qcopy_app/data/glass/glass_providers.dart'
    show glassPrefsProvider;
import 'package:qcopy_app/features/assistant/widgets/assistant_placeholders.dart'
    show MobileChatSkeleton;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/platform/desktop/accessibility_guide.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart'
    show AuroraBackground;
import 'package:qcopy_app/services/app_startup.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

/// Decides whether the startup gate routes into the pairing guide.
///
/// True when ANY of the trust material is missing: no ed25519 key, no
/// persisted fingerprint, or no stored device_id (an interrupted pairing).
/// A failed check also routes to pairing — the conservative branch.
final needsPairingProvider = FutureProvider<bool>((ref) async {
  try {
    final deviceId = await ref.watch(deviceIdStoreProvider).read();
    final kernelNeeds = await PairDeviceUseCase(
      keystore: ref.watch(keystoreProvider),
      fingerprintStore: ref.watch(fingerprintStoreProvider),
    ).needsPairing();
    final needs = kernelNeeds || deviceId == null;
    logPipeline('startup.gate',
        'needsPairing=$needs (keystore/fingerprint=$kernelNeeds deviceId=${deviceId == null ? '<missing>' : 'present'})');
    return needs;
  } catch (e, st) {
    logPipelineError('startup.needsPairing', e, st);
    return true;
  }
});

/// First widget below MaterialApp: resolves [needsPairingProvider] and
/// replaces itself with the matching destination route.
class StartupGate extends ConsumerWidget {
  /// Constructs the gate.
  const StartupGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pairingState = ref.watch(needsPairingProvider);

    return pairingState.when(
      loading: () => const _BootView(),
      // A failed check keeps the boot view; a genuine first run (the default)
      // still reaches /pairing, so no dead end is possible.
      error: (_, __) => const _BootView(),
      data: (needsPairing) {
        if (needsPairing) {
          // Unpaired: no bootstrap, no pairing-derived services — but still
          // apply once, so the desktop resident entry points (tray + hotkeys)
          // mount; the applier itself stops at the credentials check.
          return _RouteRedirect(
            needsPairing: true,
            applyResult: AppStartupResult.unpaired(),
          );
        }
        // Paired: await the bootstrap, then apply + redirect together.
        final boot = ref.watch(startupBootstrapProvider);
        return boot.when(
          loading: () => const _BootView(),
          // Bootstrap never throws (coordinator is fault-isolated); this
          // branch only covers seams throwing outside it — degrade, route.
          error: (_, __) => const _RouteRedirect(
            needsPairing: false,
            applyResult: AppStartupResult.unpaired(),
          ),
          data: (result) => _RouteRedirect(
            needsPairing: false,
            applyResult: result,
          ),
        );
      },
    );
  }
}

/// Performs the one-shot apply + pushReplacement once the frame is on screen.
class _RouteRedirect extends ConsumerStatefulWidget {
  const _RouteRedirect({required this.needsPairing, required this.applyResult});

  final bool needsPairing;

  /// Bootstrap result to apply before routing (unpaired results mount only
  /// the desktop resident entry points; null skips the call entirely — used
  /// by the gate's error branch where even that must stay silent).
  final AppStartupResult? applyResult;

  @override
  ConsumerState<_RouteRedirect> createState() => _RouteRedirectState();
}

class _RouteRedirectState extends ConsumerState<_RouteRedirect> {
  bool _redirected = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _navigateOnce());
  }

  @override
  void didUpdateWidget(covariant _RouteRedirect oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The pairing verdict can flip while this instance is on screen: the
    // guide's "done" path invalidates [needsPairingProvider], and a stale
    // boot-time snapshot may have routed here first. Re-arm so the gate
    // follows the fresh answer instead of leaving the user on the wizard.
    if (oldWidget.needsPairing != widget.needsPairing) {
      _redirected = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _navigateOnce());
    }
  }

  void _navigateOnce() {
    if (_redirected || !mounted) return;
    _redirected = true;
    final result = widget.applyResult;
    if (result != null) {
      // Slots are set synchronously inside apply() before its first
      // await, so the destination route builds against a live graph.
      unawaited(ref.read(startupApplierProvider).apply(result));
    }
    // Unpaired lands on the animated onboarding (2026-11 方案A), which hands
    // off to the wizard; every host keeps reaching the wizard either way
    // (T-104). Paired desktop lands on the ASSISTANT (the main chat/send
    // surface): landing on the history popup made the app look like it quits
    // on launch, because the popup hides on blur (D-F03) — the popup stays
    // reachable as a SUMMON surface via tray / Ctrl+K.
    final target = widget.needsPairing ? Routes.onboarding : Routes.assistant;
    final creds = widget.applyResult?.credentials;
    logPipeline(
      'startup.gate',
      'redirect → $target (needsPairing=${widget.needsPairing} '
          'bootstrap=${creds == null ? 'unpaired/null' : '${creds.host}:${creds.port}'})',
    );
    // 「进入 app」抓的是 Navigator 自己的 context：本路由马上要被 replace 掉，
    // 而引导弹窗挂在 Navigator 的 overlay 上，跟 gate 的存活无关。
    final NavigatorState navigator = Navigator.of(context);
    final seam = ref.read(autoPasteProvider);
    navigator.pushReplacementNamed(target);
    if (!widget.needsPairing) {
      // 2026-10: 自动填充需要「辅助功能」授权，进入主面时先引导一次
      //（每进程一次；未授权才弹，非 macOS 由 seam 直接报已授权）。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(AccessibilityGuide.prompt(navigator.context, seam: seam));
      });
    }
  }

  @override
  Widget build(BuildContext context) => const _BootView();
}

/// Minimal localized boot placeholder shown while the gate resolves.
///
/// On the phone shell (FR-3) it is the chat page's own loading frame — the
/// glass background plus the bubble skeleton in the transcript zone — so
/// boot → /assistant loading → content reads as ONE continuous screen
/// instead of a text card that flashes and swaps (2026-12-19 用户要求「列表
/// 加载增加骨架屏」). Every other band keeps the text placeholder.
class _BootView extends ConsumerWidget {
  const _BootView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (mobileShellInForce(context, ref)) {
      final media = MediaQuery.of(context);
      return Scaffold(
        key: const Key('boot_skeleton'),
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            AuroraBackground(
              preset: ref.watch(glassPrefsProvider),
              brightness: Theme.of(context).brightness,
            ),
            Padding(
              // The stream's own zone under the phone chrome.
              padding: EdgeInsets.only(
                top: media.padding.top + QCopyGlassDimens.mobileContentTop,
                bottom:
                    media.padding.bottom + QCopyGlassDimens.mobileChatBottom,
              ),
              child: const Align(
                alignment: AlignmentDirectional.topCenter,
                child: MobileChatSkeleton(),
              ),
            ),
          ],
        ),
      );
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.appTitle, style: theme.textTheme.headlineSmall),
            SizedBox(height: QCopySpacing.space2),
            Text(
              l10n.bootChecking,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
