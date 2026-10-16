// T-49: crypto primitive vectors + handshake symmetry.
import { describe, expect, it } from "vitest";
import * as nacl from "tweetnacl-ts";
import { sha256, hex, unhex } from "../miniprogram/utils/crypto/sha256";
import { hmac_sha256 } from "../miniprogram/utils/crypto/hmac";
import { hkdf_sha256 } from "../miniprogram/utils/crypto/hkdf";
import {
  derive_session_keys,
  transcript_hash,
  x25519_shared,
  generate_ephemeral,
} from "../miniprogram/utils/crypto/keys";
import { SessionCrypto, SECRETBOX_OVERHEAD } from "../miniprogram/utils/crypto/session";
import { xchacha20poly1305 } from "@noble/ciphers/chacha";
import { b64_encode, b64_decode } from "../miniprogram/utils/codec/base64";

const fp = "aabbccddeeff0011";

describe("sha256 (FIPS vectors)", () => {
  it("empty string", () => {
    expect(hex(sha256(new Uint8Array(0)))).toBe(
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    );
  });
  it('"abc"', () => {
    expect(hex(sha256(new TextEncoder().encode("abc")))).toBe(
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    );
  });
  it("two-block message", () => {
    expect(hex(sha256(new TextEncoder().encode("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")))).toBe(
      "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
    );
  });
});

describe("hmac-sha256 (RFC 4231 TC2)", () => {
  it("key 'Jefe', data 'what do ya want for nothing?'", () => {
    const out = hmac_sha256(
      new TextEncoder().encode("Jefe"),
      new TextEncoder().encode("what do ya want for nothing?"),
    );
    expect(hex(out)).toBe(
      "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
    );
  });
});

describe("hkdf-sha256 (RFC 5869 Test Case 1)", () => {
  it("IKM 0x0b x22, salt 000102..., info f0f1..., L=42", () => {
    const ikm = new Uint8Array(22).fill(0x0b);
    const salt = unhex("000102030405060708090a0b0c");
    const info = unhex("f0f1f2f3f4f5f6f7f8f9");
    const okm = hkdf_sha256(ikm, salt, info, 42);
    expect(hex(okm)).toBe(
      "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865",
    );
  });
});

describe("session derivation (mirrors hub crypto.rs)", () => {
  const challenge = unhex("00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff");

  it("x25519 shared secret is symmetric", () => {
    const a = generate_ephemeral();
    const b = generate_ephemeral();
    const ab = x25519_shared(a, b.publicKey);
    const ba = x25519_shared(b, a.publicKey);
    expect(hex(ab)).toBe(hex(ba));
  });

  it("deterministic derivation with directional split", () => {
    const shared = unhex("11".repeat(32));
    const transcript = transcript_hash(challenge, unhex("22".repeat(32)), unhex("33".repeat(32)), fp);
    const k1 = derive_session_keys(shared, transcript);
    const k2 = derive_session_keys(shared, transcript);
    expect(hex(k1.client_to_server)).toBe(hex(k2.client_to_server));
    expect(hex(k1.server_to_client)).toBe(hex(k2.server_to_client));
    expect(hex(k1.client_to_server)).not.toBe(hex(k1.server_to_client));
  });

  it("transcript binds every input (fp swap changes keys)", () => {
    const shared = unhex("11".repeat(32));
    const t1 = transcript_hash(challenge, unhex("22".repeat(32)), unhex("33".repeat(32)), fp);
    const t2 = transcript_hash(challenge, unhex("22".repeat(32)), unhex("33".repeat(32)), "ffffffffffffffff");
    expect(hex(derive_session_keys(shared, t1).client_to_server)).not.toBe(
      hex(derive_session_keys(shared, t2).client_to_server),
    );
  });
});

describe("xchacha20poly1305 (CFRG draft-irtf-cfrg-xchacha A.3)", () => {
  const key = unhex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f");
  const nonce = unhex("404142434445464748494a4b4c4d4e4f5051525354555657");
  const aad = unhex("50515253c0c1c2c3c4c5c6c7");
  const msg =
    "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
  const pt = new TextEncoder().encode(msg);

  it("A.3.2 AEAD vector WITH its AD — proves real XChaCha20-Poly1305, not XSalsa20", () => {
    const ct = xchacha20poly1305(key, nonce, aad).encrypt(pt);
    expect(ct.length).toBe(114 + 16);
    // draft-irtf-cfrg-xchacha A.3.2: ciphertext||tag begins bd6d...e939.
    // The old nacl.secretbox (XSalsa20-Poly1305) cannot produce this even
    // with the same key/nonce, since the nonce layout/keystream differ.
    expect(hex(ct).startsWith("bd6d179d3e83d43b9576579493c0e939")).toBe(true);
    expect(new TextDecoder().decode(xchacha20poly1305(key, nonce, aad).decrypt(ct))).toBe(msg);
    // AAD participates in the MAC: empty-AAD decrypt must fail.
    expect(() => xchacha20poly1305(key, nonce).decrypt(ct)).toThrow();
  });
});

describe("SessionCrypto", () => {
  it("client/server directional keys interoperate", () => {
    const keys = derive_session_keys(
      unhex("44".repeat(32)),
      transcript_hash(unhex("55".repeat(32)), unhex("66".repeat(32)), unhex("77".repeat(32)), fp),
    );
    const client = SessionCrypto.client_side(keys);
    const server = SessionCrypto.server_side(keys);

    const sealed = client.seal(new TextEncoder().encode("ping"));
    expect(new TextDecoder().decode(server.open(sealed)!)).toBe("ping");
    const reply = server.seal(new TextEncoder().encode("pong"));
    expect(new TextDecoder().decode(client.open(reply)!)).toBe("pong");
  });

  it("randomized nonce + tamper rejection", () => {
    const c = SessionCrypto.new(unhex("88".repeat(32)));
    const a = c.seal(new TextEncoder().encode("x"));
    const b = c.seal(new TextEncoder().encode("x"));
    expect(hex(a)).not.toBe(hex(b));
    a[a.length - 1] ^= 0xff;
    expect(c.open(a)).toBeFalsy();
  });

  it("XChaCha wire layout: nonce || ct || tag, byte-identical to the primitive (empty AAD)", () => {
    const key = unhex("99".repeat(32));
    const c = SessionCrypto.new(key);
    const msg = new TextEncoder().encode("layout probe");
    const wire = c.seal(msg);
    expect(wire.length).toBe(msg.length + SECRETBOX_OVERHEAD);
    // seal == nonce(24) || xchacha20poly1305(key, nonce).encrypt(pt) — i.e. the
    // same primitive the hub uses after 618f65c, empty AAD, tag appended.
    const replayed = xchacha20poly1305(key, wire.subarray(0, 24)).encrypt(msg);
    expect(hex(wire.subarray(24))).toBe(hex(replayed));
    // open splits nonce=wire[0..24], ct=wire[24..len-16], tag=wire[len-16..].
    expect(new TextDecoder().decode(c.open(wire)!)).toBe("layout probe");
  });

  it("empty-AAD roundtrip + full tamper matrix", () => {
    const key = unhex("77".repeat(32));
    const other = unhex("ee".repeat(32));
    const c = SessionCrypto.new(key);
    const wire = c.seal(new TextEncoder().encode("tamper me"));

    const flip = (w: Uint8Array, i: number) => {
      const copy = w.slice();
      copy[i] ^= 0xff;
      return copy;
    };
    expect(c.open(wire)).toBeTruthy(); // baseline roundtrip
    expect(c.open(flip(wire, 24))).toBeNull(); // ciphertext bit-flip
    expect(c.open(flip(wire, wire.length - 1))).toBeNull(); // tag byte
    expect(c.open(flip(wire, wire.length - 16))).toBeNull(); // tag start
    expect(c.open(flip(wire, 0))).toBeNull(); // nonce byte (wrong keystream)
    expect(SessionCrypto.new(other).open(wire)).toBeNull(); // wrong key
    expect(c.open(wire.subarray(0, SECRETBOX_OVERHEAD - 1))).toBeNull(); // truncated
    expect(c.open(new Uint8Array(0))).toBeNull(); // empty
  });
});

describe("base64", () => {
  it("RFC 4648 vectors", () => {
    expect(b64_encode(new TextEncoder().encode("foobar"))).toBe("Zm9vYmFy");
    expect(b64_encode(new TextEncoder().encode("fo"))).toBe("Zm8=");
    expect(new TextDecoder().decode(b64_decode("Zm9vYmFy"))).toBe("foobar");
  });
});

describe("tweetnacl interop sanity", () => {
  it("ed25519 sign_detached verifies", () => {
    const kp = nacl.sign_keyPair();
    const msg = unhex("00" + "112233445566778899aabbccddeeff00112233445566778899aabbccddeeff");
    const sig = nacl.sign_detached(msg, kp.secretKey);
    expect(nacl.sign_detached_verify(msg, sig, kp.publicKey)).toBe(true);
  });
});
