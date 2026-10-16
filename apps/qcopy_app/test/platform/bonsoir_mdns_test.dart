// T-33 (Issue #56): unit tests for the Android NSD (bonsoir) mDNS adapter.
//
// AC-T33-1 — `_qcopy._tcp.local` discovery through an injectable NSD-browser
// seam, covering the three contract branches (found N / timeout / empty) plus
// dedupe, malformed-record filtering and backend failure. Real-device NSD
// behaviour is T-37; these tests stay on the fake seam (no platform channels).
//
// AC-T33-3 — the adapter implements the kernel `MdnsInterface` and the
// repository bridge implements the kernel `DiscoveryRepository` (import
// direction mobile -> qcopy_sync, no protocol redefinition).
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/bonsoir_mdns.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// NSD browser double: replays [records] and closes, mirroring the resolved
/// events a real browse surfaces.
class _ScriptedBrowser implements NsdBrowser {
  _ScriptedBrowser(this.records);
  final List<NsdRecord> records;

  @override
  Stream<NsdRecord> browse({required Duration duration}) async* {
    for (final record in records) {
      yield record;
    }
  }
}

/// NSD browser double that never emits and never completes — forces the
/// hard-deadline branch of [BonsoirMdns.discover].
class _HangingBrowser implements NsdBrowser {
  @override
  Stream<NsdRecord> browse({required Duration duration}) {
    final controller = StreamController<NsdRecord>();
    // Intentionally never closed: the caller's deadline must cut it off.
    return controller.stream;
  }
}

/// NSD browser double whose stream errors before any record — the backend
/// failure branch (still an empty list, never a throw).
class _FailingBrowser implements NsdBrowser {
  @override
  Stream<NsdRecord> browse({required Duration duration}) async* {
    throw StateError('NSD backend exploded');
  }
}

NsdRecord _record({
  required String hostname,
  required String ip,
  required int port,
  Map<String, String> txt = const {'server_id': 'a1b2c3d4e5f6a7b8'},
}) {
  return NsdRecord(hostname: hostname, ip: ip, port: port, txt: txt);
}

void main() {
  group('AC-T33-2: serverFromRecord maps the REST endpoint (contract §6)', () {
    test('reads api_port alongside the gateway port', () {
      final s = BonsoirMdns.serverFromRecord(_record(
        hostname: 'QCopy-a1b2c3d4',
        ip: '192.168.1.10',
        port: 9443,
        txt: const {
          'server_id': 'a1b2c3d4e5f6a7b8',
          'port': '9443',
          'api_port': '8443',
          'proto_version': 'v1',
        },
      ));
      // Pairing runs on api_port; port alone is the raw-TCP LAN gateway.
      expect(s!.port, 9443);
      expect(s.apiPort, 8443);
    });

    test('api_port falls back to the advertised port when absent/bogus', () {
      final absent = BonsoirMdns.serverFromRecord(_record(
        hostname: 'h',
        ip: '1.1.1.1',
        port: 8443,
      ));
      expect(absent!.apiPort, 8443);

      final bogus = BonsoirMdns.serverFromRecord(_record(
        hostname: 'h',
        ip: '1.1.1.1',
        port: 8443,
        txt: const {'server_id': 'sid', 'port': '8443', 'api_port': 'http'},
      ));
      expect(bogus!.apiPort, 8443);
    });
  });

  group('AC-T33-1: BonsoirMdns.discover via the fake NSD seam', () {
    test(
        'should return every resolved hub with hostname + ip when the browse '
        'finds N hubs', () async {
      final mdns = BonsoirMdns(
        nsdBrowser: _ScriptedBrowser([
          _record(
              hostname: 'QCopy-a1b2c3d4',
              ip: '192.168.1.10',
              port: 8443,
              txt: {'server_id': 'a1b2c3d4e5f6a7b8', 'port': '8443'}),
          _record(
              hostname: 'QCopy-ffff000011112222',
              ip: '10.0.0.7',
              port: 9000,
              txt: {'server_id': 'ffff000011112222', 'port': '9000'}),
        ]),
      );

      final servers = await mdns.discover();

      expect(servers, hasLength(2));
      expect(servers[0].hostname, 'QCopy-a1b2c3d4');
      expect(servers[0].ip, '192.168.1.10');
      expect(servers[0].port, 8443);
      expect(servers[0].serverId, 'a1b2c3d4e5f6a7b8');
      expect(servers[1].ip, '10.0.0.7');
    });

    test(
        'should return an empty list when the browse hangs past the deadline '
        '(timeout branch)', () async {
      final mdns = BonsoirMdns(nsdBrowser: _HangingBrowser());

      final servers =
          await mdns.discover(timeout: const Duration(milliseconds: 50));

      expect(servers, isEmpty);
    });

    test(
        'should return an empty list when the browse completes with no hubs '
        '(empty branch)', () async {
      final mdns = BonsoirMdns(nsdBrowser: _ScriptedBrowser(const []));

      final servers = await mdns.discover();

      expect(servers, isEmpty);
    });

    test(
        'should return an empty list instead of throwing when the backend '
        'stream fails (network-exception branch)', () async {
      final mdns = BonsoirMdns(nsdBrowser: _FailingBrowser());

      final servers = await mdns.discover();

      expect(servers, isEmpty);
    });

    test(
        'should deduplicate the same hub surfacing on multiple interfaces '
        'by server_id (boundary branch)', () async {
      final mdns = BonsoirMdns(
        nsdBrowser: _ScriptedBrowser([
          _record(
              hostname: 'QCopy-a1b2c3d4',
              ip: '192.168.1.10',
              port: 8443,
              txt: {'server_id': 'a1b2c3d4e5f6a7b8'}),
          _record(
              hostname: 'QCopy-a1b2c3d4',
              ip: '192.168.2.10',
              port: 8443,
              txt: {'server_id': 'a1b2c3d4e5f6a7b8'}),
        ]),
      );

      final servers = await mdns.discover();

      expect(servers, hasLength(1));
      expect(servers.single.ip, '192.168.1.10');
    });

    test(
        'should drop records without a server_id TXT or with an invalid port '
        '(input-validation branch)', () async {
      final mdns = BonsoirMdns(
        nsdBrowser: _ScriptedBrowser([
          // Missing server_id entirely.
          _record(hostname: 'alien', ip: '1.2.3.4', port: 80, txt: const {}),
          // Empty server_id.
          _record(
              hostname: 'alien2',
              ip: '1.2.3.5',
              port: 80,
              txt: const {'server_id': ''}),
          // port TXT present but not an integer.
          _record(
              hostname: 'QCopy-bad1',
              ip: '1.2.3.6',
              port: 8443,
              txt: const {'server_id': 'cccc', 'port': 'http'}),
          // port TXT out of range.
          _record(
              hostname: 'QCopy-bad2',
              ip: '1.2.3.7',
              port: 8443,
              txt: const {'server_id': 'dddd', 'port': '70000'}),
          // Well-formed: port TXT wins over the SRV port.
          _record(
              hostname: 'QCopy-good',
              ip: '192.168.1.10',
              port: 1,
              txt: const {'server_id': 'eeee', 'port': '8443'}),
          // Well-formed: SRV port used when no port TXT exists.
          _record(
              hostname: 'QCopy-good2',
              ip: '192.168.1.11',
              port: 9000,
              txt: const {'server_id': 'ffff'}),
        ]),
      );

      final servers = await mdns.discover();

      expect(servers, hasLength(2));
      expect(servers[0].hostname, 'QCopy-good');
      expect(servers[0].port, 8443);
      expect(servers[1].hostname, 'QCopy-good2');
      expect(servers[1].port, 9000);
    });
  });

  group('AC-T33-3: kernel-contract reuse (mobile -> qcopy_sync)', () {
    test('BonsoirMdns satisfies the kernel MdnsInterface', () {
      expect(BonsoirMdns(), isA<MdnsInterface>());
    });

    test('MdnsDiscoveryRepository satisfies the kernel DiscoveryRepository '
        'and delegates to the injected MdnsInterface', () async {
      final injected = _ScriptedBrowser([
        _record(
            hostname: 'QCopy-a1b2c3d4',
            ip: '192.168.1.10',
            port: 8443,
            txt: const {'server_id': 'a1b2c3d4e5f6a7b8'}),
      ]);
      final repository =
          MdnsDiscoveryRepository(mdns: BonsoirMdns(nsdBrowser: injected));

      expect(repository, isA<DiscoveryRepository>());
      final servers = await repository.discover();
      expect(servers, hasLength(1));
      expect(servers.single.hostname, 'QCopy-a1b2c3d4');
    });
  });
}
