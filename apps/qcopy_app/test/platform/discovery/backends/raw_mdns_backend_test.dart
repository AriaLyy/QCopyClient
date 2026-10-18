// RawMdnsBackend — the Android own-socket mDNS transport.
//
// Untested before the discovery layer converged. These cases pin the
// PTR -> SRV/TXT/A resolution chain (whose real shape was measured against a
// live hub: one aggregate answer carries all four records), the TXT decoding,
// and the MulticastLock handshake that a silent failure used to hide.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:multicast_dns/multicast_dns.dart';
import 'package:qcopy_app/platform/discovery/backends/raw_mdns_backend.dart';
import 'package:qcopy_app/platform/mobile/multicast_lock.dart';

const int _validUntil = 1 << 40;

PtrResourceRecord _ptr(String instance) =>
    PtrResourceRecord('_qcopy._tcp.local', _validUntil, domainName: instance);

SrvResourceRecord _srv(String instance, String target, int port) =>
    SrvResourceRecord(instance, _validUntil,
        target: target, port: port, priority: 0, weight: 0);

TxtResourceRecord _txt(String instance, String text) =>
    TxtResourceRecord(instance, _validUntil, text: text);

IPAddressResourceRecord _addr(String host, String ip) =>
    IPAddressResourceRecord(host, _validUntil,
        address: InternetAddress(ip));

class _FakeRawClient implements RawMdnsClient {
  _FakeRawClient({
    this.ptrs = const [],
    this.srvs = const [],
    this.txts = const [],
    this.addrs = const [],
    this.startError,
  });

  final List<PtrResourceRecord> ptrs;
  final List<SrvResourceRecord> srvs;
  final List<TxtResourceRecord> txts;
  final List<IPAddressResourceRecord> addrs;
  final Object? startError;

  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<void> start() async {
    if (startError != null) throw startError!;
    startCalls++;
  }

  @override
  Stream<PtrResourceRecord> lookupPtr(String serviceType,
          {required Duration timeout}) =>
      Stream<PtrResourceRecord>.fromIterable(ptrs);

  @override
  Stream<SrvResourceRecord> lookupSrv(String instanceFullName,
          {required Duration timeout}) =>
      Stream<SrvResourceRecord>.fromIterable(
          srvs.where((s) => s.name == instanceFullName));

  @override
  Stream<TxtResourceRecord> lookupTxt(String instanceFullName,
          {required Duration timeout}) =>
      Stream<TxtResourceRecord>.fromIterable(
          txts.where((t) => t.name == instanceFullName));

  @override
  Stream<IPAddressResourceRecord> lookupAddressIPv4(String target,
          {required Duration timeout}) =>
      Stream<IPAddressResourceRecord>.fromIterable(
          addrs.where((a) => a.name == target));

  @override
  Future<void> stop() async => stopCalls++;
}

class _FakeLock implements MulticastLock {
  _FakeLock({this.held = true});
  final bool held;
  final List<String> calls = [];

  @override
  Future<bool> acquire() async {
    calls.add('acquire');
    return held;
  }

  @override
  Future<void> release() async {
    calls.add('release');
  }
}

void main() {
  const instance = 'qcopy-2a343f7cd6b5df87._qcopy._tcp.local';

  group('RawMdnsBackend.browse', () {
    test('resolves PTR -> SRV + TXT + A into one record', () async {
      final lock = _FakeLock();
      final backend = RawMdnsBackend(
        lock: lock,
        clientFactory: () => _FakeRawClient(
          ptrs: [_ptr(instance)],
          srvs: [_srv(instance, 'qcopy-2a343f7cd6b5df87.local', 9443)],
          txts: [_txt(instance, 'proto_version=1\nserver_id=2a343f7cd6b5df87\n'
              'port=9443\napi_port=8443\n')],
          addrs: [_addr('qcopy-2a343f7cd6b5df87.local', '192.168.50.201')],
        ),
      );

      final records = await backend
          .browse(deadline: const Duration(seconds: 1))
          .toList();

      expect(records, hasLength(1));
      final r = records.single;
      expect(r.hostname, instance);
      expect(r.ip, '192.168.50.201');
      expect(r.port, 9443);
      expect(r.txt, {
        'proto_version': '1',
        'server_id': '2a343f7cd6b5df87',
        'port': '9443',
        'api_port': '8443',
      });
      expect(lock.calls, ['acquire', 'release']);
    });

    test('falls back to the SRV target when the A lookup is silent', () async {
      final backend = RawMdnsBackend(
        lock: _FakeLock(),
        clientFactory: () => _FakeRawClient(
          ptrs: [_ptr(instance)],
          srvs: [_srv(instance, 'qcopy-hub.local', 9443)],
        ),
      );

      final r = (await backend
              .browse(deadline: const Duration(seconds: 1))
              .toList())
          .single;

      expect(r.ip, 'qcopy-hub.local');
      expect(r.txt, isEmpty);
    });

    test('emits the instance even when no SRV answered', () async {
      final backend = RawMdnsBackend(
        lock: _FakeLock(),
        clientFactory: () => _FakeRawClient(ptrs: [_ptr(instance)]),
      );

      final r = (await backend
              .browse(deadline: const Duration(seconds: 1))
              .toList())
          .single;

      expect(r.port, 0);
      expect(r.ip, '');
    });

    test('holds the multicast lock across the window and releases it after',
        () async {
      final client = _FakeRawClient();
      final lock = _FakeLock();

      await RawMdnsBackend(clientFactory: () => client, lock: lock)
          .browse(deadline: const Duration(seconds: 1))
          .toList();

      expect(client.startCalls, 1);
      expect(client.stopCalls, 1);
      expect(lock.calls, ['acquire', 'release']);
    });

    test('still browses when the lock cannot be held (best-effort)', () async {
      final backend = RawMdnsBackend(
        lock: _FakeLock(held: false),
        clientFactory: () => _FakeRawClient(
          ptrs: [_ptr(instance)],
          srvs: [_srv(instance, 'hub.local', 9443)],
        ),
      );

      expect(
          await backend.browse(deadline: const Duration(seconds: 1)).toList(),
          hasLength(1));
    });

    test('surfaces a socket/start failure as a stream error, not a silent '
        'empty browse', () async {
      final lock = _FakeLock();
      final backend = RawMdnsBackend(
        lock: lock,
        clientFactory: () => _FakeRawClient(
            startError: const SocketException('reusePort unsupported')),
      );

      await expectLater(
        backend.browse(deadline: const Duration(seconds: 1)),
        emitsError(isA<SocketException>()),
      );
      expect(lock.calls, ['acquire', 'release']);
    });

    test('parses TXT entries separated the way different responders emit', () {
      expect(parseTxtRecord('a=1\x00b=2'), {'a': '1', 'b': '2'});
      expect(parseTxtRecord('a=1;b=2'), {'a': '1', 'b': '2'});
      expect(parseTxtRecord('flagonly\n'), {'flagonly': ''});
      expect(parseTxtRecord(''), isEmpty);
      expect(parseTxtRecord(null), isEmpty);
    });
  });
}
