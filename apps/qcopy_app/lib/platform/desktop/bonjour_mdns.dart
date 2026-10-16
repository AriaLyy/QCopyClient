import 'dart:async';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One resolved `_qcopy._tcp.local` record, surfaced in a
/// host-framework-agnostic shape so [BonjourMdns] can be unit-tested without
/// platform channels.
@immutable
class BonjourRecord {
  /// Service instance name (e.g. `QCopy-a1b2c3d4`).
  final String hostname;

  /// Reachable address (IP literal or `.local` hostname).
  final String ip;

  /// Port from the SRV record.
  final int port;

  /// Decoded TXT record key/value pairs (contract §6).
  final Map<String, String> txt;

  const BonjourRecord({
    required this.hostname,
    required this.ip,
    required this.port,
    required this.txt,
  });
}

/// Platform-channel-free Bonjour browse seam.
///
/// The production implementation [BonsoirBonjourBrowser] wraps the `bonsoir`
/// plugin; tests inject a fake. Implementations emit every resolved service
/// and then complete the stream (or let [BonjourMdns.discover]'s deadline
/// cancel it).
abstract class BonjourBrowser {
  /// Emits resolved `_qcopy._tcp.local` services. [duration] is informational
  /// (the caller enforces the hard deadline); implementations MAY honour it.
  Stream<BonjourRecord> browse({required Duration duration});
}

/// macOS implementation of [MdnsInterface] using Bonjour via the `bonsoir`
/// Flutter plugin.
///
/// Backend selection (per T-13 task brief): `bonsoir` is the chosen mDNS
/// backend — a single cross-platform Flutter plugin (macOS/iOS/Android) with
/// active maintenance, so this app ships no hand-rolled native Bonjour code.
/// Windows / mobile apps reuse the same [MdnsInterface] with their own
/// backends.
class BonjourMdns implements MdnsInterface {
  /// QCopy Bonjour service type (protocol contract §6).
  static const String serviceType = '_qcopy._tcp';

  final BonjourBrowser _browser;

  /// [bonjourBrowser] defaults to the real [BonsoirBonjourBrowser]; tests
  /// inject a fake to avoid platform channels.
  BonjourMdns({BonjourBrowser? bonjourBrowser})
      : _browser = bonjourBrowser ?? const BonsoirBonjourBrowser();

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
      // caller can fall back to the manual host entry (AC-T13-2). Discovery is
      // best-effort by design.
    }
    return results;
  }

  /// Pure TXT-record -> [DiscoveredServer] mapping.
  ///
  /// Returns `null` when the record is not a well-formed QCopy service:
  /// * missing/empty `server_id` TXT (required by contract §6), or
  /// * the advertised gateway port (see [_gatewayPort]) unusable.
  ///
  /// `apiPort` is the REST endpoint pairing dials; hubs that do not publish
  /// `api_port` fall back to the gateway port.
  ///
  /// Exposed statically so it is unit-testable in isolation, independent of
  /// the live Bonjour backend.
  static DiscoveredServer? serverFromRecord(BonjourRecord record) {
    final txt = record.txt;
    final serverId = txt['server_id'];
    if (serverId == null || serverId.isEmpty) return null;

    final port = _gatewayPort(txt, record.port);
    if (port == null) return null;

    return DiscoveredServer(
      hostname: record.hostname,
      ip: _withoutRootDot(record.ip),
      port: port,
      serverId: serverId,
      apiPort: _apiPort(txt) ?? port,
    );
  }
}

/// Bonjour resolves service hosts as FQDNs with a trailing root dot
/// (`hub.local.`), which the host:port validator rejects as an empty last
/// label — a hub picked from discovery then fails its own pre-filled address.
String _withoutRootDot(String host) =>
    host.endsWith('.') ? host.substring(0, host.length - 1) : host;

/// The gateway port the hub advertises: TXT `port`, else the SRV record.
///
/// Contract v1.2.1 §6 keeps two distinct endpoints in the TXT record: `port`
/// is the raw-TCP LAN gateway (it resets HTTP) and `api_port` is the REST
/// surface pairing runs against. Conflating them sends hello to the gateway.
/// A published but unusable `port` (0, a URL) means the hub mis-advertised, so
/// the record is dropped rather than dialled at a wrong endpoint.
int? _gatewayPort(Map<String, String> txt, int srvPort) {
  final advertised = txt['port'];
  if (advertised != null && advertised.isNotEmpty) {
    final parsed = int.tryParse(advertised);
    if (parsed == null || parsed < 1 || parsed > 65535) return null;
    return parsed;
  }
  return srvPort >= 1 && srvPort <= 65535 ? srvPort : null;
}

/// TXT `api_port` — the REST endpoint pairing runs against (contract v1.2.1
/// §6), null when absent, unparsable or out of range; the caller then falls
/// back to the gateway port for hubs predating the field.
int? _apiPort(Map<String, String> txt) {
  final value = txt['api_port'];
  if (value == null || value.isEmpty) return null;
  final parsed = int.tryParse(value);
  return parsed != null && parsed >= 1 && parsed <= 65535 ? parsed : null;
}

/// Production [BonjourBrowser] backed by the `bonsoir` plugin.
///
/// Resolves each found service and maps it to a [BonjourRecord]. The caller
/// ([BonjourMdns.discover]) enforces the hard deadline; this browser keeps
/// listening until cancelled or the underlying discovery stops.
class BonsoirBonjourBrowser implements BonjourBrowser {
  const BonsoirBonjourBrowser();

  @override
  Stream<BonjourRecord> browse({required Duration duration}) async* {
    final discovery = BonsoirDiscovery(type: BonjourMdns.serviceType);
    await discovery.ready;

    final controller = StreamController<BonjourRecord>();
    StreamSubscription<BonsoirDiscoveryEvent>? subscription;
    subscription = discovery.eventStream?.listen(
      (event) {
        final service = event.service;
        if (service == null) return;

        switch (event.type) {
          case BonsoirDiscoveryEventType.discoveryServiceFound:
            // The Windows backend only emits "found" (name + TXT); host/port
            // require an explicit resolve round-trip (SRV/A query). Fire and
            // forget — the resolved event below carries the results.
            unawaited(service.resolve(discovery.serviceResolver));
            return;
          case BonsoirDiscoveryEventType.discoveryServiceResolved:
            final host = service is ResolvedBonsoirService
                ? (service.host ?? service.name)
                : service.name;
            controller.add(BonjourRecord(
              hostname: service.name,
              ip: host,
              port: service.port,
              txt: Map<String, String>.from(service.attributes),
            ));
            return;
          default:
            return; // lost / stopped / txt events are irrelevant here.
        }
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
