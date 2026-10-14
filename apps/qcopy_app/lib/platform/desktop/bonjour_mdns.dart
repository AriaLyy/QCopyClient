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
  /// * a `port` TXT that is absent AND the SRV port is out of range, or
  /// * a `port` TXT present but not a valid 1..65535 integer.
  ///
  /// Exposed statically so it is unit-testable in isolation, independent of
  /// the live Bonjour backend.
  static DiscoveredServer? serverFromRecord(BonjourRecord record) {
    final txt = record.txt;
    final serverId = txt['server_id'];
    if (serverId == null || serverId.isEmpty) return null;

    final portTxt = txt['port'];
    final int port;
    if (portTxt != null && portTxt.isNotEmpty) {
      final parsed = int.tryParse(portTxt);
      if (parsed == null || parsed < 1 || parsed > 65535) return null;
      port = parsed;
    } else {
      if (record.port < 1 || record.port > 65535) return null;
      port = record.port;
    }

    // v1.2.1 §6: api_port carries the REST endpoint (pairing hello/complete);
    // fall back to the gateway port for hubs that do not advertise it.
    final apiPortTxt = txt['api_port'];
    int? apiPort;
    if (apiPortTxt != null && apiPortTxt.isNotEmpty) {
      apiPort = int.tryParse(apiPortTxt);
    }
    return DiscoveredServer(
      hostname: record.hostname,
      ip: record.ip,
      port: port,
      serverId: serverId,
      apiPort: apiPort ?? port,
    );
  }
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
