import '../entities/discovered_server.dart';

/// Domain-facing server-discovery contract.
///
/// In Clean Architecture the domain layer owns the repository interface; the
/// data layer provides the implementation that delegates to the injected
/// [MdnsInterface] from `package:qcopy_sync/platform/`. Pairing use-cases
/// (T-14) depend on this abstraction so the domain never reaches across into
/// platform code.
///
/// Note (T-13 scope): only the abstract contract is declared here. The
/// data-layer bridge implementation (`MdnsDiscoveryRepository implements
/// DiscoveryRepository`, wrapping `MdnsInterface`) lands together with the
/// first consuming use-case (T-14), tracked as a T-13 leftover item.
abstract class DiscoveryRepository {
  /// Returns all QCopy hubs discovered within [timeout] (default 5 s).
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  });
}
