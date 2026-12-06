// Hub software version probe (设置页关于组 + 桌面配对卡的「中枢版本」).
//
// The hub publishes its version as the `version` string of the
// unauthenticated `GET /api/healthz` reply (`crates/api/src/routes/health.rs`,
// fed from `CARGO_PKG_VERSION`). This probe fetches that reply through the
// injected HTTP seam and classifies the outcome to exactly two answers: the
// version string, or null. Null covers EVERY failure shape — non-200, a
// missing/empty/non-string field, a transport error — because the UI renders
// '—' for null and a version row must never crash a surface (progressive
// degradation, same spirit as TcpConnectionTester).
library;

/// HTTP seam: one GET that returns the status code and the decoded body, or
/// throws on a transport error. Production wraps the pinned
/// [fileHttpDioProvider] Dio (the hub serves a self-signed certificate, so
/// the default trust chain would reject it).
typedef HubHealthGet =
    Future<({int statusCode, Object? body})> Function(Uri uri);

/// Probes the hub's software version over its REST health endpoint.
class HubVersionProbe {
  /// Creates a probe. [get] is the HTTP seam; tests inject a double.
  const HubVersionProbe({required HubHealthGet get}) : _get = get;

  final HubHealthGet _get;

  /// Fetches `{endpoint}/api/healthz` and answers the hub version, or null
  /// when anything about the reply is not a clean version string.
  Future<String?> fetch(
    ({String scheme, String host, int port}) endpoint,
  ) async {
    final uri = Uri(
      scheme: endpoint.scheme,
      host: endpoint.host,
      port: endpoint.port,
      path: '/api/healthz',
    );
    try {
      final reply = await _get(uri);
      if (reply.statusCode != 200) return null;
      final body = reply.body;
      if (body is! Map) return null;
      final version = body['version'];
      if (version is String && version.trim().isNotEmpty) {
        return version.trim();
      }
      return null;
    } on Object {
      return null;
    }
  }
}
