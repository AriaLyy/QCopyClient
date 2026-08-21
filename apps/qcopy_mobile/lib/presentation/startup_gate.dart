/// Startup pairing gate for the QCopy mobile shell (AC-T25-2 / AC-T32-6).
///
/// On first launch the app must branch by pairing state: unpaired →
/// /pairing, already paired → /assistant (UI design §2.3.3 entry states).
///
/// [needsPairingProvider] is the single decision seam. Since T-32 it runs
/// the real kernel `PairDeviceUseCase.needsPairing()` (keystore key +
/// persisted fingerprint) extended with the stored device_id (US-T08 AC5);
/// tests override the provider or its backing seams to exercise branches.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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
    return kernelNeeds || deviceId == null;
  } catch (_) {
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
      data: (needsPairing) => _RouteRedirect(needsPairing: needsPairing),
    );
  }
}

/// Performs the one-shot pushReplacement once the frame is on screen.
class _RouteRedirect extends StatefulWidget {
  const _RouteRedirect({required this.needsPairing});

  final bool needsPairing;

  @override
  State<_RouteRedirect> createState() => _RouteRedirectState();
}

class _RouteRedirectState extends State<_RouteRedirect> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(
        widget.needsPairing ? Routes.pairing : Routes.assistant,
      );
    });
  }

  @override
  Widget build(BuildContext context) => const _BootView();
}

/// Minimal localized boot placeholder shown while the gate resolves.
class _BootView extends StatelessWidget {
  const _BootView();

  @override
  Widget build(BuildContext context) {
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
