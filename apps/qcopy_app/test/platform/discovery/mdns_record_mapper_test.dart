// The TXT-record -> DiscoveredServer rules, now hosted once for every arm
// (was duplicated across the Android NSD and desktop Bonjour adapters).
//
// Covers AC-T33-2 (REST endpoint from api_port, contract §6) and the desktop
// AC-T13 mapping cases: gateway/api port precedence, malformed-record
// rejection, trailing-root-dot stripping.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/discovery/mdns_record.dart';
import 'package:qcopy_app/platform/discovery/mdns_record_mapper.dart';

MdnsRecord _record({
  String hostname = 'qcopy-a1b2c3d4e5f6a7b8',
  String ip = '192.168.1.10',
  int port = 9443,
  Map<String, String> txt = const {'server_id': 'a1b2c3d4e5f6a7b8'},
}) {
  return MdnsRecord(hostname: hostname, ip: ip, port: port, txt: txt);
}

void main() {
  group('serverFromMdnsRecord (TXT -> DiscoveredServer, contract §6)', () {
    test('maps a well-formed record', () {
      final s = serverFromMdnsRecord(_record(
        hostname: 'QCopy-a1b2c3d4',
        ip: '192.168.1.10',
        port: 8443,
        txt: const {
          'server_id': 'a1b2c3d4e5f6a7b8',
          'port': '8443',
          'proto_version': 'v1',
        },
      ));
      expect(s!.hostname, 'QCopy-a1b2c3d4');
      expect(s.ip, '192.168.1.10');
      expect(s.port, 8443);
      expect(s.serverId, 'a1b2c3d4e5f6a7b8');
    });

    test('reads the REST endpoint from api_port, keeping the gateway port', () {
      final s = serverFromMdnsRecord(_record(txt: const {
        'server_id': 'sid',
        'port': '9443',
        'api_port': '8443',
      }));
      // Pairing runs on api_port; port alone is the raw-TCP LAN gateway.
      expect(s!.port, 9443);
      expect(s.apiPort, 8443);
    });

    test('falls back to the SRV port when no port TXT is advertised', () {
      final s = serverFromMdnsRecord(_record(port: 9000));
      expect(s!.port, 9000);
      expect(s.apiPort, 9000);
    });

    test('api_port falls back to the gateway port when absent or bogus', () {
      expect(serverFromMdnsRecord(_record(port: 8443))!.apiPort, 8443);
      final bogus = serverFromMdnsRecord(_record(port: 8443, txt: const {
        'server_id': 'sid',
        'port': '8443',
        'api_port': 'http',
      }));
      expect(bogus!.apiPort, 8443);
    });

    test('drops records that are not a well-formed QCopy service', () {
      expect(serverFromMdnsRecord(_record(txt: const {})), isNull);
      expect(serverFromMdnsRecord(_record(txt: const {'server_id': ''})), isNull);
      // Advertised but unusable port => mis-advertising hub, never dialled.
      expect(
          serverFromMdnsRecord(
              _record(txt: const {'server_id': 'sid', 'port': 'http'})),
          isNull);
      expect(
          serverFromMdnsRecord(
              _record(txt: const {'server_id': 'sid', 'port': '70000'})),
          isNull);
      expect(
          serverFromMdnsRecord(
              _record(txt: const {'server_id': 'sid', 'port': '0'})),
          isNull);
    });

    test('strips the trailing root dot resolvers put on hostnames', () {
      final s = serverFromMdnsRecord(
          _record(ip: 'qcopy-abc.local.', txt: const {'server_id': 'sid'}));
      expect(s!.ip, 'qcopy-abc.local');
    });

    test('service type is the bare _qcopy._tcp (transports add .local)', () {
      expect(mdnsServiceType, '_qcopy._tcp');
    });
  });
}
