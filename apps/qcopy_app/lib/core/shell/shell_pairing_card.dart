/// The rail's current-pairing card (scheme E 五件套④, 2026-10).
///
/// Shows the paired hub's facts from the session seams: the hub line, the
/// trusted fingerprint (first 8 bytes, mono) and the verify result, plus
/// the terminal count. Data sources:
///
///   * [loadedSessionConfigProvider] — host:port + device id (name falls
///     back to the host: the config carries no hub display name yet; the
///     provider seam here is the single place to swap in a real one).
///   * [trustedFingerprint8Provider] — the TOFU anchor from the fingerprint
///     store; a stored anchor means the pairing handshake verified it.
///   * terminal count — not reported by the current hub protocol, so the
///     card renders「—」(see arch §10 待明确 1).
///
/// B4 dedup (2026-11 user report): since the name falls back to the host,
/// the old「中枢名 + 地址」two rows rendered the same string twice (and the
/// name row's state dot duplicated the rail brand row's). One hub line now
/// carries the full `host:port` address; a real display name (once the
/// protocol grows one) re-splits the rows. The connection state lives ONLY
/// on the rail brand row + the bottom sync status line — no dot here.
///
/// Unpaired / bootstrap pending → the card degrades to an unverified
/// offline card instead of throwing (progressive degradation, US-T11).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// First-8-bytes view of the trusted fingerprint (hex(sha256)[:16] = 8
/// bytes → the first 16 hex chars), or null while unpaired.
final trustedFingerprint8Provider = FutureProvider<String?>((ref) async {
  final stored = await ref.watch(fingerprintStoreProvider).getFingerprint();
  final hex = stored?.replaceAll(':', '').replaceAll(' ', '') ?? '';
  if (hex.length < 16) return null;
  return hex.substring(0, 16);
});

/// The pairing card in the rail.
class ShellPairingCard extends ConsumerWidget {
  /// Constructs the card.
  const ShellPairingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final scheme = theme.colorScheme;

    final config = ref.watch(loadedSessionConfigProvider);
    final fingerprint = ref.watch(trustedFingerprint8Provider).valueOrNull;
    final paired = config != null;

    // B4 dedup: the hub line. The config carries no hub display name — the
    // host IS the name — so the old「中枢名」row repeated the address line
    // verbatim (user report). One hub line now: the full `host:port`
    // address. When the hub protocol grows a real display name, render it
    // as its own row above this one (only when it differs from the host).
    final hubAddress = config == null ? '—' : '${config.host}:${config.port}';

    return Container(
      key: const Key('shell_pairing_card'),
      margin: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
      padding: const EdgeInsets.all(QCopySpacing.space3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(QCopyRadius.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Title row: 中枢 + verify chip.
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.shellPairingHub,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              _VerifyChip(verified: paired && fingerprint != null),
            ],
          ),
          const SizedBox(height: QCopySpacing.space1),
          // Hub address (mono) — the single hub line (name == host today).
          Text(
            hubAddress,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: QCopySpacing.space2),
          // Trusted fingerprint (first 8 bytes, mono).
          Text(
            l10n.settingsFingerprintLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          SelectableText(
            fingerprint ?? '—',
            style: theme.textTheme.labelSmall?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: QCopySpacing.space2),
          // Terminal count — the hub protocol does not report it yet (—).
          Text(
            l10n.shellPairingTerminals('—'),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Verify-result chip of the pairing card (paired + fingerprint anchor =
/// verified).
class _VerifyChip extends StatelessWidget {
  const _VerifyChip({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tone = verified ? QCopyTone.success : QCopyTone.neutral;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: qcopyToneContainer(tone, theme.brightness),
        borderRadius: BorderRadius.circular(QCopyRadius.pill),
      ),
      child: Text(
        verified ? l10n.shellPairingVerified : l10n.shellPairingUnverified,
        style: theme.textTheme.labelSmall?.copyWith(
          color: qcopyToneColor(tone, theme.brightness),
        ),
      ),
    );
  }
}
