// Hub version probe (设置页/配对卡显示 hub 版本): pure-classification tests
// over the injected HTTP seam — no Dio, no sockets. The probe must answer
// with the hub's software version string (`/api/healthz` → `version`) or
// null, and null is the answer for EVERY failure shape: non-200, missing /
// empty / non-string field, transport error. UI renders '—' for null.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/hub_version_probe.dart';

void main() {
  group('HubVersionProbe', () {
    test('GETs {rest}/api/healthz and returns the version string on 200',
        () async {
      final uris = <Uri>[];
      final probe = HubVersionProbe(get: (uri) async {
        uris.add(uri);
        return (
          statusCode: 200,
          body: <String, Object?>{'status': 'ok', 'version': '0.1.0'},
        );
      });

      final version = await probe.fetch(
        const (scheme: 'http', host: '192.168.1.10', port: 8787),
      );

      expect(version, '0.1.0');
      expect(uris, hasLength(1));
      expect(uris.single.scheme, 'http');
      expect(uris.single.host, '192.168.1.10');
      expect(uris.single.port, 8787);
      expect(uris.single.path, '/api/healthz');
    });

    test('a non-200 status is null (healthz answered but not ok)', () async {
      final probe = HubVersionProbe(get: (uri) async {
        return (
          statusCode: 404,
          body: <String, Object?>{'error': 'not found'},
        );
      });

      final version = await probe.fetch(
        const (scheme: 'https', host: 'hub.lan', port: 8443),
      );

      expect(version, isNull);
    });

    test('a missing / empty / non-string version field is null', () async {
      Future<String?> run(Object? body) {
        final probe = HubVersionProbe(
          get: (uri) async => (statusCode: 200, body: body),
        );
        return probe.fetch(
          const (scheme: 'http', host: 'hub.lan', port: 8443),
        );
      }

      expect(await run(<String, Object?>{'status': 'ok'}), isNull,
          reason: 'version key missing');
      expect(await run(<String, Object?>{'version': ''}), isNull,
          reason: 'empty version string');
      expect(await run(<String, Object?>{'version': 3}), isNull,
          reason: 'non-string version');
      expect(await run('not a map'), isNull, reason: 'non-map body');
      expect(await run(null), isNull, reason: 'null body');
    });

    test('a transport error is null (hub unreachable is not a crash)',
        () async {
      final probe = HubVersionProbe(get: (uri) async {
        throw Exception('connection refused');
      });

      final version = await probe.fetch(
        const (scheme: 'http', host: '203.0.113.9', port: 8787),
      );

      expect(version, isNull);
    });
  });
}
