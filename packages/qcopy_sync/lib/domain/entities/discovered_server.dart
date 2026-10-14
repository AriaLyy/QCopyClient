/// A QCopy hub discovered on the local network via mDNS.
///
/// Carries the four fields the discovery contract requires the terminal to
/// surface (protocol contract §6 / PRD US-P01):
///
/// * [hostname] — the Bonjour service instance name, e.g. `QCopy-a1b2c3d4`
///   (contract A4: `"QCopy-{server_id first 8 hex chars}"`).
/// * [ip] — a reachable address for the hub (IPv4/IPv6 literal or hostname).
///   Best-effort: Bonjour resolution may surface a `.local` hostname here when
///   no raw IP is available.
/// * [port] — the REST/WS port advertised in the service TXT (`port`).
/// * [serverId] — the stable 16-hex-char hub identifier from the TXT record
///   (contract A3: `hex(sha256(server_key))[:16]`).
///
/// This is an immutable value object: equality and hashing cover all four
/// fields so consumers can deduplicate / let users pick among multiple hubs.
class DiscoveredServer {
  /// Bonjour service instance name (human-readable hub name).
  final String hostname;

  /// Reachable address of the hub (IP literal or `.local` hostname).
  final String ip;

  /// Gateway port advertised in the service TXT record ("port").
  final int port;

  /// REST endpoint (hello/complete pairing) from the TXT "api_port" record;
  /// falls back to [port] on hubs that do not advertise it.
  final int? apiPort;

  /// Stable 16-hex-char hub identifier (`hex(sha256(server_key))[:16]`).
  final String serverId;

  const DiscoveredServer({
    required this.hostname,
    required this.ip,
    required this.port,
    required this.serverId,
    this.apiPort,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredServer &&
          hostname == other.hostname &&
          ip == other.ip &&
          port == other.port &&
          serverId == other.serverId;

  @override
  int get hashCode => Object.hash(hostname, ip, port, serverId);

  @override
  String toString() =>
      'DiscoveredServer(hostname: $hostname, ip: $ip, port: $port, '
      'serverId: $serverId)';
}
