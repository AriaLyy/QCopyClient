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

import 'dart:io' show InternetAddress, Socket;

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_sync/qcopy_sync.dart';

/// A parsed `host:port` hub address.
class HubAddress {
  /// Creates an address.
  const HubAddress({required this.host, required this.port, this.scheme});

  /// Hub host (IP or hostname; IPv6 without brackets).
  final String host;

  /// Hub port (1..65535).
  final int port;

  /// REST URL scheme when the record carried one (`http://` / `https://`).
  /// Null for bare `host:port` records written before the scheme existed —
  /// consumers fall back to the contract default (HTTPS).
  final String? scheme;
}

/// The pairing material the bootstrap resolved, when paired.
class AppStartupCredentials {
  /// Creates the credential bundle.
  const AppStartupCredentials({
    required this.deviceId,
    required this.host,
    required this.port,
    this.restHost,
    this.restPort,
    this.restScheme,
  });

  /// Device id issued by the hub during pairing.
  final String deviceId;

  /// Hub host of the LAN gateway.
  final String host;

  /// LAN gateway port the sync session dials (contract §6 TXT `port`).
  final int port;

  /// REST host, when pairing recorded one (contract §6 `api_port`).
  ///
  /// Pairing produces two endpoints: the gateway that carries the sync
  /// session and REST, which runs pairing hello/complete plus file
  /// upload/download. Null for a device paired before the REST address was
  /// persisted — see [restEndpointFor].
  final String? restHost;

  /// REST port, when pairing recorded one.
  final int? restPort;

  /// REST URL scheme, when the persisted record carried one. Null falls back
  /// to HTTPS in [restEndpointFor].
  final String? restScheme;
}

/// The contract default REST port (v1.2.1 §1.1) on the gateway host.
const int kHubRestDefaultPort = 8443;

/// The REST endpoint file transfer and pairing follow-ups must use.
///
/// Falls back to the gateway host with the contract default REST port and
/// scheme when no REST address was persisted (a device paired before that
/// record existed). Guessing the documented default beats dialing the
/// raw-TCP gateway with HTTP, which can only ever fail.
({String scheme, String host, int port}) restEndpointFor({
  required String host,
  String? restHost,
  int? restPort,
  String? restScheme,
}) =>
    (
      scheme: restScheme ?? 'https',
      host: restHost ?? host,
      port: restPort ?? kHubRestDefaultPort,
    );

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
    Future<String?> Function()? readRestAddress,
  })  : _readDeviceId = readDeviceId,
        _readHubAddress = readHubAddress,
        _readRestAddress = readRestAddress,
        _openLocalStore = openLocalStore;

  final Future<String?> Function() _readDeviceId;
  final Future<String?> Function() _readHubAddress;
  final Future<String?> Function()? _readRestAddress;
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
      // The REST record is optional: a device paired before it existed still
      // has a valid gateway address, and the fallback is documented
      // (restEndpointFor). A corrupt/absent REST record must never downgrade
      // an otherwise paired device to unpaired.
      final storedRest = await _readRestAddress?.call();
      var rest = storedRest == null ? null : parseHubAddress(storedRest);
      // A `.local`/hostname REST record stalls Dart's HttpClient name
      // resolution on some Windows setups (InternetAddress.lookup FAILS for
      // mDNS names while raw sockets resolve fine) — resolve to an IP literal
      // for this run by dialing the REST port once, the same path the
      // gateway transport uses. The self-heal persists the IP separately.
      if (rest != null && InternetAddress.tryParse(rest.host) == null) {
        rest = await resolveRestHostByDial(rest);
      }
      return AppStartupResult.paired(
        AppStartupCredentials(
          deviceId: deviceId,
          host: address.host,
          port: address.port,
          restHost: rest?.host,
          restPort: rest?.port,
          restScheme: rest?.scheme,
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

/// Resolves a non-IP REST host to an IP literal by dialing it once.
///
/// `InternetAddress.lookup` does not resolve mDNS (`.local`) names on this
/// platform, while `Socket.connect` goes through the resolver path that
/// successfully dials the gateway — so the probe borrows it and reads the
/// peer address. Falls back to the record's host unchanged.
///
/// Top-level so the re-pair re-arm (`StartupApplier.rearmAfterPairing`) gives
/// the fresh REST record the same per-run resolution a launch gets.
Future<HubAddress> resolveRestHostByDial(HubAddress rest) async {
  try {
    final socket = await Socket.connect(
      rest.host,
      rest.port,
      timeout: const Duration(seconds: 3),
    );
    final ip = socket.remoteAddress.address;
    socket.destroy();
    logPipeline('startup.restResolve',
        '${rest.host} → $ip (dial probe, port ${rest.port})');
    return HubAddress(host: ip, port: rest.port, scheme: rest.scheme);
  } on Object catch (e) {
    logPipeline('startup.restResolve',
        'dial probe failed for ${rest.host}:${rest.port} — keeping name ($e)');
    return rest;
  }
}

/// Parses a persisted hub address string into a [HubAddress].
///
/// Accepted forms (round-trip of the pairing writer / `isValidHostPort`):
/// `ipv4:port`, `hostname:port`, `[ipv6]:port`, each optionally prefixed
/// with `http://` or `https://` (the REST record carries the scheme when the
/// hub serves plain HTTP). Any other scheme, or a bare / unbracketed IPv6
/// literal, is rejected as corrupt material.
HubAddress? parseHubAddress(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  String? scheme;
  var body = trimmed;
  final schemeEnd = body.indexOf('://');
  if (schemeEnd >= 0) {
    final candidate = body.substring(0, schemeEnd).toLowerCase();
    if (candidate != 'http' && candidate != 'https') return null;
    scheme = candidate;
    body = body.substring(schemeEnd + 3);
  }
  if (body.isEmpty) return null;

  String host;
  String portText;
  if (body.startsWith('[')) {
    final close = body.indexOf(']');
    if (close < 0) return null;
    host = body.substring(1, close);
    final rest = body.substring(close + 1);
    if (!rest.startsWith(':') || rest.length < 2) return null;
    portText = rest.substring(1);
  } else {
    final colon = body.lastIndexOf(':');
    if (colon < 0) return null;
    host = body.substring(0, colon);
    portText = body.substring(colon + 1);
    // An unbracketed multi-colon host is an ambiguous IPv6 form; the pairing
    // writer always brackets IPv6, so anything else here is corrupt material.
    if (host.contains(':')) return null;
  }

  final port = int.tryParse(portText);
  if (port == null || port < 1 || port > 65535) return null;
  if (host.isEmpty) return null;
  return HubAddress(host: host, port: port, scheme: scheme);
}
