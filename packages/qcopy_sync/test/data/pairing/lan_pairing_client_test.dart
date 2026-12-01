// LAN pairing client tests (hub gateway contract v1.2 / T-V33 parity).
//
// The hub side is simulated with an in-process ServerSocket that speaks the
// 4-byte length-prefixed JSON-envelope framing, so the full wire flow runs
// for real on loopback:
//
//   PAIR_BY_CODE → AUTH_CHALLENGE → AUTH_PROOF → AUTH_OK
//
// Also covers PAIR_FAIL code mapping and transport-failure classification.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Ed25519;
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  late ServerSocket server;
  late int port;
  final fingerprintStore = _InMemoryFingerprintStore();

  /// The hub-side script: reacts to each received envelope by type.
  Future<void> Function(Socket, Map<String, dynamic>) hubScript =
      (socket, envelope) async {};

  setUp(() async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = server.port;
    fingerprintStore.value = null;

    server.listen((socket) {
      final reader = _FrameReader(socket);
      Future<void> pump() async {
        try {
          final envelope = await reader.readEnvelope();
          await hubScript(socket, envelope);
          unawaited(pump());
        } catch (_) {
          // Connection closed or bad frame — the scripted hub simply stops.
        }
      }

      unawaited(pump());
    });
  });

  tearDown(() async {
    await server.close();
  });

  LanPairingClient makeClient() => LanPairingClient(
        keystore: _InMemoryKeystore(),
        fingerprintStore: fingerprintStore,
      );

  /// Standard challenge payload mirroring hub auth.rs handle_auth_start.
  Map<String, dynamic> challengePayload() => {
        'server_challenge': List.generate(
          64,
          (i) => '0123456789abcdef'[i % 16],
        ).join(),
        'server_cert_pem':
            '-----BEGIN CERTIFICATE-----\nYWJj\n-----END CERTIFICATE-----',
        'ts': 1700000000000,
        'nonce': 'aabbccdd',
        'server_ephemeral_x25519_pub': base64Encode(List.filled(32, 9)),
      };

  void reply(Socket socket, String type, Object payload) {
    final body = jsonEncode({
      'proto': 'v1',
      'type': type,
      'msg_id': 'srv-1',
      'ts': 1700000000000,
      'payload': payload,
    });
    final bytes = utf8.encode(body);
    socket.add([..._lengthPrefix(bytes.length), ...bytes]);
  }

  test('full flow: pair_by_code → challenge → proof → ok, fp persisted',
      () async {
    Map<String, dynamic>? seenPairByCode;
    Map<String, dynamic>? seenProof;
    hubScript = (socket, envelope) async {
      if (envelope['type'] == 'PAIR_BY_CODE') {
        final payload = envelope['payload'] as Map<String, dynamic>;
        expect(payload['pair_code'], 'ABCD2345'); // uppercased on the wire
        expect(payload['platform'], 'windows');
        expect(payload['totp'], '654321'); // two-factor for invitations
        seenPairByCode = payload;
        reply(socket, 'AUTH_CHALLENGE', challengePayload());
      } else if (envelope['type'] == 'AUTH_PROOF') {
        seenProof = envelope['payload'] as Map<String, dynamic>;
        reply(socket, 'AUTH_OK', {
          'device_id': 'dev-77',
          'server_ts': 1700000000123,
        });
      }
    };

    final client = makeClient();
    final challenge = await client.startPairing(
      host: '127.0.0.1',
      port: port,
      pairCode: 'abcd2345',
      deviceName: 'lyy-pc',
      platform: 'windows',
      totp: '654321',
    );

    // fingerprint16 = hex(sha256(pem))[:16].
    expect(challenge.fingerprint, hasLength(16));
    expect(challenge.serverChallengeHex, hasLength(64));

    final result = await client.confirm(challenge);

    expect(result.deviceId, 'dev-77');
    expect(result.serverTs, 1700000000123);
    expect(result.serverFingerprint, challenge.fingerprint);
    // TOFU anchor persisted for later AUTH enforcement.
    expect(fingerprintStore.value, challenge.fingerprint);

    // Registration + proof payload shapes.
    expect(seenPairByCode!['client_ed25519_pubkey'], hasLength(64));
    expect(
      seenPairByCode!['client_ed25519_pubkey'],
      matches(RegExp(r'^[0-9a-f]+$')),
    );
    expect(seenProof!['signature'], isNotEmpty);
    final ephemeral =
        base64Decode(seenProof!['client_ephemeral_x25519_pub'] as String);
    expect(ephemeral, hasLength(32));
  });

  test('PAIR_FAIL NOT_FOUND maps to invalidCode', () async {
    hubScript = (socket, envelope) async {
      reply(socket, 'PAIR_FAIL', {
        'code': 'NOT_FOUND',
        'reason': 'invalid pairing code',
      });
    };

    await expectLater(
      makeClient().startPairing(
        host: '127.0.0.1',
        port: port,
        pairCode: 'ZZZZZZZZ',
        deviceName: 'pc',
        platform: 'windows',
      ),
      throwsA(isA<LanPairingException>()
          .having((e) => e.code, 'code', LanPairingErrorCode.invalidCode)),
    );
  });

  test('PAIR_FAIL codes map used / expired / blocked', () async {
    final cases = {
      'PAIRING_USED': LanPairingErrorCode.used,
      'PAIRING_EXPIRED': LanPairingErrorCode.expired,
      'BLOCKED': LanPairingErrorCode.blocked,
    };
    for (final entry in cases.entries) {
      hubScript = (socket, envelope) async {
        reply(socket, 'PAIR_FAIL', {'code': entry.key, 'reason': 'x'});
      };
      await expectLater(
        makeClient().startPairing(
          host: '127.0.0.1',
          port: port,
          pairCode: 'ABCD2345',
          deviceName: 'pc',
          platform: 'windows',
        ),
        throwsA(isA<LanPairingException>().having(
            (e) => e.code, 'code', entry.value)),
      );
    }
  });

  test('AUTH_FAIL wire code mapping: REVOKED → revoked', () {
    // The gateway answers AUTH_FAIL — not PAIR_FAIL — when the code redeemed
    // but the POST-PAIR AUTH start refused (device row revoked on the hub).
    // 2026-11-28 field repro: re-pairing with the same keypair against a
    // revoked row dead-ended as a bare "expected AUTH_CHALLENGE" protocol
    // error; the wire code must map so the UI can route the fix.
    expect(
        LanPairingErrorCode.fromWire('REVOKED'), LanPairingErrorCode.revoked);
  });

  test('AUTH_FAIL REVOKED at the challenge stage surfaces as the typed '
      'revoked error with the hub reason', () async {
    hubScript = (socket, envelope) async {
      reply(socket, 'AUTH_FAIL', {
        'code': 'REVOKED',
        'reason': 'device revoked',
      });
    };

    await expectLater(
      makeClient().startPairing(
        host: '127.0.0.1',
        port: port,
        pairCode: 'ABCD2345',
        deviceName: 'pc',
        platform: 'windows',
      ),
      throwsA(isA<LanPairingException>()
          .having((e) => e.code, 'code', LanPairingErrorCode.revoked)
          .having((e) => e.reason, 'reason', 'device revoked')),
    );
  });

  test('the dial logs the pubkey fingerprint so identity changes are '
      'traceable across retries (2026-11-28 revoked-row diagnosis)', () async {
    final logs = <String>[];
    hubScript = (socket, envelope) async {
      reply(socket, 'AUTH_CHALLENGE', challengePayload());
    };

    await LanPairingClient(
      keystore: _InMemoryKeystore(),
      fingerprintStore: fingerprintStore,
      onLog: logs.add,
    ).startPairing(
      host: '127.0.0.1',
      port: port,
      pairCode: 'ABCD2345',
      deviceName: 'pc',
      platform: 'windows',
    );

    final pairLine =
        logs.firstWhere((l) => l.contains('PAIR_BY_CODE sent'));
    // A 16-hex pubkey marker on the wire line: after an identity reset the
    // marker MUST change, so a repeated failure with the same marker proves
    // the old (revoked) identity was reused.
    expect(pairLine, matches(RegExp(r'pubkey=[0-9a-f]{16}')));
  });

  test('an AUTH_FAIL REVOKED logs the typed code and the hub reason',
      () async {
    final logs = <String>[];
    hubScript = (socket, envelope) async {
      reply(socket, 'AUTH_FAIL', {
        'code': 'REVOKED',
        'reason': 'device revoked',
      });
    };

    await expectLater(
      LanPairingClient(
        keystore: _InMemoryKeystore(),
        fingerprintStore: fingerprintStore,
        onLog: logs.add,
      ).startPairing(
        host: '127.0.0.1',
        port: port,
        pairCode: 'ABCD2345',
        deviceName: 'pc',
        platform: 'windows',
      ),
      throwsA(isA<LanPairingException>()),
    );

    final failLine = logs.firstWhere((l) => l.contains('AUTH_FAIL code='));
    expect(failLine, contains('code=revoked'));
    expect(failLine, contains('reason=device revoked'));
  });

  test('connect refused surfaces as network error', () async {
    // Nothing listens on this ephemeral port.
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final deadPort = dead.port;
    await dead.close();

    await expectLater(
      makeClient().startPairing(
        host: '127.0.0.1',
        port: deadPort,
        pairCode: 'ABCD2345',
        deviceName: 'pc',
        platform: 'windows',
      ),
      throwsA(isA<LanPairingException>()
          .having((e) => e.code, 'code', LanPairingErrorCode.network)),
    );
  });

  test('unexpected frame type is a protocol error', () async {
    hubScript = (socket, envelope) async {
      reply(socket, 'PING', {});
    };

    await expectLater(
      makeClient().startPairing(
        host: '127.0.0.1',
        port: port,
        pairCode: 'ABCD2345',
        deviceName: 'pc',
        platform: 'windows',
      ),
      throwsA(isA<LanPairingException>()
          .having((e) => e.code, 'code', LanPairingErrorCode.protocol)),
    );
  });

  test('confirm is one-shot', () async {
    hubScript = (socket, envelope) async {
      if (envelope['type'] == 'PAIR_BY_CODE') {
        reply(socket, 'AUTH_CHALLENGE', challengePayload());
      } else if (envelope['type'] == 'AUTH_PROOF') {
        reply(socket, 'AUTH_OK', {'device_id': 'dev-1', 'server_ts': 1});
      }
    };

    final client = makeClient();
    final challenge = await client.startPairing(
      host: '127.0.0.1',
      port: port,
      pairCode: 'ABCD2345',
      deviceName: 'pc',
      platform: 'windows',
    );
    final result = await client.confirm(challenge);
    expect(result.deviceId, 'dev-1');

    await expectLater(
      client.confirm(challenge),
      throwsA(isA<LanPairingException>()
          .having((e) => e.code, 'code', LanPairingErrorCode.protocol)),
    );
  });
}

List<int> _lengthPrefix(int length) => [
      (length >> 24) & 0xff,
      (length >> 16) & 0xff,
      (length >> 8) & 0xff,
      length & 0xff,
    ];

/// Minimal server-side frame reader for the test hub script.
class _FrameReader {
  _FrameReader(this._socket) {
    _subscription = _socket.listen((chunk) {
      _buffer.add(chunk);
      _pump();
    });
  }

  final Socket _socket;
  final BytesBuilder _buffer = BytesBuilder(copy: true);
  StreamSubscription<Uint8List>? _subscription;
  Completer<Map<String, dynamic>>? _pending;

  Future<Map<String, dynamic>> readEnvelope() {
    final completer = Completer<Map<String, dynamic>>();
    _pending = completer;
    _pump();
    return completer.future;
  }

  void _pump() {
    final pending = _pending;
    if (pending == null || pending.isCompleted) return;
    // takeBytes() drains the builder; incomplete data is re-buffered below.
    final bytes = _buffer.takeBytes();
    if (bytes.length < 4) {
      _buffer.add(bytes);
      return;
    }
    final length =
        (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    if (bytes.length < 4 + length) {
      _buffer.add(bytes);
      return;
    }
    _pending = null;
    final json = utf8.decode(bytes.sublist(4, 4 + length));
    pending.complete(jsonDecode(json) as Map<String, dynamic>);
    if (bytes.length > 4 + length) {
      _buffer.add(bytes.sublist(4 + length));
    }
  }
}

// ── Fakes ──────────────────────────────────────────────────────────────────

class _InMemoryKeystore implements KeyStoreInterface {
  final List<int> _seed = List.generate(32, (i) => i);
  String? _pubB64;

  @override
  Future<String> generateKeyPair() async {
    final ed = Ed25519();
    final kp = await ed.newKeyPairFromSeed(_seed);
    final pub = await kp.extractPublicKey();
    _pubB64 = base64Encode(pub.bytes);
    return _pubB64!;
  }

  @override
  Future<String?> getPublicKey() async => _pubB64;

  @override
  Future<String> sign(List<int> data) async {
    final ed = Ed25519();
    final kp = await ed.newKeyPairFromSeed(_seed);
    final sig = await ed.sign(data, keyPair: kp);
    return base64Encode(sig.bytes);
  }
}

class _InMemoryFingerprintStore implements FingerprintStore {
  String? value;

  @override
  Future<String?> getFingerprint() async => value;

  @override
  Future<void> setFingerprint(String fingerprint) async => value = fingerprint;

  @override
  Future<void> close() async {}
}
