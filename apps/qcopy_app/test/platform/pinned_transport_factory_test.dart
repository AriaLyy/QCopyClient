// T-37 (AC-T37-W7): TLS trust for the self-signed hub certificate.
//
// Real-device acceptance found every network feature failing the TLS
// handshake: the hub presents a self-signed cert while the mobile WS/REST
// stacks ride the Android default trust chain. The fix pins the paired
// server certificate (server_cert_pem from the pairing response) into a
// dedicated SecurityContext used by BOTH the WS channel factory and the
// REST dio client; with no / corrupt pem the app degrades to the default
// chain (unpaired devices must keep working — progressive degradation).
//
// Seams under test:
//   * buildTlsPinning — pure loader: pem string → TlsPinning bundle
//     (null = no pinning). Corrupt pem must degrade, never throw.
//   * syncTransportFactoryProvider — injects the pinned channel factory
//     into the kernel WebSocketTransport (channelFactory seam; the kernel
//     package itself is untouched).
//   * fileHttpDioProvider — REST pinning through the dio IO adapter's
//     createHttpClient hook.
//
// The certificate below is a self-signed test fixture (CN=qcopy-hub-test,
// generated once with openssl; expiry 2036) — an independent source of
// truth for "a parseable PEM", not a value derived from the code under test.

import 'dart:async';
import 'dart:io';

import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/pinned_transport_factory.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const String _kValidCertPem = '''
-----BEGIN CERTIFICATE-----
MIIDEzCCAfugAwIBAgIUE9SET4vKYTQ4eHd+mwRw+OKV1M4wDQYJKoZIhvcNAQEL
BQAwGTEXMBUGA1UEAwwOcWNvcHktaHViLXRlc3QwHhcNMjYwODI3MDI1MjQ3WhcN
MzYwODI0MDI1MjQ3WjAZMRcwFQYDVQQDDA5xY29weS1odWItdGVzdDCCASIwDQYJ
KoZIhvcNAQEBBQADggEPADCCAQoCggEBANSEEtBWL29wUp3pLWbyzAv6NtxZ5ujj
An4eEVb8TZVH/9Pp95PBUGhxbz968GEYNvXXyhGQ8vKz1hVZr6S08Vx452PIfF3f
3oRXSNL6l2jBFZI9+zVGO3a50e6/OS7jRtfObmlC44KqRdOjTpacVbLFHTQ0BIyy
OCk4rf4w/T8MFoa+G07VvMuI5kuEdyKF+UXAXLUrZQViYb0tHBCHsh2w8r8/joUi
JK70e0tWMnhtE4VNa3N+Xsw5oSU0+zoH9LsRZKBdNCkqG+u4GtRrP7RNU3xww6IC
PRyc70++rSj/JPo4G0zEnT19GNJp21wgf0rsE0EL0ZqFGRAPymY0FAsCAwEAAaNT
MFEwHQYDVR0OBBYEFA9huxPZPXm6h4gkJNUhYBFdh93SMB8GA1UdIwQYMBaAFA9h
uxPZPXm6h4gkJNUhYBFdh93SMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQEL
BQADggEBAHsDwXeJpb2YP2r2dtQMu+osCrlb2B+wCjNK3xNov1uNHFzgZHWZ6INz
7AQw2Tm4JPng2yoDRVtVuQ1HuTN3neolbrEfwH/JmWE/2GFPMmCss4a4ADWHDFyy
dmQGclcj7wqYjUxbJ6ERtek5ObqZElGHay5Fd+PiJEpO+T3m5YXj9/LcziQMwfUI
QtPxWL5/NpqMpf+5diGljt35ChI85qRz0g8Sl08sgy0RsGx2ZEVmmsHrWbz6haFN
f8cKSEsWFoBXN02NBqjevNqTg6i2MvfB+sO8Xqpz1+roh3dk67Ro0IGGk/xeVSMB
TpNI4keVUEeqs43vbfa7/h4P17EnH3k=
-----END CERTIFICATE-----
''';

/// A controllable channel double for the injection test (kernel seam).
class _FakeChannel implements TransportChannel {
  final Completer<void> _ready = Completer<void>()..complete();
  final StreamController<dynamic> _frames =
      StreamController<dynamic>.broadcast();

  /// The uri the factory was asked to connect to.
  Uri? seenUri;

  @override
  Stream<dynamic> get stream => _frames.stream;

  @override
  void add(Object data) {}

  @override
  Future<void> get ready => _ready.future;

  @override
  Future<void> close() async {
    await _frames.close();
  }
}

void main() {
  group('AC-T37-W7 buildTlsPinning (pem → pinning bundle)', () {
    test('a null pem yields no pinning (default trust chain)', () {
      expect(buildTlsPinning(null), isNull);
    });

    test('an empty or whitespace pem yields no pinning', () {
      expect(buildTlsPinning(''), isNull);
      expect(buildTlsPinning('   \n '), isNull);
    });

    test('a corrupt pem degrades to no pinning instead of throwing', () {
      expect(buildTlsPinning('not a pem at all'), isNull);
      expect(buildTlsPinning('-----BEGIN CERTIFICATE-----\nzz\n'
          '-----END CERTIFICATE-----'), isNull);
    });

    test('a valid pem builds a context and a WS channel factory', () {
      final pinning = buildTlsPinning(_kValidCertPem);
      expect(pinning, isNotNull);
      expect(pinning!.securityContext, isA<SecurityContext>());
      expect(pinning.wsChannelFactory, isNotNull);
    });

    test('the factory dials a fresh channel per call (one per reconnect)',
        () {
      final pinning = buildTlsPinning(_kValidCertPem)!;
      final uri = Uri.parse('wss://192.168.1.10:8443/ws');

      // Pure construction + distinctness — the real TLS dial itself is not
      // reachable from the hermetic host VM (loopback connects hang in the
      // sandboxed runner) and is covered by the real-device acceptance
      // list (D3 resident connect / E receive).
      final a = pinning.wsChannelFactory(uri);
      final b = pinning.wsChannelFactory(uri);
      expect(identical(a, b), isFalse);
      expect(a, isA<TransportChannel>());
      expect(b, isA<TransportChannel>());
    });
  });

  group('AC-T37-W7 syncTransportFactoryProvider (WS injection point)', () {
    test('a set pinning slot routes the transport through the pinned factory',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final channel = _FakeChannel();
      final context = buildTlsPinning(_kValidCertPem)!.securityContext;
      container.read(loadedTlsPinningProvider.notifier).state = TlsPinning(
        securityContext: context,
        wsChannelFactory: (uri) {
          channel.seenUri = uri;
          return channel;
        },
      );

      final transport = container.read(syncTransportFactoryProvider)();
      expect(transport, isA<WebSocketTransport>());

      const uriText = 'wss://192.168.1.10:8443/ws';
      await transport.connect(Uri.parse(uriText));

      expect(transport.status, TransportStatus.connected);
      expect(channel.seenUri.toString(), uriText);
      await transport.close();
    });

    test('a null pinning slot keeps the kernel default channel factory',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final transport = container.read(syncTransportFactoryProvider)();
      expect(transport, isA<WebSocketTransport>());
      await transport.close();
    });
  });

  group('AC-T37-W7 fileHttpDioProvider (REST pinning)', () {
    test('without pinning the dio adapter keeps its default HttpClient', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final dio = container.read(fileHttpDioProvider);
      final adapter = dio.httpClientAdapter;
      expect(adapter, isA<IOHttpClientAdapter>());
      expect((adapter as IOHttpClientAdapter).createHttpClient, isNull);
    });

    test('a set pinning slot installs an HttpClient with the pinned context',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(loadedTlsPinningProvider.notifier).state =
          buildTlsPinning(_kValidCertPem)!;

      final dio = container.read(fileHttpDioProvider);
      final adapter = dio.httpClientAdapter as IOHttpClientAdapter;
      expect(adapter.createHttpClient, isNotNull);
      expect(adapter.createHttpClient!(), isA<HttpClient>());
    });
  });
}
