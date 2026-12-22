// T-36 (UI design §6): Riverpod providers for the mobile settings page,
// mirroring the desktop settings module (T-23) pattern.
//
// Providers exposed:
//   [themeModeProvider]                  — global ThemeMode (moved here from
//                                          app.dart so the settings module
//                                          owns what it mutates; the shell
//                                          only reads, desktop §5.2 pattern).
//   [settingsLocaleProvider]             — language override (null = system).
//   [connectionTesterProvider]           — abstract connection-probe seam.
//   [settingsNotifierProvider]           — AsyncNotifier managing the
//                                          host:port draft (pre-loaded from
//                                          the persisted hub gateway
//                                          address, persisted back on
//                                          focus loss), validation,
//                                          test-connection state, the
//                                          fingerprint load and repair.
//   [settingsFingerprintMismatchProvider]— banner flag derived from the
//                                          sync session event stream
//                                          (AC-T36-5).
//   [notificationPermissionStatusProvider]— POST_NOTIFICATIONS status row
//                                          (AC-T36-3, T-27 seam).
library;

import 'package:flutter/material.dart' show Locale, ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart'
    show NotificationPermissionStatus;
import 'package:qcopy_app/platform/mobile/tcp_connection_tester.dart';
import 'package:qcopy_app/core/di/debug_log.dart'
    show logPipeline, logPipelineError;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart'
    show isValidHostPort;
import 'package:qcopy_app/features/settings/settings_state.dart';
import 'package:qcopy_app/services/sync_session.dart';

// ---------------------------------------------------------------------------
// Appearance providers (AC-T36-4)
// ---------------------------------------------------------------------------

/// Global app theme mode (system / light / dark), desktop §5.2 pattern.
///
/// Owned by the settings module (the only writer); the root [MaterialApp]
/// reads it for `themeMode`. Previously declared in app.dart (T-25) — moved
/// here with T-36 to mirror the desktop layout and keep the dependency
/// direction one-way (settings module never imports the shell).
///
/// 液态玻璃 B: the default is LIGHT — the B-final reference (晨光 pal=0) is
/// a light aurora, and a system-dark host rendered the glass recipe's dark
/// tier over it, which read as "black app". The settings 外观 segment still
/// switches to system / dark explicitly.
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

/// Language choices for the language section (UI §6).
enum AppLanguageChoice {
  /// Follow the operating system locale.
  system,

  /// Simplified Chinese.
  chinese,

  /// English.
  english,
}

/// The app-wide locale override: `null` follows the system, a concrete
/// [Locale] pins the UI language (AC-T36-4, T-25 locale skeleton).
final settingsLocaleProvider = StateProvider<Locale?>((ref) => null);

// ---------------------------------------------------------------------------
// Connection-probe seam (AC-T36-1)
// ---------------------------------------------------------------------------

/// Result of a connection probe (UI design §6 test connection).
sealed class ConnectionTestResult {
  const ConnectionTestResult();

  /// Successful probe with measured latency.
  const factory ConnectionTestResult.success({required int latencyMs}) =
      ConnectionTestSuccess;

  /// Failed probe with a human-readable reason.
  const factory ConnectionTestResult.failure({required String reason}) =
      ConnectionTestFailure;
}

/// Success variant.
class ConnectionTestSuccess extends ConnectionTestResult {
  const ConnectionTestSuccess({required this.latencyMs});

  /// Round-trip latency in milliseconds.
  final int latencyMs;
}

/// Failure variant.
class ConnectionTestFailure extends ConnectionTestResult {
  const ConnectionTestFailure({required this.reason});

  /// Human-readable failure reason (timeout / refused / fingerprint mismatch).
  final String reason;
}

/// Failure-reason tokens emitted by the production probe (T-37 wiring).
///
/// Tokens — never user-facing text — so the SnackBar copy stays in the ARB
/// files (flutter-dev i18n zero-tolerance).
abstract final class ConnectionFailToken {
  /// The connect budget expired.
  static const timeout = 'TIMEOUT';

  /// Reachable host, nothing listening (ECONNREFUSED).
  static const refused = 'REFUSED';

  /// Host/route unreachable.
  static const unreachable = 'UNREACHABLE';

  /// The address could not be parsed.
  static const invalid = 'INVALID';
}

/// Abstract connection-probe seam (UI §6 test connection).
///
/// Production (T-37 wiring) adapts the real [TcpConnectionTester] TCP
/// probe; tests inject a fake to avoid real I/O.
abstract class ConnectionTester {
  /// Probes [hostPort] and returns success with latency, or failure with a
  /// reason.
  Future<ConnectionTestResult> test(String hostPort);
}

/// The production TCP prober behind the settings seam (injectable).
final tcpConnectionTesterProvider = Provider<TcpConnectionTester>((ref) {
  return const TcpConnectionTester();
});

/// Provides the [ConnectionTester] (T-37 binding: the real TCP probe).
final connectionTesterProvider = Provider<ConnectionTester>((ref) {
  return _TcpProbeAdapter(ref.watch(tcpConnectionTesterProvider));
});

class _TcpProbeAdapter implements ConnectionTester {
  const _TcpProbeAdapter(this._tester);

  final TcpConnectionTester _tester;

  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    final result = await _tester.probe(hostPort);
    return switch (result.status) {
      TcpProbeStatus.ok => ConnectionTestResult.success(
          latencyMs: result.latencyMs ?? 0,
        ),
      TcpProbeStatus.timeout => const ConnectionTestResult.failure(
          reason: ConnectionFailToken.timeout,
        ),
      TcpProbeStatus.refused => const ConnectionTestResult.failure(
          reason: ConnectionFailToken.refused,
        ),
      TcpProbeStatus.unreachable => const ConnectionTestResult.failure(
          reason: ConnectionFailToken.unreachable,
        ),
      TcpProbeStatus.invalid => const ConnectionTestResult.failure(
          reason: ConnectionFailToken.invalid,
        ),
    };
  }
}

/// Maps a probe failure token to its localized SnackBar copy; unknown
/// reasons fall back to the generic interpolation (keeps pre-wiring fakes
/// and scripted tests working).
String localizeTestFailReason(AppLocalizations l10n, String reason) {
  return switch (reason) {
    ConnectionFailToken.timeout => l10n.settingsTestFailTimeout,
    ConnectionFailToken.refused => l10n.settingsTestFailRefused,
    ConnectionFailToken.unreachable => l10n.settingsTestFailUnreachable,
    ConnectionFailToken.invalid => l10n.settingsTestFailInvalid,
    _ => l10n.settingsTestFail(reason),
  };
}

// ---------------------------------------------------------------------------
// Fingerprint-mismatch banner (AC-T36-5)
// ---------------------------------------------------------------------------

/// Whether the sync session rejected a connection because the live server
/// fingerprint diverges from the persisted value (contract A8).
///
/// Derived from the latest [sessionEventsProvider] value: a
/// [SessionFingerprintMismatch] as the latest event raises the flag; any
/// other (or no) event keeps it down. While the session wiring is still a
/// placeholder (syncSessionConfigProvider throws — T-32/T-36 startup
/// landing), the watch rethrows and is swallowed here: no session → no
/// banner, and the settings page stays usable instead of crashing.
final settingsFingerprintMismatchProvider = Provider<bool>((ref) {
  final AsyncValue<SessionEvent> events;
  try {
    events = ref.watch(sessionEventsProvider);
  } catch (_) {
    return false;
  }
  return events.value is SessionFingerprintMismatch;
});

// ---------------------------------------------------------------------------
// Notification permission status (AC-T36-3)
// ---------------------------------------------------------------------------

/// Current POST_NOTIFICATIONS status for the settings status row.
///
/// Reads the T-27 permission surface through [mobileNotificationsProvider];
/// tests override that provider with a channel-free double. Errors degrade
/// to AsyncError — the row then renders the "not enabled" copy with the
/// enable action (safe default for a permission surface).
final notificationPermissionStatusProvider =
    FutureProvider<NotificationPermissionStatus>((ref) async {
  return ref.watch(mobileNotificationsProvider).permissionStatus();
});

// ---------------------------------------------------------------------------
// SettingsNotifier
// ---------------------------------------------------------------------------

/// Manages the settings page state (T-36, interface contract:
/// updateHostPort / commitHostPort / testConnection / repairPairing).
///
///   * **build** — reads the persisted fingerprint AND the persisted hub
///     gateway address ([HubAddressStore] seam over `qcopy.hub_address`),
///     seeding the host:port draft with the latter (PRD §2 配置中枢地址:
///     the page opens showing what pairing stored, not a blank input).
///   * **updateHostPort** — live validation of the input (UI §6 失焦/实时
///     校验; per-keystroke, never persists).
///   * **commitHostPort** — focus-loss persistence (PRD §2 自托管运维
///     「配置中枢地址」, §8, AC-T36-1): a VALID, CHANGED address is written
///     to the hub gateway record immediately — no save button, the page is
///     immediate-effect by design.
///
///     **Effect timing:** the RUNNING sync session keeps its current
///     endpoint until its next reconnect — this write only changes what
///     future dials and the next startup bootstrap use. No live session
///     restart is attempted here (the session module owns its lifecycle).
///   * **testConnection** — probes the hub via [ConnectionTester] and stores
///     the result for the SnackBar. It probes the DRAFT — i.e. the NEW
///     address — not the endpoint the running session is still dialed into.
///   * **repairPairing** — clears the local trust records (fingerprint +
///     device_id; the ed25519 key stays — same semantics as the revoked
///     page) so the unpaired copy renders and /pairing can start clean.
///
/// **Persistence scope (contract v1.2.1 §6):** this notifier writes ONLY the
/// LAN GATEWAY record (the [HubAddressStore] behind
/// `secureTrustStoreProvider.hubAddressStore`, key `qcopy.hub_address`,
/// `host:port` from mDNS TXT `port`, default 9443) — the address the sync
/// session dials. The SEPARATE REST record (`restAddressStore`, REST
/// `api_port`) that pairing follow-ups and file transfer run against is
/// intentionally untouched by settings: editing it here could desync those
/// endpoints from what the hub actually serves.
class SettingsNotifier extends AsyncNotifier<SettingsState> {
  /// Last value known to be persisted in the hub gateway record (seeded by
  /// [build], advanced by [commitHostPort]). `null` = nothing persisted yet
  /// (unpaired, or the store read failed) — any valid draft then counts as
  /// a change.
  String? _persistedHubAddress;

  @override
  Future<SettingsState> build() async {
    String? fingerprint;
    try {
      fingerprint = await ref.read(fingerprintStoreProvider).getFingerprint();
    } catch (_) {
      fingerprint = null;
    }
    // PRD §2 配置中枢地址: pre-load the draft from the persisted LAN GATEWAY
    // address (the record the sync session dials) so the field reflects the
    // live pairing state. Bracketed IPv6 arrives verbatim from pairing and
    // is shown as-is.
    String? hubAddress;
    try {
      hubAddress =
          await ref.read(secureTrustStoreProvider).hubAddressStore.read();
    } catch (_) {
      hubAddress = null; // unpaired, or secure storage unavailable.
    }
    _persistedHubAddress = hubAddress;
    return SettingsState(hostPort: hubAddress ?? '', fingerprint: fingerprint);
  }

  /// Updates the host:port draft with live validation: an empty draft stays
  /// neutral, a non-empty invalid draft raises the error sentinel, a valid
  /// draft clears it. Per-keystroke only — persistence happens on focus
  /// loss via [commitHostPort].
  void updateHostPort(String value) {
    final current = state.valueOrNull;
    if (current == null) return;
    final valid = value.trim().isEmpty || isValidHostPort(value);
    state = AsyncData(
      current.copyWith(
        hostPort: value,
        hostPortError: valid ? null : 'invalid',
        clearHostPortError: valid,
        // A probe result belongs to the address it ran against, so editing the
        // draft retires the previous verdict instead of recycling it.
        clearTestResult: true,
      ),
    );
  }

  /// Focus-loss commit (UI §6 失焦校验 + PRD §2/§8, AC-T36-1 persistence).
  ///
  /// Persists the draft to the hub gateway record when it is VALID and
  /// CHANGED relative to the last persisted value; an empty draft stays
  /// neutral and an invalid or unchanged draft never touches the store.
  ///
  /// The stored string is exactly the validated draft (whitespace-trimmed,
  /// otherwise untouched): bracketed IPv6 keeps its `[...]` encoding, so the
  /// record round-trips through the dialer exactly like the pairing-produced
  /// values. Per the class doc, the running session keeps its current
  /// endpoint until reconnect.
  Future<void> commitHostPort() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final draft = current.hostPort.trim();
    if (draft.isEmpty || !isValidHostPort(draft)) return;
    if (draft == _persistedHubAddress) return;
    try {
      await ref.read(secureTrustStoreProvider).hubAddressStore.write(draft);
      _persistedHubAddress = draft;
      logPipeline('settings.hub', 'hub gateway address persisted: $draft');
    } catch (e, st) {
      // The draft stays editable; a failed write must not crash the page.
      logPipelineError('settings.hub', e, st);
    }
  }

  /// Probes the hub address and stores the result (UI §6 test connection).
  ///
  /// Invalid drafts never probe — the probe needs a parseable address.
  Future<void> testConnection() async {
    final current = state.valueOrNull;
    if (current == null) return;
    if (!isValidHostPort(current.hostPort)) return;

    state = AsyncData(current.copyWith(isTestingConnection: true));

    final result = await ref.read(connectionTesterProvider).test(
          current.hostPort,
        );

    final latest = state.valueOrNull;
    if (latest != null) {
      state = AsyncData(latest.copyWith(
        isTestingConnection: false,
        testResult: result,
      ));
    }
  }

  /// Clears the local trust records for a fresh pairing run (UI §6 重新配对).
  Future<void> repairPairing() async {
    await ref.read(secureTrustStoreProvider).clearTrust();
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(clearFingerprint: true));
    }
  }
}

/// The settings notifier provider consumed by [SettingsPage].
final settingsNotifierProvider =
    AsyncNotifierProvider<SettingsNotifier, SettingsState>(
        SettingsNotifier.new);
