/// The single TXT-record -> `DiscoveredServer` mapping shared by every host.
///
/// Windows/macOS (Bonjour), Android (system NSD and the raw-socket browser) and
/// iOS all decode the same `_qcopy._tcp.local` advertisement, so the contract
/// rules below live here once instead of per arm. Protocol contract §6 /
/// v1.2.1.
library;

import 'package:qcopy_sync/qcopy_sync.dart';

import 'mdns_record.dart';

/// QCopy service type advertised on the LAN (protocol contract §6).
///
/// The `.local` suffix is added by each transport: NSD/Bonjour APIs take the
/// bare `_qcopy._tcp`, and the raw mDNS query encoder appends it too.
const String mdnsServiceType = '_qcopy._tcp';

/// Maps a discovered record onto a [DiscoveredServer], or `null` when the
/// record is not a well-formed QCopy service:
/// * missing/empty `server_id` TXT (required by contract §6), or
/// * the advertised gateway port (see [_gatewayPort]) unusable.
///
/// `apiPort` is the REST endpoint pairing dials; hubs that do not publish
/// `api_port` fall back to the gateway port.
DiscoveredServer? serverFromMdnsRecord(MdnsRecord record) {
  final txt = record.txt;
  final serverId = txt['server_id'];
  if (serverId == null || serverId.isEmpty) return null;

  final port = _gatewayPort(txt, record.port);
  if (port == null) return null;

  return DiscoveredServer(
    hostname: record.hostname,
    ip: _withoutRootDot(record.ip),
    port: port,
    apiPort: _apiPort(txt) ?? port,
    serverId: serverId,
  );
}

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

/// Resolvers hand back FQDNs with a trailing root dot (`hub.local.`), which is
/// not a diallable host string.
String _withoutRootDot(String host) =>
    host.endsWith('.') ? host.substring(0, host.length - 1) : host;
