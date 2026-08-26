// T-37 (AC-T37-W5): production TCP connection probe for the settings
// "test connection" action.
//
//   * TcpConnectionTester — injectable socket connector; classifies errors
//     (timeout / refused / unreachable) and never leaks raw OS messages to
//     the UI (token out, localized copy in).
//   * connectionTesterProvider — the settings seam now adapts the real
//     probe (the "Not configured" placeholder is gone).
//   * localizeTestFailReason — token → localized copy mapping (flutter-dev
//     i18n zero-tolerance: no raw English string reaches the SnackBar).
//
// The connector is faked; classification and mapping are pure.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/tcp_connection_tester.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations_zh.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart';

/// Connector double: records calls, optionally throws.
class _FakeConnector {
  _FakeConnector({this.throwFor});

  /// Error to throw on every call (null = succeed).
  final Object? throwFor;

  int calls = 0;

  Future<void> call(String host, int port, Duration timeout) async {
    calls++;
    final error = throwFor;
    if (error != null) throw error;
  }
}

void main() {
  group('AC-T37-W5 TcpConnectionTester probe', () {
    test('a reachable TCP endpoint reports success with latency', () async {
      final connector = _FakeConnector();
      final tester = TcpConnectionTester(connect: connector.call);

      final result = await tester.probe('192.168.1.10:8443');

      expect(result.status, TcpProbeStatus.ok);
      expect(result.latencyMs, greaterThanOrEqualTo(0));
      expect(connector.calls, 1);
    });

    test('bracketed IPv6 addresses probe the parsed host and port', () async {
      final connector = _FakeConnector();
      final tester = TcpConnectionTester(connect: connector.call);

      final result = await tester.probe('[fe80::1]:8443');

      expect(result.status, TcpProbeStatus.ok);
    });

    test('a timeout maps to the TIMEOUT token', () async {
      final tester = TcpConnectionTester(
        connect: _FakeConnector(throwFor: TimeoutException('')).call,
      );

      final result = await tester.probe('192.168.1.10:8443');

      expect(result.status, TcpProbeStatus.timeout);
    });

    test('ECONNREFUSED (linux 111 / macOS 61 / Windows 10061) is refused',
        () async {
      for (final code in [111, 61, 10061]) {
        final tester = TcpConnectionTester(
          connect: _FakeConnector(
            throwFor: SocketException(
              'Connection refused',
              osError: OSError('ECONNREFUSED', code),
            ),
          ).call,
        );

        final result = await tester.probe('192.168.1.10:8443');

        expect(result.status, TcpProbeStatus.refused, reason: 'osError $code');
      }
    });

    test('a socket error without a refused code is unreachable', () async {
      final tester = TcpConnectionTester(
        connect: _FakeConnector(
          throwFor: const SocketException('Network is unreachable'),
        ).call,
      );

      final result = await tester.probe('192.168.1.10:8443');

      expect(result.status, TcpProbeStatus.unreachable);
    });

    test('an unparseable address fails INVALID without touching the socket',
        () async {
      final connector = _FakeConnector();
      final tester = TcpConnectionTester(connect: connector.call);

      final ambiguous = await tester.probe('fe80::1:8443'); // unbracketed v6
      final noPort = await tester.probe('192.168.1.10');

      expect(ambiguous.status, TcpProbeStatus.invalid);
      expect(noPort.status, TcpProbeStatus.invalid);
      expect(connector.calls, 0);
    });
  });

  group('AC-T37-W5 connectionTesterProvider (production binding)', () {
    test('adapts the real probe: invalid address yields the INVALID token',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final result = await container.read(connectionTesterProvider).test('abc');

      expect(result, isA<ConnectionTestFailure>());
      expect((result as ConnectionTestFailure).reason, ConnectionFailToken.invalid);
    });

    test('success maps to ConnectionTestSuccess with the measured latency',
        () async {
      final container = ProviderContainer(overrides: [
        tcpConnectionTesterProvider.overrideWithValue(
          TcpConnectionTester(
            connect: _FakeConnector().call,
          ),
        ),
      ]);
      addTearDown(container.dispose);

      final result =
          await container.read(connectionTesterProvider).test('hub.local:8443');

      expect(result, isA<ConnectionTestSuccess>());
      expect((result as ConnectionTestSuccess).latencyMs, greaterThanOrEqualTo(0));
    });

    test('refused maps to the REFUSED token', () async {
      final container = ProviderContainer(overrides: [
        tcpConnectionTesterProvider.overrideWithValue(
          TcpConnectionTester(
            connect: _FakeConnector(
              throwFor: SocketException(
                'Connection refused',
                osError: OSError('ECONNREFUSED', 111),
              ),
            ).call,
          ),
        ),
      ]);
      addTearDown(container.dispose);

      final result =
          await container.read(connectionTesterProvider).test('hub.local:8443');

      expect((result as ConnectionTestFailure).reason,
          ConnectionFailToken.refused);
    });
  });

  group('AC-T37-W5 localizeTestFailReason (i18n token mapping)', () {
    final l10n = AppLocalizationsZh();

    test('maps the four probe tokens to their localized copies', () {
      expect(
        localizeTestFailReason(l10n, ConnectionFailToken.timeout),
        l10n.settingsTestFailTimeout,
      );
      expect(
        localizeTestFailReason(l10n, ConnectionFailToken.refused),
        l10n.settingsTestFailRefused,
      );
      expect(
        localizeTestFailReason(l10n, ConnectionFailToken.unreachable),
        l10n.settingsTestFailUnreachable,
      );
      expect(
        localizeTestFailReason(l10n, ConnectionFailToken.invalid),
        l10n.settingsTestFailInvalid,
      );
    });

    test('unknown reasons fall back to the generic interpolation', () {
      expect(
        localizeTestFailReason(l10n, 'whatever'),
        l10n.settingsTestFail('whatever'),
      );
    });
  });
}
