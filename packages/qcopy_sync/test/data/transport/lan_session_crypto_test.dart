// LAN gateway session-crypto vectors (hub `gateway/src/crypto.rs` is ground
// truth; its doc comments still say XSalsa20 while the code switched to
// XChaCha20-Poly1305 — crypto.rs:20-25 / :170-193).
//
// V1/V2 inputs are lifted from the mini program's derivation fixtures
// (apps/qcopy_miniprogram/tests/crypto.test.ts:61-88 + utils/crypto/keys.ts);
// V3 is the full X25519 + XChaCha byte-exact seal; V4 the ed25519 proof basis;
// V5 the CFRG AEAD primitive sanity check.
//
// The Rust side exposes no fixed AEAD vector, so V3 doubles as our
// cross-stack seal agreement test: if this file disagrees with the hub about a
// single byte, the session cannot be established at all.
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('V1 — derivation from the mini program fixtures', () {
    test('transcript hash matches byte-for-byte', () async {
      final transcript = await lanTranscriptHash(
        serverChallenge: _hex(
            '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff'),
        clientEphemeralPub: _hex('22' * 32),
        serverEphemeralPub: _hex('33' * 32),
        fingerprintHex16: 'aabbccddeeff0011',
      );
      expect(_hexOf(transcript),
          '7df493a3816792405b1513062d3365fbb8cfa19048cd091eb24fdee9bb27f8f4');
    });

    test('directional session keys match, and split by OKM offset', () async {
      final transcript = await lanTranscriptHash(
        serverChallenge: _hex(
            '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff'),
        clientEphemeralPub: _hex('22' * 32),
        serverEphemeralPub: _hex('33' * 32),
        fingerprintHex16: 'aabbccddeeff0011',
      );
      final keys = await lanDeriveSessionKeys(
        sharedSecret: _hex('11' * 32),
        transcript: transcript,
      );
      expect(_hexOf(keys.clientToServer),
          '8abb3ab0e72941e3b21c822a83a839ee49f8b48d53bc960009936702aa1489bc');
      expect(_hexOf(keys.serverToClient),
          '9c20ec1f4a698dd8be046481658fdc3ba14c0807f754cc086df83edc982ed875');
      expect(keys.clientToServer, isNot(keys.serverToClient));
    });
  });

  group('V2 — derivation from the hub crypto.rs unit-test inputs', () {
    // crypto.rs:207 — shared=[0x07;32], transcript_hash([1;32],[2;32],[3;32],
    // "0011223344556677").
    test('transcript + keys match the hub formula', () async {
      final transcript = await lanTranscriptHash(
        serverChallenge: List<int>.filled(32, 1),
        clientEphemeralPub: List<int>.filled(32, 2),
        serverEphemeralPub: List<int>.filled(32, 3),
        fingerprintHex16: '0011223344556677',
      );
      expect(_hexOf(transcript),
          'f6c7b99aca3ba9b85a3ff60ef4fd985ca2fbd2af666e1103350159a8c51ceb88');

      final keys = await lanDeriveSessionKeys(
        sharedSecret: List<int>.filled(32, 0x07),
        transcript: transcript,
      );
      expect(_hexOf(keys.clientToServer),
          '43b31617f98f28316baadcb9cdafab640150b2164fd890d38c80a70a71644549');
      expect(_hexOf(keys.serverToClient),
          'c34c8b472d3f600ea756d91237fc54ef634cc50878a81d0e41765ea2337600cf');
    });
  });

  group('V3 — full E2E with real X25519', () {
    test('ephemeral public keys and shared secret agree with the hub', () async {
      final x25519 = X25519();
      final clientPair = await x25519.newKeyPairFromSeed(_hex('a1' * 32));
      final serverPair = await x25519.newKeyPairFromSeed(_hex('b2' * 32));
      final clientPub = await clientPair.extractPublicKey();
      final serverPub = await serverPair.extractPublicKey();

      expect(_hexOf(clientPub.bytes),
          'c306fb0ef2bf8b7f93bad98155fa37daec74db0c4cbeda6c6f1dba9d36558252');
      expect(base64Encode(clientPub.bytes),
          'wwb7DvK/i3+TutmBVfo32ux02wxMvtpsbx26nTZVglI=');
      expect(_hexOf(serverPub.bytes),
          'db48257e1237976a74ad8cfedca00213408fe89ac6251f1b930245f242b5c31a');
      expect(base64Encode(serverPub.bytes),
          '20glfhI3l2p0rYz+3KACE0CP6JrGJR8bkwJF8kK1wxo=');

      final shared = await lanX25519SharedSecret(
        ephemeral: clientPair,
        peerPublicKey: serverPub.bytes,
      );
      expect(_hexOf(shared),
          '9502af7a4b678841b839429623a09a23f6cc551836e48a52c0e4faf4b9d3b06e');

      // V3 states the transcript directly (its server_challenge is not part of
      // the published vector), so this pins the HKDF split with real X25519
      // material; the transcript-hash shape itself is pinned by V1 and V2.
      final keys = await lanDeriveSessionKeys(
        sharedSecret: shared,
        transcript: _hex(
            '8e5911e2f56799f9ce6bb8b34d2b3eadf700eba195b079182a3fb63275060c3b'),
      );
      expect(_hexOf(keys.clientToServer),
          '5132205549efb35f4c61cb5523dc2ef36d21e74222ecb56e30b67c15fe5a0187');
      expect(_hexOf(keys.serverToClient),
          '245e49979d93e211bc45245137bdbb6860abc4d09bfc584a69dc959b7f080cb5');
    });

    test('client seal reproduces the hub ciphertext byte-for-byte', () async {
      // Derived with the V3 c2s key and a FIXED nonce (the hub seals with a
      // random 24B nonce — crypto.rs:170 — so the byte-exact assertion needs an
      // injected nonce; the production nonce stays random).
      final codec = LanSessionCodec(
        sealKey: _hex('5132205549efb35f4c61cb5523dc2ef36d21e74222ecb56e30b67c15fe5a0187'),
        openKey: _hex('245e49979d93e211bc45245137bdbb6860abc4d09bfc584a69dc959b7f080cb5'),
        nonceFactory: () => _hex('d4' * 24),
      );
      const ping = '{"proto":"v1","type":"PING",'
          '"msg_id":"11111111-2222-3333-4444-555555555555",'
          '"ts":1700000000000,"payload":{}}';

      final sealed = await codec.seal(utf8.encode(ping));
      expect(_hexOf(sealed.sublist(0, 24)), 'd4' * 24);
      expect(
        _hexOf(sealed.sublist(24)),
        '70668708a82cb201dae9c40dbfe5f8998b834b727e95b2df5eec98d464638593'
        '79f2ebb5ccbab9c77de128e95e1a273144fd57059c827674dac0696da6b0b7f5'
        '7f3a82eb2197cd1e22c907a904246d2f192ea3cd5c94807cb0116c1908c915eb'
        'dee86f9ece32d8d35cbde2c0d5ad813ca45ebe9e6b90b3c23664f443',
      );
      // ct || tag = plaintext + 16.
      expect(sealed.length, 24 + utf8.encode(ping).length + 16);
    });
  });

  group('V4 — AUTH_PROOF signature basis', () {
    test('ed25519 over the RAW server_challenge bytes, base64', () async {
      final challenge = _hex(
          '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff');
      expect(challenge, hasLength(32));

      final ed = Ed25519();
      final pair = await ed.newKeyPairFromSeed([..._hex('e0' * 31), 0xe1]);
      final pub = await pair.extractPublicKey();
      expect(_hexOf(pub.bytes),
          'af09593c1cb3f768e9637c4fb269aaf98c9985eab13ee17abf142df84b85d8ce');

      final sig = await ed.sign(challenge, keyPair: pair);
      expect(base64Encode(sig.bytes),
          'derSAzPyPc8Cw8kdlZ2wxZ7Qa1cKgSPmo7FvfPEGUXIVeuJCuR8E/kKcUGaWNOB8q2/hELwcV7vpMELa37GdCA==');

      // Guard against the hex-string basis: signing the 64 ASCII chars is a
      // DIFFERENT message and must produce a different signature.
      final wrong = await ed.sign(utf8.encode(_hexOf(challenge)), keyPair: pair);
      expect(base64Encode(wrong.bytes),
          isNot('derSAzPyPc8Cw8kdlZ2wxZ7Qa1cKgSPmo7FvfPEGUXIVeuJCuR8E/kKcUGaWNOB8q2/hELwcV7vpMELa37GdCA=='));
    });
  });

  group('V5 — CFRG XChaCha20-Poly1305 A.3.1 primitive sanity', () {
    // The official vector carries a 12-byte AAD, while QCopy traffic is sealed
    // with EMPTY AAD (crypto.rs:175 `cipher.encrypt(nonce, plaintext)`), so this
    // asserts the ENGINE (key/nonce/ct/tag handling) rather than the wire codec.
    // The wire codec itself is pinned byte-for-byte by V3 above.
    const key = '808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f';
    const nonce = '404142434445464748494a4b4c4d4e4f5051525354555657';
    const aad = '50515253c0c1c2c3c4c5c6c7';
    const plaintext =
        "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    const cipherText =
        'bd6d179d3e83d43b9576579493c0e939572a1700252bfaccbed2902c21396cbb'
        '731c7f1b0b4aa6440bf3a82f4eda7e39ae64c6708c54c216cb96b72e1213b4522'
        'f8c9ba40db5d945b11b69b982c1bb9e3f3fac2bc369488f76b2383565d3fff921'
        'f9664c97637da9768812f615c68b13b52e';
    const tag = 'c0875924c1c7987947deafd8780acf49';

    test('AEAD engine reproduces the draft vector', () async {
      final box = await LanSessionCodec.aead.encrypt(
        utf8.encode(plaintext),
        secretKey: SecretKey(_hex(key)),
        nonce: _hex(nonce),
        aad: _hex(aad),
      );
      expect(_hexOf(box.cipherText), cipherText);
      expect(_hexOf(box.mac.bytes), tag);
    });

    test('dropping the AAD breaks authentication (so empty AAD is a choice)',
        () async {
      final box = await LanSessionCodec.aead.encrypt(
        utf8.encode(plaintext),
        secretKey: SecretKey(_hex(key)),
        nonce: _hex(nonce),
        aad: _hex(aad),
      );
      await expectLater(
        LanSessionCodec.aead.decrypt(
          box,
          secretKey: SecretKey(_hex(key)),
          // aad omitted — must not verify.
        ),
        throwsA(isA<Object>()),
      );
    });

    test('codec seal frame is nonce || ciphertext || tag with empty AAD', () async {
      final codec = LanSessionCodec(
        sealKey: _hex(key),
        openKey: _hex(key),
        nonceFactory: () => _hex(nonce),
      );
      final sealed = await codec.seal(utf8.encode(plaintext));
      expect(_hexOf(sealed.sublist(0, 24)), nonce);
      expect(sealed.length, 24 + utf8.encode(plaintext).length + 16);
      // Opens back to the exact plaintext (empty AAD both ways).
      expect(utf8.decode(await codec.open(sealed)), plaintext);
    });
  });

  group('LanSessionCodec behaviour', () {
    test('seal/open roundtrip with a fresh random nonce per frame', () async {
      final keys = await lanDeriveSessionKeys(
        sharedSecret: _hex('11' * 32),
        transcript: _hex('22' * 32),
      );
      final client = LanSessionCodec.clientSide(keys);
      final server = LanSessionCodec.serverSide(keys);

      final a = await client.seal(utf8.encode('{"type":"PING"}'));
      final b = await client.seal(utf8.encode('{"type":"PING"}'));
      expect(a, isNot(b), reason: 'nonce must be random per frame');
      expect(_hexOf(await server.open(a)), _hexOf(utf8.encode('{"type":"PING"}')));

      final pong = await server.seal(utf8.encode('{"type":"PONG"}'));
      expect(_hexOf(await client.open(pong)), _hexOf(utf8.encode('{"type":"PONG"}')));
    });

    test('tampered ciphertext is rejected, not returned', () async {
      final codec = LanSessionCodec(
        sealKey: _hex('42' * 32),
        openKey: _hex('42' * 32),
      );
      final sealed = await codec.seal(utf8.encode('secret'));
      sealed[sealed.length - 1] ^= 0xff;
      await expectLater(codec.open(sealed),
          throwsA(isA<LanSessionDecryptException>()));
    });

    test('truncated wire (below nonce+tag overhead) fails fast', () async {
      final codec = LanSessionCodec(
        sealKey: _hex('42' * 32),
        openKey: _hex('42' * 32),
      );
      await expectLater(codec.open(List<int>.filled(39, 0)),
          throwsA(isA<LanSessionDecryptException>()));
    });

    test('keys are directional: a reflected frame fails the MAC', () async {
      // Client seals c2s / opens s2c; hub seals s2c / opens c2s (crypto.rs:153-167).
      // The security property is that neither side can re-open what IT sealed,
      // so a middlebox echoing our own outbound frame back to us is rejected —
      // and an echoed inbound frame is rejected by the hub for the same reason.
      final keys = await lanDeriveSessionKeys(
        sharedSecret: _hex('11' * 32),
        transcript: _hex('22' * 32),
      );
      final client = LanSessionCodec.clientSide(keys);
      final server = LanSessionCodec.serverSide(keys);

      final outbound = await client.seal(utf8.encode('{"type":"PING"}'));
      expect(utf8.decode(await server.open(outbound)), '{"type":"PING"}');
      await expectLater(client.open(outbound),
          throwsA(isA<LanSessionDecryptException>()));

      final inbound = await server.seal(utf8.encode('{"type":"PONG"}'));
      expect(utf8.decode(await client.open(inbound)), '{"type":"PONG"}');
      await expectLater(server.open(inbound),
          throwsA(isA<LanSessionDecryptException>()));

      // A frame sealed with s2c cannot be opened by anything holding only c2s.
      final c2sOnly = LanSessionCodec(
        sealKey: keys.clientToServer,
        openKey: keys.clientToServer,
      );
      await expectLater(c2sOnly.open(inbound),
          throwsA(isA<LanSessionDecryptException>()));
    });

    test('wrong key cannot open', () async {
      final sealed = await LanSessionCodec(
        sealKey: _hex('01' * 32),
        openKey: _hex('01' * 32),
      ).seal(utf8.encode('x'));
      await expectLater(
          LanSessionCodec(
            sealKey: _hex('02' * 32),
            openKey: _hex('02' * 32),
          ).open(sealed),
          throwsA(isA<LanSessionDecryptException>()));
    });
  });

  group('fingerprint pin', () {
    test('lanServerFingerprint16 = hex(sha256(pem))[:16] lowercase', () async {
      const pem =
          '-----BEGIN CERTIFICATE-----\nYWJj\n-----END CERTIFICATE-----';
      final fp = await lanServerFingerprint16(pem);
      expect(fp, hasLength(16));
      expect(fp, matches(RegExp(r'^[0-9a-f]{16}$')));
      // Identical to the pairing client's TOFU anchor computation.
      expect(fp, await computeLanFingerprint(pem));
    });
  });
}

Uint8List _hex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
