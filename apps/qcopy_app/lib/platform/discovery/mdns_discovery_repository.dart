/// Thin bridge from the app-side [MdnsBackend] discovery to the kernel
/// [DiscoveryRepository] seam.
///
/// The pairing UI depends on the kernel domain abstraction; this keeps the
/// delegation in one place for every host.
library;

import 'package:qcopy_sync/qcopy_sync.dart';

class MdnsDiscoveryRepository implements DiscoveryRepository {
  final MdnsInterface _mdns;

  MdnsDiscoveryRepository({required MdnsInterface mdns}) : _mdns = mdns;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) =>
      _mdns.discover(timeout: timeout);
}
