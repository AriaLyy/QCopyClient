// T-13 (T-F11) — macOS Bonjour implementation tests (AC-T13-1 / AC-T13-2).
//
// Seams under test:
//   * [BonjourMdns.serverFromRecord] — pure TXT-record -> DiscoveredServer
//     mapping (unit-tested directly, no platform channels).
//   * [BonjourMdns.discover] — aggregation, 5 s deadline, dedupe, and the
//     empty-on-timeout fallback. Driven through the injectable
//     [BonjourBrowser] seam so no `bonsoir` platform code runs here.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/pairing/guide/host_port_validator.dart';
import 'package:qcopy_app/platform/desktop/bonjour_mdns.dart';

void main() {
  group('BonjourMdns.serverFromRecord (TXT -> DiscoveredServer)', () {
    test('maps a well-formed TXT record to a DiscoveredServer', () {
      final s = BonjourMdns.serverFromRecord(const BonjourRecord(
        hostname: 'QCopy-a1b2c3d4',
        ip: '192.168.1.10',
        port: 8443,
        txt: {
          'port': '8443',
          'ws_port': '8443',
          'proto_version': 'v1',
          'server_id': 'a1b2c3d4e5f6a7b8',
        },
      ));
      expect(s, isNotNull);
      expect(s!.hostname, 'QCopy-a1b2c3d4');
      expect(s.ip, '192.168.1.10');
      expect(s.port, 8443);
      expect(s.serverId, 'a1b2c3d4e5f6a7b8');
    });

    test('falls back to the record port when TXT port is absent', () {
      final s = BonjourMdns.serverFromRecord(const BonjourRecord(
        hostname: 'h',
        ip: '1.1.1.1',
        port: 9000,
        txt: {'server_id': 'sid'},
      ));
      expect(s!.port, 9000);
    });

    test('returns null when server_id TXT is missing (not a QCopy service)',
        () {
      final s = BonjourMdns.serverFromRecord(const BonjourRecord(
        hostname: 'h',
        ip: '1.1.1.1',
        port: 8443,
        txt: {'port': '8443'},
      ));
      expect(s, isNull);
    });

    test('returns null when port TXT is invalid', () {
      final s = BonjourMdns.serverFromRecord(const BonjourRecord(
        hostname: 'h',
        ip: '1.1.1.1',
        port: 8443,
        txt: {'port': '0', 'server_id': 'sid'},
      ));
      expect(s, isNull);
    });

    test('drops the FQDN root dot so the pre-filled host:port stays valid', () {
      final s = BonjourMdns.serverFromRecord(const BonjourRecord(
        hostname: 'QCopy-a1b2c3d4',
        ip: 'qcopy-f637f531675bcff6.local.',
        port: 9443,
        txt: {'server_id': 'a1b2c3d4e5f6a7b8'},
      ));
      expect(s!.ip, 'qcopy-f637f531675bcff6.local');
      expect(isValidHostPort('${s.ip}:${s.port}'), isTrue);
    });

    test('dials TXT api_port (REST), not port (the LAN gateway frame)', () {
      final s = BonjourMdns.serverFromRecord(const BonjourRecord(
        hostname: 'qcopy-a1b2c3d4e5f6a7b8',
        ip: 'qcopy-a1b2c3d4e5f6a7b8.local.',
        port: 9443,
        txt: {
          'port': '9443',
          'api_port': '19444',
          'proto_version': '1',
          'server_id': 'a1b2c3d4e5f6a7b8',
        },
      ));
      expect(s!.port, 19444);
    });
  });

  group('BonjourMdns.discover', () {
    test('aggregates multiple hubs within the deadline (AC-T13-1)', () async {
      final mdns = BonjourMdns(
        bonjourBrowser: _FakeBrowser([
          _rec('hub-a', '10.0.0.1', 'aaaa'),
          _rec('hub-b', '10.0.0.2', 'bbbb'),
        ]),
      );
      final result = await mdns.discover(
        timeout: const Duration(milliseconds: 200),
      );
      expect(result, hasLength(2));
      expect(
        result.map((s) => s.serverId),
        containsAll(['aaaa', 'bbbb']),
      );
    });

    test('returns an empty list when no hub is found (AC-T13-2 fallback)',
        () async {
      final mdns = BonjourMdns(bonjourBrowser: _FakeBrowser(const []));
      final result = await mdns.discover(
        timeout: const Duration(milliseconds: 100),
      );
      expect(result, isEmpty);
    });

    test('returns an empty list when the browser hangs until the deadline '
        '(AC-T13-2 timeout)', () async {
      final mdns = BonjourMdns(bonjourBrowser: _HangingBrowser());
      final result = await mdns.discover(
        timeout: const Duration(milliseconds: 100),
      );
      expect(result, isEmpty);
    });

    test('dedupes records that share a server_id', () async {
      final mdns = BonjourMdns(
        bonjourBrowser: _FakeBrowser([
          _rec('hub-a', '10.0.0.1', 'aaaa'),
          _rec('hub-a-again', '10.0.0.1', 'aaaa'),
        ]),
      );
      final result = await mdns.discover(
        timeout: const Duration(milliseconds: 200),
      );
      expect(result, hasLength(1));
    });

    test('skips records lacking a server_id TXT', () async {
      final mdns = BonjourMdns(
        bonjourBrowser: _FakeBrowser([
          const BonjourRecord(
              hostname: 'noise', ip: '10.0.0.9', port: 8443, txt: {}),
        ]),
      );
      final result = await mdns.discover(
        timeout: const Duration(milliseconds: 200),
      );
      expect(result, isEmpty);
    });

    test('swallows browser errors and returns an empty list (graceful '
        'degradation to manual entry)', () async {
      final mdns = BonjourMdns(bonjourBrowser: _ErrorBrowser());
      final result = await mdns.discover(
        timeout: const Duration(milliseconds: 100),
      );
      expect(result, isEmpty);
    });
  });
}

BonjourRecord _rec(String name, String ip, String serverId) => BonjourRecord(
      hostname: name,
      ip: ip,
      port: 8443,
      txt: {
        'port': '8443',
        'proto_version': 'v1',
        'server_id': serverId,
      },
    );

/// Emits a fixed set of records then completes.
class _FakeBrowser implements BonjourBrowser {
  final List<BonjourRecord> records;
  _FakeBrowser(this.records);

  @override
  Stream<BonjourRecord> browse({required Duration duration}) async* {
    for (final r in records) {
      yield r;
    }
  }
}

/// Never emits nor completes — simulates an unresponsive mDNS stack.
class _HangingBrowser implements BonjourBrowser {
  @override
  Stream<BonjourRecord> browse({required Duration duration}) {
    final never = Completer<BonjourRecord>();
    return never.future.asStream();
  }
}

/// Immediately errors — simulates a broken Bonjour backend.
class _ErrorBrowser implements BonjourBrowser {
  @override
  Stream<BonjourRecord> browse({required Duration duration}) async* {
    throw StateError('bonjour unavailable');
  }
}
