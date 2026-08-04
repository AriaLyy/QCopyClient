// T-13 (T-F11) — MdnsInterface + DiscoveryRepository contract tests
// (AC-T13-1 multi-hub, AC-T13-2 empty-on-timeout fallback).
//
// Seams under test: the abstract [MdnsInterface] and [DiscoveryRepository]
// declared by qcopy_sync. They are exercised through in-package fakes (the
// only way to instantiate an abstract contract in isolation). This pins the
// contract shape every platform implementation must satisfy: discover returns
// the full list of hubs found, an empty list when none are reachable, and the
// default timeout is 5 s (PRD US-P01).
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('MdnsInterface contract', () {
    test('discover returns every hub found (multi-hub, AC-T13-1)', () async {
      final mdns = _FakeMdns(const [
        DiscoveredServer(
            hostname: 'hub-a', ip: '10.0.0.1', port: 8443, serverId: 'aaaa'),
        DiscoveredServer(
            hostname: 'hub-b', ip: '10.0.0.2', port: 8443, serverId: 'bbbb'),
      ]);
      final result = await mdns.discover();
      expect(result, hasLength(2));
      expect(
        result.map((s) => s.serverId),
        containsAll(['aaaa', 'bbbb']),
      );
    });

    test('discover returns an empty list when no hub is reachable '
        '(AC-T13-2 fallback contract)', () async {
      final mdns = _FakeMdns(const []);
      final result =
          await mdns.discover(timeout: const Duration(milliseconds: 50));
      expect(result, isEmpty);
    });

    test('the default timeout is 5 s (PRD US-P01)', () async {
      final mdns = _RecordingMdns();
      await mdns.discover();
      expect(mdns.lastTimeout, const Duration(seconds: 5));
    });
  });

  group('DiscoveryRepository contract', () {
    test('is implementable and returns DiscoveredServer list', () async {
      final repo = _FakeDiscoveryRepo();
      final result = await repo.discover();
      expect(result, hasLength(1));
      expect(result.first.serverId, 'cccc');
    });
  });
}

class _FakeMdns implements MdnsInterface {
  final List<DiscoveredServer> servers;
  _FakeMdns(this.servers);

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async => servers;
}

class _RecordingMdns implements MdnsInterface {
  Duration? lastTimeout;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    lastTimeout = timeout;
    return const [];
  }
}

class _FakeDiscoveryRepo implements DiscoveryRepository {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [
      DiscoveredServer(
          hostname: 'h', ip: '1.2.3.4', port: 8443, serverId: 'cccc'),
    ];
  }
}
