/// Raw-socket mDNS discovery backend — the host without a usable system
/// responder path.
///
/// Runs the mDNS exchange on the app's own sockets: the multicast group join is
/// ours (`WifiManager.MulticastLock`, whose platform failure is logged rather
/// than swallowed), and the query/answer flow is the flutter-team
/// `multicast_dns` client. No system NSD is involved, which is what makes this
/// backend a genuinely different hypothesis from [BonsoirBackend] rather than a
/// re-implementation of it.
///
/// Measured shape of a QCopy answer (verified against a live hub off-device):
/// one ~204 B aggregate reply carries PTR + SRV + TXT + A together, so the
/// follow-up SRV/TXT/A lookups resolve out of the client's cache instead of
/// needing another round trip.
library;

import 'dart:async';
import 'dart:io';

import 'package:multicast_dns/multicast_dns.dart';
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/platform/mobile/multicast_lock.dart';

import '../mdns_record.dart';
import '../mdns_record_mapper.dart';

/// Socket-layer seam over [MDnsClient] so tests can feed canned records
/// without opening real ports.
abstract class RawMdnsClient {
  /// Starts the client (binds the mDNS sockets and joins the groups).
  Future<void> start();

  /// PTR query: service type -> instance full names.
  Stream<PtrResourceRecord> lookupPtr(String serviceType,
      {required Duration timeout});

  /// SRV query: instance full name -> target host + port.
  Stream<SrvResourceRecord> lookupSrv(String instanceFullName,
      {required Duration timeout});

  /// TXT query: instance full name -> raw text record.
  Stream<TxtResourceRecord> lookupTxt(String instanceFullName,
      {required Duration timeout});

  /// A query: target host -> IPv4 address.
  Stream<IPAddressResourceRecord> lookupAddressIPv4(String target,
      {required Duration timeout});

  /// Stops the client and releases the sockets.
  Future<void> stop();
}

/// Production [RawMdnsClient] over the flutter-team `multicast_dns` package.
class ProductionRawMdnsClient implements RawMdnsClient {
  static const String _tag = 'mdns.raw';

  final MDnsClient _client = MDnsClient(
    rawDatagramSocketFactory: _bindWithReusePortFallback,
  );

  @override
  Future<void> start() => _client.start();

  /// `MDnsClient` hard-codes `reusePort: true`, which Dart rejects on some
  /// hosts (`SocketException errno=10042`, measured on Windows). SO_REUSEPORT
  /// is what lets us co-bind 5353 with the system responder, so it is tried
  /// first; a host that refuses it still gets a working listener socket.
  static Future<RawDatagramSocket> _bindWithReusePortFallback(
    dynamic host,
    int port, {
    bool reuseAddress = true,
    bool reusePort = false,
    int ttl = 1,
  }) async {
    try {
      return await RawDatagramSocket.bind(host, port,
          reuseAddress: reuseAddress, reusePort: true, ttl: 255);
    } on SocketException catch (e) {
      logPipeline(_tag, 'reusePort bind failed (${e.osError?.errorCode}), '
          'retrying without it');
      return await RawDatagramSocket.bind(host, port,
          reuseAddress: reuseAddress, ttl: 255);
    }
  }

  @override
  Stream<PtrResourceRecord> lookupPtr(String serviceType,
          {required Duration timeout}) =>
      _client.lookup<PtrResourceRecord>(
          ResourceRecordQuery.serverPointer(serviceType),
          timeout: timeout);

  @override
  Stream<SrvResourceRecord> lookupSrv(String instanceFullName,
          {required Duration timeout}) =>
      _client.lookup<SrvResourceRecord>(
          ResourceRecordQuery.service(instanceFullName),
          timeout: timeout);

  @override
  Stream<TxtResourceRecord> lookupTxt(String instanceFullName,
          {required Duration timeout}) =>
      _client.lookup<TxtResourceRecord>(
          ResourceRecordQuery.text(instanceFullName),
          timeout: timeout);

  @override
  Stream<IPAddressResourceRecord> lookupAddressIPv4(String target,
          {required Duration timeout}) =>
      _client.lookup<IPAddressResourceRecord>(
          ResourceRecordQuery.addressIPv4(target),
          timeout: timeout);

  @override
  Future<void> stop() async => _client.stop();
}

/// [MdnsBackend] speaking mDNS from the app's own sockets.
class RawMdnsBackend implements MdnsBackend {
  static const String _tag = 'mdns.raw';

  /// Per-record resolution budget — the browse window is bounded by
  /// [LanMdns]; these keep one silent hub from starving the others.
  static const Duration _resolveTimeout = Duration(seconds: 2);

  final RawMdnsClient Function() _clientFactory;
  final MulticastLock _lock;

  const RawMdnsBackend({
    RawMdnsClient Function()? clientFactory,
    MulticastLock? lock,
  })  : _clientFactory = clientFactory ?? ProductionRawMdnsClient.new,
        _lock = lock ?? const PlatformMulticastLock();

  @override
  String get id => 'raw';

  @override
  Stream<MdnsRecord> browse({required Duration deadline}) async* {
    final client = _clientFactory();
    final locked = await _lock.acquire();
    logPipeline(_tag,
        'multicastLock=$locked interfaces=${await _interfaces()}');
    try {
      await client.start();
      await for (final ptr
          in client.lookupPtr(mdnsServiceType, timeout: deadline)) {
        final instanceFqn = ptr.domainName;
        final srv =
            await _first(client.lookupSrv(instanceFqn, timeout: _resolveTimeout));
        final txtRecord =
            await _first(client.lookupTxt(instanceFqn, timeout: _resolveTimeout));
        final addressRecord = srv == null
            ? null
            : await _first(client.lookupAddressIPv4(srv.target,
                timeout: _resolveTimeout));
        logPipeline(
          _tag,
          'instance=$instanceFqn '
          'srv=${srv == null ? '<null>' : '${srv.target}:${srv.port}'} '
          'ip=${addressRecord?.address.address ?? '<unresolved>'}',
        );
        yield MdnsRecord(
          hostname: instanceFqn,
          ip: addressRecord?.address.address ?? srv?.target ?? '',
          port: srv?.port ?? 0,
          txt: parseTxtRecord(txtRecord?.text),
        );
      }
    } finally {
      logPipeline(_tag, 'browse finished, stopping client + releasing lock');
      await client.stop();
      await _lock.release();
    }
  }

  /// First record of a lookup stream, or null on timeout/empty/error.
  static Future<T?> _first<T>(Stream<T> stream) async {
    try {
      return await stream.first;
    } catch (_) {
      // Timeout (no record) or stream error: treated as "unresolved".
      return null;
    }
  }

  /// IPv4 interfaces the multicast join will target — the first thing to check
  /// when a host reports "no answer" (wrong/absent WLAN interface here means
  /// the query never leaves the phone).
  static Future<String> _interfaces() async {
    try {
      final list = await NetworkInterface.list(
          includeLinkLocal: true,
          includeLoopback: true,
          type: InternetAddressType.IPv4);
      return list
          .map((i) => '${i.name}:${i.addresses.map((a) => a.address).join(",")}')
          .join(' ');
    } catch (e) {
      return 'unavailable ($e)';
    }
  }
}

/// Decodes TXT RDATA into key/value pairs. mDNS TXT is a sequence of
/// length-prefixed `key=value` strings; `multicast_dns` hands the decoded text
/// over with separators that vary by responder, so all common ones are
/// accepted.
Map<String, String> parseTxtRecord(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  final out = <String, String>{};
  for (final entry in raw.split(RegExp(r'[\x00\n;]'))) {
    final eq = entry.indexOf('=');
    if (eq > 0) {
      out[entry.substring(0, eq)] = entry.substring(eq + 1);
    } else if (entry.isNotEmpty) {
      out[entry] = '';
    }
  }
  return out;
}
