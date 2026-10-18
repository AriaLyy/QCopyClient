/// The one kernel `MdnsInterface` implementation shared by every host.
///
/// It owns everything that is not transport-specific — the local-network
/// entitlement gate, the hard deadline, `server_id` dedupe, the never-throw
/// contract, and the per-backend counters that make a silent failure legible —
/// while each [MdnsBackend] only turns its host's mDNS into [MdnsRecord]s.
library;

import 'dart:async';

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

import 'local_network_access.dart';
import 'mdns_record.dart';
import 'mdns_record_mapper.dart';

/// One or more [MdnsBackend]s behind the kernel discovery contract.
///
/// Contract (kernel `MdnsInterface` doc / PRD US-P01):
/// * returns the FULL hub list within the deadline,
/// * returns an EMPTY list on no-hub / timeout / denied local-network access /
///   backend failure — never throws — so the manual fallback stays reachable
///   (AC-T13-2).
class LanMdns implements MdnsInterface {
  static const String _tag = 'mdns.discover';

  final List<MdnsBackend> _backends;
  final LocalNetworkAccess _access;

  /// [backends] run concurrently when more than one is given — that is how the
  /// Android arms get measured against each other instead of being guessed
  /// apart. [access] defaults to [AlwaysGrantedLocalNetwork] (desktop hosts).
  LanMdns({
    required List<MdnsBackend> backends,
    LocalNetworkAccess? access,
  })  : assert(backends.isNotEmpty, 'LanMdns needs at least one backend'),
        _backends = List<MdnsBackend>.unmodifiable(backends),
        _access = access ?? const AlwaysGrantedLocalNetwork();

  /// Backend names this instance races, for logs and for asserting the
  /// per-host wiring in DI tests.
  List<String> get backendIds => _backends.map((b) => b.id).toList();

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final results = <DiscoveredServer>[];
    final seenServerIds = <String>{};
    final emitted = <String, int>{for (final b in _backends) b.id: 0};
    final failures = <String, Object>{};
    final subscriptions = <StreamSubscription<MdnsRecord>>[];
    final merged = StreamController<MdnsRecord>();

    try {
      final access = await _access.status();
      if (!access.isGranted) {
        logPipeline(_tag, 'local network access=$access, skipping browse');
        return results;
      }

      for (final backend in _backends) {
        subscriptions.add(backend.browse(deadline: timeout).listen(
          (record) {
            emitted[backend.id] = (emitted[backend.id] ?? 0) + 1;
            if (!merged.isClosed) merged.add(record);
          },
          onError: (Object error, StackTrace _) =>
              failures[backend.id] = error,
        ));
      }
      // Merged completes when every backend's window has closed. Each
      // asFuture is neutralised: a backend error belongs in `failures`, not
      // in a detached future nobody awaits.
      unawaited(Future.wait<void>(subscriptions
              .map((s) => s.asFuture<void>().catchError((_) {}))
              .toList())
          .whenComplete(merged.close));

      await for (final record in merged.stream
          .timeout(timeout, onTimeout: (sink) => sink.close())) {
        final server = serverFromMdnsRecord(record);
        if (server == null) {
          logPipeline(_tag, 'dropped non-QCopy record ${record.hostname}');
          continue;
        }
        if (seenServerIds.add(server.serverId)) results.add(server);
      }
    } catch (e, st) {
      // Best-effort by design — but never silently: the empty list keeps the
      // manual fallback reachable, this log keeps the reason inspectable.
      logPipelineError(_tag, e, st);
    } finally {
      for (final s in subscriptions) {
        await s.cancel();
      }
      // Not awaited: with no listener attached (the access-denied path never
      // subscribes), a single-subscription controller's close future only
      // completes once somebody listens.
      unawaited(merged.close());
      logPipeline(
        _tag,
        'hubs=${results.length} ${emitted.entries.map((e) => '${e.key}=${e.value}').join(' ')}'
        '${failures.isEmpty ? '' : ' failed=${failures.entries.map((e) => "${e.key}: ${e.value}")}'}',
      );
    }
    return results;
  }
}
