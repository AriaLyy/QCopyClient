/// Android NSD (mDNS) discovery adapter for the mobile app (T-33, Issue #56).
///
/// Discovers the QCopy hub service `_qcopy._tcp.local` (protocol contract
/// §6) through the `bonsoir` plugin's Android NsdManager backend and maps it
/// onto the kernel seams — the app reuses the sync-core discovery contract
/// ([MdnsInterface] / [DiscoveryRepository] / [DiscoveredServer]) and only
/// injects this concrete implementation; no discovery protocol is redefined
/// here beyond the adapter-local service constants (mirroring the desktop
/// `MacosMdns` pattern from apps/qcopy_desktop, same `bonsoir` version).
///
/// Testability: all platform-channel contact lives behind the [NsdBrowser]
/// seam. Unit tests inject fake browsers (found N / timeout / empty —
/// AC-T33-1); real-device NSD verification is T-37.
library;

import 'dart:async';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One resolved `_qcopy._tcp.local` record in a host-framework-agnostic
/// shape, so [BonsoirMdns] stays unit-testable without platform channels.
@immutable
class NsdRecord {
  /// Service instance name (e.g. `QCopy-a1b2c3d4`).
  final String hostname;

  /// Reachable address (IP literal or `.local` hostname).
  final String ip;

  /// Port from the SRV record.
  final int port;

  /// Decoded TXT record key/value pairs (contract §6).
  final Map<String, String> txt;

  const NsdRecord({
    required this.hostname,
    required this.ip,
    required this.port,
    required this.txt,
  });
}

/// Platform-channel-free NSD browse seam.
///
/// The production implementation [BonsoirNsdBrowser] wraps the `bonsoir`
/// plugin; tests inject a fake. Implementations emit every resolved service
/// and then complete the stream (or let [BonsoirMdns.discover]'s deadline
/// cancel it).
abstract class NsdBrowser {
  /// Emits resolved `_qcopy._tcp.local` services. [duration] is informational
  /// (the caller enforces the hard deadline); implementations MAY honour it.
  Stream<NsdRecord> browse({required Duration duration});
}

/// Android implementation of the kernel [MdnsInterface] using NSD via the
/// `bonsoir` Flutter plugin (AC-T33-1).
///
/// Contract behaviour (kernel `MdnsInterface` doc / PRD US-P01):
/// * returns the FULL hub list within the deadline (multi-hub networks can
///   present a selection),
/// * returns an EMPTY list on no-hub / timeout / backend failure — never
///   throws — so the manual fallback stays reachable (AC-T13-2).
class BonsoirMdns implements MdnsInterface {
  /// QCopy NSD service type (protocol contract §6; adapter-local constant
  /// mirroring the desktop `MacosMdns.serviceType` — the kernel declares no
  /// service-type symbol, so this is not a protocol redefinition).
  static const String serviceType = '_qcopy._tcp';

  final NsdBrowser _browser;

  /// [nsdBrowser] defaults to the real [BonsoirNsdBrowser]; tests inject a
  /// fake to avoid platform channels.
  BonsoirMdns({NsdBrowser? nsdBrowser})
      : _browser = nsdBrowser ?? const BonsoirNsdBrowser();

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    // Dedupe by server_id: the same hub may surface more than once (e.g. on
    // multiple interfaces) and must appear only once in the picker.
    final results = <DiscoveredServer>[];
    final seenServerIds = <String>{};

    try {
      final stream = _browser
          .browse(duration: timeout)
          .timeout(timeout, onTimeout: (sink) => sink.close());
      await for (final record in stream) {
        final server = serverFromRecord(record);
        if (server != null && seenServerIds.add(server.serverId)) {
          results.add(server);
        }
      }
    } catch (_) {
      // Any backend failure / timeout is surfaced as "no hubs found" so the
      // caller can fall back to the manual host entry (AC-T13-2). Discovery
      // is best-effort by design.
    }
    return results;
  }

  /// Pure TXT-record -> [DiscoveredServer] mapping (same rules as the desktop
  /// `MacosMdns.serverFromRecord`).
  ///
  /// Returns `null` when the record is not a well-formed QCopy service:
  /// * missing/empty `server_id` TXT (required by contract §6), or
  /// * the advertised REST port (see [_restPort]) absent AND the SRV port out
  ///   of range, or present but not a valid 1..65535 integer.
  ///
  /// Exposed statically so it is unit-testable in isolation, independent of
  /// the live NSD backend.
  static DiscoveredServer? serverFromRecord(NsdRecord record) {
    final txt = record.txt;
    final serverId = txt['server_id'];
    if (serverId == null || serverId.isEmpty) return null;

    final port = _restPort(txt, record.port);
    if (port == null) return null;

    return DiscoveredServer(
      hostname: record.hostname,
      ip: _withoutRootDot(record.ip),
      port: port,
      serverId: serverId,
    );
  }
}

/// NSD resolves service hosts as FQDNs with a trailing root dot
/// (`hub.local.`), which the host:port validator rejects as an empty last
/// label — a hub picked from discovery then fails its own pre-filled address.
String _withoutRootDot(String host) =>
    host.endsWith('.') ? host.substring(0, host.length - 1) : host;

/// The port to dial: TXT `api_port` wins, then `port`, then the SRV record.
///
/// The hub advertises its LAN gateway — a framing protocol that resets HTTP —
/// as TXT `port`, and the REST surface pairing needs as `api_port`
/// (QCopy/hub/crates/service/src/mdns.rs). Hubs predating that field publish
/// only `port`. Returns null when the winning value is not a valid port.
int? _restPort(Map<String, String> txt, int srvPort) {
  for (final key in ['api_port', 'port']) {
    final advertised = txt[key];
    if (advertised == null || advertised.isEmpty) continue;
    final parsed = int.tryParse(advertised);
    return parsed != null && parsed >= 1 && parsed <= 65535 ? parsed : null;
  }
  return srvPort >= 1 && srvPort <= 65535 ? srvPort : null;
}

/// Mobile-side data-layer bridge for the kernel [DiscoveryRepository]
/// (AC-T33-3: the pairing UI depends on the kernel domain abstraction; this
/// class delegates to the injected [MdnsInterface] adapter).
///
/// The kernel's `discovery_repository.dart` anticipated a bridge named
/// `MdnsDiscoveryRepository`; that bridge has not landed in `qcopy_sync`
/// (T-13 leftover) and the kernel is frozen for this task, so the thin
/// delegator lives in the mobile data layer. Promoting it into the kernel is
/// tracked as a T-33 leftover item.
class MdnsDiscoveryRepository implements DiscoveryRepository {
  final MdnsInterface _mdns;

  /// [mdns] is the platform adapter (Android: [BonsoirMdns]; tests: fakes).
  MdnsDiscoveryRepository({required MdnsInterface mdns}) : _mdns = mdns;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) {
    return _mdns.discover(timeout: timeout);
  }
}

/// Production [NsdBrowser] backed by the `bonsoir` plugin's Android NSD
/// backend.
///
/// Resolves each found service and maps it to an [NsdRecord]. The caller
/// ([BonsoirMdns.discover]) enforces the hard deadline; this browser keeps
/// listening until cancelled or the underlying discovery stops.
class BonsoirNsdBrowser implements NsdBrowser {
  const BonsoirNsdBrowser();

  @override
  Stream<NsdRecord> browse({required Duration duration}) async* {
    final discovery = BonsoirDiscovery(type: BonsoirMdns.serviceType);
    await discovery.ready;

    final controller = StreamController<NsdRecord>();
    StreamSubscription<BonsoirDiscoveryEvent>? subscription;
    subscription = discovery.eventStream?.listen(
      (event) {
        if (event.type != BonsoirDiscoveryEventType.discoveryServiceResolved) {
          return;
        }
        final service = event.service;
        if (service == null) return;
        final host = service is ResolvedBonsoirService
            ? (service.host ?? service.name)
            : service.name;
        controller.add(NsdRecord(
          hostname: service.name,
          ip: host,
          port: service.port,
          txt: Map<String, String>.from(service.attributes),
        ));
      },
      onError: (Object error, StackTrace stackTrace) =>
          controller.addError(error, stackTrace),
      onDone: () => controller.close(),
    );

    try {
      await discovery.start();
      yield* controller.stream;
    } finally {
      await subscription?.cancel();
      if (!discovery.isStopped) {
        await discovery.stop();
      }
    }
  }
}
