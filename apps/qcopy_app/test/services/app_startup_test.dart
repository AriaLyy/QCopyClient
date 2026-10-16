// T-37 (AC-T37-W6): startup coordinator tests.
//
// The coordinator is the heart of the live device link: it loads the persisted
// pairing material (device_id + hub address), decides paired vs unpaired and
// — when paired — opens the local store and hands the wiring everything it
// needs to activate the resident services. Pure Dart; every collaborator is
// injected so no platform channel is touched on the host VM.

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/app_startup.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _FakeLocalStore implements LocalStore {
  int closeCalls = 0;

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async => [];

  @override
  Future<void> upsert(RecentItem record) async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<void> close() async {
    closeCalls++;
  }
}

void main() {
  group('AC-T37-W6 AppStartupCoordinator.bootstrap', () {
    test('reports unpaired when no device_id was persisted', () async {
      var opened = 0;
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => null,
        readHubAddress: () async => '192.168.1.10:8443',
        openLocalStore: () async {
          opened++;
          return _FakeLocalStore();
        },
      );

      final result = await coordinator.bootstrap();

      expect(result.paired, isFalse);
      expect(result.credentials, isNull);
      expect(result.localStore, isNull);
      expect(opened, 0, reason: 'unpaired must not touch persistence');
    });

    test('reports unpaired when no hub address was persisted', () async {
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => null,
        openLocalStore: () async => _FakeLocalStore(),
      );

      final result = await coordinator.bootstrap();

      expect(result.paired, isFalse);
    });

    test('a malformed stored hub address degrades to unpaired (no crash)',
        () async {
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => 'not a host:port!',
        openLocalStore: () async => _FakeLocalStore(),
      );

      final result = await coordinator.bootstrap();

      expect(result.paired, isFalse);
    });

    test('paired material resolves config + the opened local store',
        () async {
      final store = _FakeLocalStore();
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => '192.168.1.10:8443',
        openLocalStore: () async => store,
      );

      final result = await coordinator.bootstrap();

      expect(result.paired, isTrue);
      final creds = result.credentials!;
      expect(creds.deviceId, 'device-1');
      expect(creds.host, '192.168.1.10');
      expect(creds.port, 8443);
      expect(result.localStore, same(store));
    });

    test('a bracketed IPv6 hub address parses host without brackets',
        () async {
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => '[2001:db8::1]:9000',
        openLocalStore: () async => _FakeLocalStore(),
      );

      final result = await coordinator.bootstrap();

      expect(result.paired, isTrue);
      expect(result.credentials!.host, '2001:db8::1');
      expect(result.credentials!.port, 9000);
    });
  });

  group('REST address in the bootstrap (dual-port pairing record)', () {
    test('carries the stored REST endpoint into the credentials', () async {
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => '192.168.1.10:9443',
        readRestAddress: () async => '192.168.1.10:8443',
        openLocalStore: () async => _FakeLocalStore(),
      );

      final creds = (await coordinator.bootstrap()).credentials!;
      // Session dials the gateway; file transfer uses the REST record.
      expect(creds.host, '192.168.1.10');
      expect(creds.port, 9443);
      expect(creds.restHost, '192.168.1.10');
      expect(creds.restPort, 8443);
    });

    test('a device paired before the REST record existed still bootstraps',
        () async {
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => '192.168.1.10:9443',
        openLocalStore: () async => _FakeLocalStore(),
      );

      final result = await coordinator.bootstrap();
      // Missing REST must NOT downgrade an otherwise paired device — the
      // config falls back to the contract default port instead.
      expect(result.paired, isTrue);
      expect(result.credentials!.restPort, isNull);
    });

    test('a corrupt REST record is ignored rather than fatal', () async {
      final coordinator = AppStartupCoordinator(
        readDeviceId: () async => 'device-1',
        readHubAddress: () async => '192.168.1.10:9443',
        readRestAddress: () async => 'not-an-address',
        openLocalStore: () async => _FakeLocalStore(),
      );

      final result = await coordinator.bootstrap();
      expect(result.paired, isTrue);
      expect(result.credentials!.restHost, isNull);
    });
  });

  group('AC-T37-W6 parseHubAddress', () {
    test('parses an IPv4 host:port', () {
      expect(parseHubAddress('192.168.1.10:8443'),
          isA<HubAddress>().having((a) => a.host, 'host', '192.168.1.10')
              .having((a) => a.port, 'port', 8443));
    });

    test('parses a DNS hostname', () {
      final parsed = parseHubAddress('hub.lan:8443');
      expect(parsed!.host, 'hub.lan');
      expect(parsed.port, 8443);
    });

    test('parses a bracketed IPv6 literal', () {
      final parsed = parseHubAddress('[fe80::1]:8443');
      expect(parsed!.host, 'fe80::1');
      expect(parsed.port, 8443);
    });

    test('parses a scheme-prefixed REST record (http dev hub)', () {
      final parsed = parseHubAddress('http://192.168.50.210:19444');
      expect(parsed!.host, '192.168.50.210');
      expect(parsed.port, 19444);
      expect(parsed.scheme, 'http');
    });

    test('parses an https prefix and uppercases are normalized', () {
      final parsed = parseHubAddress('HTTPS://hub.lan:8443');
      expect(parsed!.host, 'hub.lan');
      expect(parsed.scheme, 'https');
    });

    test('a bare record carries no scheme', () {
      expect(parseHubAddress('hub.lan:8443')!.scheme, isNull);
    });

    test('rejects an unknown scheme', () {
      expect(parseHubAddress('ftp://hub.lan:8443'), isNull);
    });

    test('rejects a missing port', () {
      expect(parseHubAddress('192.168.1.10'), isNull);
    });

    test('rejects an out-of-range port', () {
      expect(parseHubAddress('192.168.1.10:70000'), isNull);
    });

    test('rejects an empty host', () {
      expect(parseHubAddress(':8443'), isNull);
    });

    test('rejects an unbracketed IPv6 literal (ambiguous form)', () {
      expect(parseHubAddress('fe80::1:8443'), isNull);
    });
  });
}
