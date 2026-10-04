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
import { SessionCrypto } from "../miniprogram/utils/crypto/session";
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
