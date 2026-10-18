/// Host-framework-agnostic mDNS record + the per-host browse seam.
///
/// Every host (Windows/macOS Bonjour, Android system NSD, Android raw-socket
/// mDNS, iOS NSD later) produces the *same* [MdnsRecord] shape, so the
/// record -> `DiscoveredServer` mapping exists exactly once
/// (`mdns_record_mapper.dart`) and only the transport differs.
library;

/// One resolved `_qcopy._tcp.local` service, already decoded into the fields
/// the mapper needs.
class MdnsRecord {
  /// Service instance name (e.g. `qcopy-2a343f7cd6b5df87`).
  final String hostname;

  /// Reachable address (IP literal or `.local` hostname).
  final String ip;

  /// Port from the SRV record.
  final int port;

  /// Decoded TXT record key/value pairs (contract §6).
  final Map<String, String> txt;

  const MdnsRecord({
    required this.hostname,
    required this.ip,
    required this.port,
    required this.txt,
  });
}

/// A concrete discovery transport for one host.
///
/// Implementations emit records as they resolve and complete when their own
/// window closes; `LanMdns` enforces the hard deadline and cancels the stream,
/// so a backend that never completes is still bounded.
abstract class MdnsBackend {
  /// Stable name used in discovery logs (`raw`, `nsd`, `bonjour`, ...).
  String get id;

  /// Emits resolved `_qcopy._tcp.local` services. [deadline] is informational
  /// — the caller owns the hard timeout.
  Stream<MdnsRecord> browse({required Duration deadline});
}
