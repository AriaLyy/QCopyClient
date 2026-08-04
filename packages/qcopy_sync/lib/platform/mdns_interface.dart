import '../domain/entities/discovered_server.dart';

/// Platform-agnostic mDNS discovery seam (Dependency Inversion).
///
/// Implementations query the QCopy Bonjour service `_qcopy._tcp.local`
/// (protocol contract §6) and return every hub found within [discover]'s
/// deadline. The default 5 s timeout comes from PRD US-P01.
///
/// qcopy_sync depends only on this abstraction, never on a host mDNS
/// framework. Each app injects a concrete implementation:
/// * macOS desktop — `MacosMdns` (Bonjour via the `bonsoir` plugin).
/// * Windows / mobile — future apps inject their own backends, reusing this
///   identical interface (Open/Closed: new platform = new implementation,
///   zero kernel change).
abstract class MdnsInterface {
  /// Returns all QCopy hubs discovered on the local network within [timeout].
  ///
  /// Contract for implementers:
  /// * The default deadline is 5 s (PRD US-P01).
  /// * Return the FULL list of hubs found so multi-hub networks can present a
  ///   selection (AC-T13-1).
  /// * When no hub is reachable or the deadline elapses, return an EMPTY list
  ///   (never throw) so the caller can fall back to the manual `host:port`
  ///   entry (AC-T13-2).
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  });
}
