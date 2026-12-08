/// The rail's current-pairing card (scheme D header band + sectioned rows,
/// 2026-12 restyle of scheme E 五件套④; user-picked over schemes A/B/C,
/// HTML proofs at tmp/ui-previews/hub-pairing-card.html).
///
/// Shows the paired hub's facts from the session seams:
///
///   * a full-bleed accentSoft header band — 中枢 + the verify-result chip,
///     the title/data separator sharing the settings-page card language.
///   * the hub line — the hub identity (mono): an mDNS-named hub
///     (`qcopy-<16 hex>`) renders as its git-short-hash leading slice
///     (8 hex chars); a plain host renders `host:port` verbatim.
///   * three full-width key-value rows separated by hairlines — the trusted
///     fingerprint (the 8-byte anchor rendered as its leading 8-hex slice,
///     full value + copy in the settings page), the hub software version,
///     and the terminal count.
///
/// Data sources:
///
///   * [loadedSessionConfigProvider] — host:port + device id (name falls
///     back to the host: the config carries no hub display name yet; the
///     provider seam here is the single place to swap in a real one).
///   * [trustedFingerprint8Provider] — the TOFU anchor from the fingerprint
///     store; a stored anchor means the pairing handshake verified it.
///   * [hubVersionProvider] — live from the hub's `/api/healthz`; '—'
///     while unpaired / offline / no answer.
///   * terminal count — not reported by the current hub protocol, so the
///     row renders「—」(see arch §10 待明确 1).
///
/// B4 dedup (2026-11 user report): since the name falls back to the host,
/// a「中枢名 + 地址」pair of rows rendered the same string twice. One hub
/// line still carries the (sliced) identity — never a duplicate host row.
/// The connection state lives ONLY on the rail brand row + the bottom sync
/// status line — no dot here.
///
/// Layout invariants (see the gated tests): NO Tooltip — the rail
/// transiently rebuilds in Overlay-less trees (staged-strip path) where a
/// RawTooltip crashes the card; the verify chip is width-capped +
/// scale-down fitted, so intrinsic-width text can never overflow the band
/// under any font metrics.
///
/// Unpaired / bootstrap pending → the card degrades to an unverified
/// offline card instead of throwing (progressive degradation, US-T11).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/hub_info_providers.dart';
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

/// The hub line's identity (2026-12 user feedback): an mDNS instance name
/// `qcopy-<16 hex>` (mdns_record.dart) collapses to a git-short-hash style
/// leading slice of 8 hex chars; any other host — an IP or plain hostname
/// — keeps the full `host:port`, because those are real addresses worth
/// showing verbatim.
String _hubShortAddress(String host, int port) {
  const prefix = 'qcopy-';
  if (!host.startsWith(prefix)) return '$host:$port';
  final hex = host.substring(prefix.length);
  final dot = hex.indexOf('.');
  final id = dot >= 0 ? hex.substring(0, dot) : hex;
  return id.length > 8 ? id.substring(0, 8) : id;
}

/// The rail card's fingerprint slice: the leading 8 hex chars of the 16-hex
/// (8-byte) anchor, or the placeholder. The full anchor stays reachable in
/// the settings page.
String _fingerprintSlice(String? fingerprint) {
  final hex = fingerprint;
  if (hex == null || hex == '—') return '—';
  return hex.length > 8 ? hex.substring(0, 8) : hex;
}

/// The pairing card in the rail.
class ShellPairingCard extends ConsumerWidget {
  /// Constructs the card.
  const ShellPairingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;

    final config = ref.watch(loadedSessionConfigProvider);
    final fingerprint = ref.watch(trustedFingerprint8Provider).valueOrNull;
    // Hub software version from /api/healthz — null while unpaired, offline
    // or the hub does not answer → '—' below.
    final hubVersion = ref.watch(hubVersionProvider).valueOrNull;
    final paired = config != null;

    // B4 dedup: the hub line. The config carries no hub display name — the
    // host IS the name — so the old「中枢名」row repeated the address line
    // verbatim (user report). One hub line now: the mDNS instance id in its
    // git-short-hash slice (or the verbatim host:port for plain addresses —
    // see [_hubShortAddress]). When the hub protocol grows a real display
    // name, render it as its own row above this one.
    final hubAddress =
        config == null ? '—' : _hubShortAddress(config.host, config.port);

    return Container(
      key: const Key('shell_pairing_card'),
      margin: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(QCopyRadius.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Full-bleed accentSoft header band: title + verify chip, the
          // title/data separator (scheme D).
          Container(
            key: const Key('shell_pairing_band'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: QCopySpacing.space2,
            ),
            decoration: BoxDecoration(
              color: isLight
                  ? QCopyColors.accentSoftLight
                  : QCopyColors.accentSoftDark,
              // Nested inside the card's 1px border, so the top corners
              // tighten by the border width.
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(QCopyRadius.md - 1),
              ),
            ),
            child: LayoutBuilder(builder: (context, constraints) {
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.shellPairingHub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  // The chip never overflows its lane: capped at 60% of the
                  // band and scale-down fitted. Production metrics leave the
                  // chip far under the cap; wide fallback fonts (test
                  // runners, missing-font platforms) shrink the chip instead
                  // of throwing the band's layout off.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.6,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _VerifyChip(verified: paired && fingerprint != null),
                    ),
                  ),
                ],
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QCopySpacing.space3,
              QCopySpacing.space2,
              QCopySpacing.space3,
              QCopySpacing.space3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Hub identity (mono) — the single hub line.
                Text(
                  hubAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: QCopyTypography.monoFontFamily,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                Container(
                  margin: const EdgeInsets.only(
                    top: QCopySpacing.space2,
                    bottom: QCopySpacing.space1,
                  ),
                  height: 1,
                  color: scheme.outlineVariant,
                ),
                // Trusted fingerprint (first 8 bytes → leading slice).
                _SectionRow(
                  label: l10n.shellPairingFingerprintLabel,
                  value: _fingerprintSlice(fingerprint),
                  mono: true,
                ),
                _SectionRow(
                  label: l10n.shellPairingVersionLabel,
                  value: hubVersion ?? '—',
                  mono: true,
                  hairlineAbove: true,
                ),
                _SectionRow(
                  label: l10n.shellPairingTerminalsLabel,
                  value: l10n.shellPairingTerminalCount('—'),
                  hairlineAbove: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One full-width key-value row of the scheme-D card: a tertiary label on
/// the left, the value pushed to the row end, a hairline above when
/// [hairlineAbove] is set. The value never flexes — overflow at the 220px
/// rail width is a layout bug the gated tests catch, not something to
/// ellipsize away.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.label,
    required this.value,
    this.mono = false,
    this.hairlineAbove = false,
  });

  final String label;
  final String value;
  final bool mono;
  final bool hairlineAbove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final valueStyle = theme.textTheme.bodySmall?.copyWith(
      fontFamily: mono ? QCopyTypography.monoFontFamily : null,
      fontWeight: FontWeight.w500,
      color: scheme.onSurface,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space1),
      decoration: hairlineAbove
          ? BoxDecoration(
              border: Border(
                top: BorderSide(color: scheme.outlineVariant),
              ),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: QCopySpacing.space2),
          Text(value, style: valueStyle),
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
