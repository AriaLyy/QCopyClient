// LanMdns — the single kernel MdnsInterface implementation.
//
// Carries the discovery contract both arms used to test separately
// (AC-T13-1/2 aggregate + empty + deadline + error, AC-T33-1/3 dedupe,
// filtering and kernel-contract reuse), plus what is new: several backends
// racing in one window and the local-network entitlement gate.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/discovery/lan_mdns.dart';
import 'package:qcopy_app/platform/discovery/local_network_access.dart';
import 'package:qcopy_app/platform/discovery/mdns_discovery_repository.dart';
import 'package:qcopy_app/platform/discovery/mdns_record.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

MdnsRecord _record(String id, {String? ip, int port = 8443}) => MdnsRecord(
      hostname: 'qcopy-$id',
      ip: ip ?? '192.168.1.10',
      port: port,
      txt: {'server_id': id},
    );

class _FakeBackend implements MdnsBackend {
  _FakeBackend(this.id, {this.records = const [], this.shouldThrow = false});

  @override
  final String id;
  final List<MdnsRecord> records;
  final bool shouldThrow;

  int browseCalls = 0;

  @override
  Stream<MdnsRecord> browse({required Duration deadline}) {
    browseCalls++;
    if (shouldThrow) return Stream<MdnsRecord>.error(StateError('$id exploded'));
    return Stream<MdnsRecord>.fromIterable(records);
  }
}

/// Backend that starts and never emits or completes — forces the deadline.
class _HangingBackend implements MdnsBackend {
  @override
  String get id => 'hang';
  @override
  Stream<MdnsRecord> browse({required Duration deadline}) =>
      StreamController<MdnsRecord>().stream;
}

class _FakeAccess implements LocalNetworkAccess {
  _FakeAccess(this.result);
  final LanAccess result;
  int statusCalls = 0;
  @override
  String get id => 'fake';
  @override
  Future<LanAccess> status() async {
    statusCalls++;
    return result;
  }

  @override
  Future<LanAccess> request() async => result;
}

void main() {
  group('AC-T13-1 / AC-T33-1: discover over the backend seam', () {
    test('returns every hub a backend resolves', () async {
      final mdns = LanMdns(backends: [
        _FakeBackend('raw', records: [
          _record('a1b2c3d4e5f6a7b8'),
          _record('ffff000011112222', ip: '10.0.0.7', port: 9000),
        ])
      ]);

      final servers = await mdns.discover();

      expect(servers, hasLength(2));
      expect(servers.first.hostname, 'qcopy-a1b2c3d4e5f6a7b8');
      expect(servers.last.ip, '10.0.0.7');
      expect(servers.last.port, 9000);
    });

    test('merges records from the backends racing in the same window', () async {
      final mdns = LanMdns(backends: [
        _FakeBackend('raw', records: [_record('one')]),
        _FakeBackend('nsd', records: [_record('two', ip: '10.0.0.2')]),
      ]);

      final servers = await mdns.discover();

      expect(servers.map((s) => s.serverId), containsAll(['one', 'two']));
    });

    test('dedupes the same hub surfaced by both backends by server_id',
        () async {
      final mdns = LanMdns(backends: [
        _FakeBackend('raw', records: [_record('same', ip: '192.168.1.10')]),
        _FakeBackend('nsd', records: [_record('same', ip: '192.168.9.9')]),
      ]);

      final servers = await mdns.discover();

      expect(servers, hasLength(1));
      expect(servers.single.ip, '192.168.1.10');
    });

    test('drops records that are not a well-formed QCopy service', () async {
      final mdns = LanMdns(backends: [
        _FakeBackend('raw', records: [
          MdnsRecord(hostname: 'alien', ip: '1.2.3.4', port: 80, txt: const {}),
          _record('good'),
        ])
      ]);

      expect(await mdns.discover(), hasLength(1));
    });

    test('returns an empty list when no hub answers (AC-T13-2 fallback)',
        () async {
      final mdns = LanMdns(backends: [_FakeBackend('raw')]);
      expect(await mdns.discover(), isEmpty);
    });

    test('returns an empty list when a backend hangs past the deadline',
        () async {
      final mdns = LanMdns(backends: [_HangingBackend()]);

      final servers =
          await mdns.discover(timeout: const Duration(milliseconds: 50));

      expect(servers, isEmpty);
    });

    test('a failing backend never throws and never sinks a healthy one',
        () async {
      final mdns = LanMdns(backends: [
        _FakeBackend('raw', shouldThrow: true),
        _FakeBackend('nsd', records: [_record('survivor')]),
      ]);

      final servers = await mdns.discover();

      expect(servers.map((s) => s.serverId), ['survivor']);
    });
  });

  group('local-network entitlement gate', () {
    test('skips browsing entirely when access is not granted', () async {
      final backend = _FakeBackend('raw', records: [_record('a')]);
      final access = _FakeAccess(LanAccess.permanentlyDenied);

      final servers = await LanMdns(backends: [backend], access: access)
          .discover();

      expect(servers, isEmpty);
      expect(access.statusCalls, 1);
      expect(backend.browseCalls, 0);
    });

    test('browses once access is granted', () async {
      final backend = _FakeBackend('raw', records: [_record('a')]);

      final servers = await LanMdns(
              backends: [backend], access: _FakeAccess(LanAccess.granted))
          .discover();

      expect(servers, hasLength(1));
      expect(backend.browseCalls, 1);
    });
  });

  group('AC-T33-3: kernel-contract reuse', () {
    test('LanMdns satisfies the kernel MdnsInterface', () {
      expect(LanMdns(backends: [_FakeBackend('raw')]), isA<MdnsInterface>());
    });

    test('MdnsDiscoveryRepository satisfies and delegates to the kernel seams',
        () async {
      final repository = MdnsDiscoveryRepository(mdns: LanMdns(backends: [
        _FakeBackend('raw', records: [_record('a1b2c3d4e5f6a7b8')])
      ]));

      expect(repository, isA<DiscoveryRepository>());
      final servers = await repository.discover();
      expect(servers.single.hostname, 'qcopy-a1b2c3d4e5f6a7b8');
    });
  });
}
