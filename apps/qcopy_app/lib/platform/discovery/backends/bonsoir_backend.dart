/// System-responder backend: mDNS browse through the `bonsoir` plugin.
///
/// One implementation for every host that has an OS mDNS daemon — macOS
/// Bonjour, Windows Bonjour, Android NsdManager, and iOS NSD when that arm
/// lands. The only per-host quirk is that the Windows backend reports
/// `found` without host/port, so an explicit resolve round-trip is issued
/// there; that call is a no-op-adjacent on the other hosts, so it stays in the
/// single implementation rather than being forked per platform.
library;

import 'dart:async';

import 'package:bonsoir/bonsoir.dart';

import '../mdns_record.dart';
import '../mdns_record_mapper.dart';

/// [MdnsBackend] over `bonsoir`'s system discovery.
class BonsoirBackend implements MdnsBackend {
  final String _id;

  /// [id] names this backend in the `mdns.discover` counters; the mobile arm
  /// passes `nsd` when it races against the raw-socket backend.
  const BonsoirBackend({String id = 'bonsoir'}) : _id = id;

  @override
  String get id => _id;

  @override
  Stream<MdnsRecord> browse({required Duration deadline}) async* {
    final discovery = BonsoirDiscovery(type: mdnsServiceType);
    await discovery.ready;

    final controller = StreamController<MdnsRecord>();
    StreamSubscription<BonsoirDiscoveryEvent>? subscription;
    subscription = discovery.eventStream?.listen((event) {
      final service = event.service;
      if (event.type == BonsoirDiscoveryEventType.discoveryServiceFound &&
          service != null) {
        // Windows reports found with name + TXT only; host/port need a
        // resolve round-trip whose event lands below.
        unawaited(service.resolve(discovery.serviceResolver));
        return;
      }
      if (event.type !=
              BonsoirDiscoveryEventType.discoveryServiceResolved ||
          service == null) {
        return;
      }
      final host = service is ResolvedBonsoirService
          ? (service.host ?? service.name)
          : service.name;
      controller.add(MdnsRecord(
        hostname: service.name,
        ip: host,
        port: service.port,
        txt: Map<String, String>.from(service.attributes),
      ));
    }, onError: (Object error, StackTrace stack) {
      if (!controller.isClosed) controller.addError(error, stack);
    }, onDone: controller.close);

    try {
      await discovery.start();
      yield* controller.stream;
    } finally {
      await subscription?.cancel();
      if (!discovery.isStopped) await discovery.stop();
    }
  }
}
