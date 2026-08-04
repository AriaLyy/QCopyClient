// T-13 (T-F11) — DiscoveredServer entity tests (AC-T13-1 field shape).
//
// Seam under test: the [DiscoveredServer] value object carried by mDNS
// discovery. Pins the four contract fields (hostname, ip, port, serverId) and
// value-equality so downstream code can dedupe/select hubs safely.
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('DiscoveredServer', () {
    test('stores hostname, ip, port and serverId', () {
      const s = DiscoveredServer(
        hostname: 'QCopy-a1b2c3d4',
        ip: '192.168.1.10',
        port: 8443,
        serverId: 'a1b2c3d4e5f6a7b8',
      );
      expect(s.hostname, 'QCopy-a1b2c3d4');
      expect(s.ip, '192.168.1.10');
      expect(s.port, 8443);
      expect(s.serverId, 'a1b2c3d4e5f6a7b8');
    });

    test('compares by value across all fields', () {
      const a = DiscoveredServer(
          hostname: 'h', ip: '1.1.1.1', port: 1, serverId: 'id');
      const b = DiscoveredServer(
          hostname: 'h', ip: '1.1.1.1', port: 1, serverId: 'id');
      const c = DiscoveredServer(
          hostname: 'h', ip: '1.1.1.1', port: 1, serverId: 'other');
      expect(a, equals(b));
      expect(a == c, isFalse);
    });

    test('toString surfaces the serverId for diagnostics', () {
      const s = DiscoveredServer(
          hostname: 'h', ip: '1.1.1.1', port: 8443, serverId: 'sid');
      expect(s.toString(), contains('sid'));
      expect(s.toString(), contains('8443'));
    });
  });
}
