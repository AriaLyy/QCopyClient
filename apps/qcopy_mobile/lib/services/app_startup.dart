/// T-37 / AC-T37-W6: startup coordinator — the heart of the live device link.
///
/// Loads the persisted pairing material (device_id + hub address, both written
/// by the pairing flow) and decides what the app wiring may activate:
///
/// * **unpaired** (either record missing or the stored address unparsable) —
///   nothing resolves; every resident service stays lazy/silent and the
///   pairing guide owns the screen (progressive degradation).
/// * **paired** — the hub credentials plus an opened kernel [LocalStore] are
///   returned; the DI glue (`di/app_startup.dart`) feeds them into the
///   session-config slots and activates the resident services.
///
/// Pure Dart (no Flutter/plugin dependency); every collaborator is injected so
/// the whole decision runs on the host VM in tests.
library;

import 'package:qcopy_sync/qcopy_sync.dart';

/// A parsed `host:port` hub address.
class HubAddress {
  /// Creates an address.
  const HubAddress({required this.host, required this.port});

  /// Hub host (IP or hostname; IPv6 without brackets).
  final String host;

  /// Hub port (1..65535).
  final int port;
}

/// The pairing material the bootstrap resolved, when paired.
class AppStartupCredentials {
  /// Creates the credential bundle.
  const AppStartupCredentials({
    required this.deviceId,
    required this.host,
    required this.port,
  });

  /// Device id issued by the hub during pairing.
  final String deviceId;

  /// Hub host.
  final String host;

  /// Hub port.
  final int port;
}

/// Outcome of one [AppStartupCoordinator.bootstrap] run.
class AppStartupResult {
  /// The unpaired outcome: nothing may activate.
  const AppStartupResult.unpaired()
      : credentials = null,
        localStore = null;

  /// The paired outcome: credentials + the opened local store.
  const AppStartupResult.paired(this.credentials, this.localStore);

  /// Non-null exactly when the device is paired.
  final AppStartupCredentials? credentials;

  /// The opened kernel local store (sync cursor + recent items).
  final LocalStore? localStore;

  /// Whether the full resident-service chain may activate.
  bool get paired => credentials != null;
}

/// Decides paired vs unpaired and assembles the activation inputs.
///
/// Constructed once per app run by the DI layer; [bootstrap] is idempotent
/// from the caller's perspective only through the wiring guard
/// (`startupAppliedProvider`) — the coordinator itself is a plain loader.
class AppStartupCoordinator {
  /// Creates the coordinator over the persisted-trust seams.
  AppStartupCoordinator({
    required Future<String?> Function() readDeviceId,
    required Future<String?> Function() readHubAddress,
    required Future<LocalStore> Function() openLocalStore,
  })  : _readDeviceId = readDeviceId,
        _readHubAddress = readHubAddress,
        _openLocalStore = openLocalStore;

  final Future<String?> Function() _readDeviceId;
  final Future<String?> Function() _readHubAddress;
  final Future<LocalStore> Function() _openLocalStore;

  /// Loads the trust material; never throws (a failing read degrades to
  /// unpaired so the shell still reaches the pairing guide).
  Future<AppStartupResult> bootstrap() async {
    try {
      final deviceId = await _readDeviceId();
      if (deviceId == null || deviceId.isEmpty) {
        return const AppStartupResult.unpaired();
      }
      final storedAddress = await _readHubAddress();
      final address =
          storedAddress == null ? null : parseHubAddress(storedAddress);
      if (address == null) {
        return const AppStartupResult.unpaired();
      }
      final localStore = await _openLocalStore();
      return AppStartupResult.paired(
        AppStartupCredentials(
          deviceId: deviceId,
          host: address.host,
          port: address.port,
        ),
        localStore,
      );
    } on Object {
      // Any storage failure degrades to unpaired — the pairing guide is the
      // safe landing surface and re-pairing repairs the material.
      return const AppStartupResult.unpaired();
    }
  }
}

/// Parses a persisted `host:port` string into a [HubAddress].
///
/// Accepted forms (round-trip of the pairing writer / `isValidHostPort`):
/// `ipv4:port`, `hostname:port`, `[ipv6]:port`. Returns null for anything
/// else — including a bare or unbracketed IPv6 literal, which is ambiguous.
HubAddress? parseHubAddress(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  String host;
  String portText;
  if (trimmed.startsWith('[')) {
    final close = trimmed.indexOf(']');
    if (close < 0) return null;
    host = trimmed.substring(1, close);
    final rest = trimmed.substring(close + 1);
    if (!rest.startsWith(':') || rest.length < 2) return null;
    portText = rest.substring(1);
  } else {
    final colon = trimmed.lastIndexOf(':');
    if (colon < 0) return null;
    host = trimmed.substring(0, colon);
    portText = trimmed.substring(colon + 1);
    // An unbracketed multi-colon host is an ambiguous IPv6 form; the pairing
    // writer always brackets IPv6, so anything else here is corrupt material.
    if (host.contains(':')) return null;
  }

  final port = int.tryParse(portText);
  if (port == null || port < 1 || port > 65535) return null;
  if (host.isEmpty) return null;
  return HubAddress(host: host, port: port);
}
