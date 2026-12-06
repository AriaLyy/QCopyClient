// Hub info seams (设置页关于组 + 桌面配对卡显示 hub 版本).
//
// The hub publishes its software version on the unauthenticated
// `GET /api/healthz` (health.rs, `CARGO_PKG_VERSION`) — no protocol change.
// This file adapts that endpoint to the app's provider graph:
//   * [hubVersionProbeProvider] — the probe over the shared pinned REST Dio
//     (the hub serves a self-signed certificate; the default trust chain
//     would reject it).
//   * [hubVersionProvider] — the UI answer: the version string or null.
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/share_providers.dart'
    show fileHttpDioProvider;
import 'package:qcopy_app/core/di/sync_providers.dart'
    show loadedSessionConfigProvider;
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_app/services/hub_version_probe.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show ConnectionState;

/// The probe backed by the shared pinned REST client. A Dio reply with a
/// response (any status) is handed to the probe as data — the probe owns the
/// 200-or-null classification; a transport error propagates and the probe
/// answers null.
final hubVersionProbeProvider = Provider<HubVersionProbe>((ref) {
  final dio = ref.watch(fileHttpDioProvider);
  return HubVersionProbe(get: (uri) async {
    try {
      final res = await dio.getUri<dynamic>(uri);
      return (statusCode: res.statusCode ?? 0, body: res.data);
    } on DioException catch (error) {
      final res = error.response;
      if (res != null) {
        return (statusCode: res.statusCode ?? 0, body: res.data);
      }
      rethrow;
    }
  });
});

/// The paired hub's software version, or null while there is no confident
/// answer: unpaired, not online yet, or the probe failed. UI renders '—'.
///
/// Gated on the live connection status (fetch only once the session is
/// online): a hub upgrade shows after the next reconnect — no app restart —
/// and any container still on the kernel placeholder stream (tests, offline
/// desktops) answers null without dialing anything.
final hubVersionProvider = FutureProvider<String?>((ref) async {
  final config = ref.watch(loadedSessionConfigProvider);
  if (config == null) return null;
  final status = ref.watch(liveConnectionStatusProvider).valueOrNull;
  if (status == null || status.state != ConnectionState.online) return null;
  return ref.watch(hubVersionProbeProvider).fetch(config.restEndpoint);
});
