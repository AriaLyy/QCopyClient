/**
 * Client-side AUTH handshake (T-49) — the mini-program twin of
 * hub connection.rs's PAIR_BY_CODE/AUTH flows.
 *
 * Flow: `start()` → send AUTH (or PAIR_BY_CODE+auto-AUTH) → `on_challenge()`
 * installs the session codec and returns the AUTH_PROOF payload to send →
 * the next frame is AUTH_OK (device binding complete).
 */
import * as nacl from "tweetnacl-ts";
import { b64_decode, b64_encode } from "../codec/base64";
import { sha256 } from "../crypto/sha256";
import {
  derive_session_keys,
  generate_ephemeral,
  transcript_hash,
  x25519_shared,
  CHALLENGE_LEN,
} from "../crypto/keys";
import { SessionCrypto } from "../crypto/session";
import { Envelope, new_envelope, serde_json_value } from "./codec";

export interface AuthStartPayload {
  device_id: string;
  client_challenge: string; // 32-byte hex
}

export interface AuthProofPayload {
  signature: string; // b64(ed25519_sign(server_challenge))
  client_ephemeral_x25519_pub: string; // b64
}

export interface AuthChallengePayload {
  server_challenge: string; // hex
  server_cert_pem: string;
  ts: number;
  nonce: string;
  server_ephemeral_x25519_pub: string; // b64
}

export interface PairByCodePayload {
  pair_code: string;
  device_name: string;
  platform: string;
  client_ed25519_pubkey: string; // hex
}

export class ClientHandshake {
  private readonly signing: nacl.SignKeyPair;
  private ephemeral: nacl.BoxKeyPair | null = null;
  private clientChallenge = "";

  constructor(signing?: nacl.SignKeyPair) {
    this.signing = signing ?? nacl.sign_keyPair();
  }

  /** Hex ed25519 public key (registration payload field). */
  get pubkey_hex(): string {
    return to_hex(this.signing.publicKey);
  }

  /** Hex ed25519 secret key — pairing output persisted to storage (T-50). */
  get secret_key_hex(): string {
    return to_hex(this.signing.secretKey);
  }

  /** Builds the PAIR_BY_CODE payload (hub registers then challenges). */
  pair_by_code(pair_code: string, device_name: string): Envelope<PairByCodePayload> {
    return new_envelope("PAIR_BY_CODE", now_ms(), {
      pair_code: pair_code.toUpperCase(),
      device_name,
      platform: "miniprogram",
      client_ed25519_pubkey: this.pubkey_hex,
    });
  }

  /** Builds the AUTH step-1 payload for an already-paired device. */
  start(device_id: string): Envelope<AuthStartPayload> {
    this.clientChallenge = to_hex(nacl.randomBytes(CHALLENGE_LEN));
    return new_envelope("AUTH", now_ms(), {
      device_id,
      client_challenge: this.clientChallenge,
    });
  }

  /**
   * Consumes AUTH_CHALLENGE: verifies the fingerprint, derives session keys,
   * and returns (proof, codec). `pinned_fp16` comes from pairing-time storage;
   * a mismatch is a hard MITM signal.
   */
  on_challenge(
    challenge: Envelope<serde_json_value>,
    pinned_fp16: string,
  ): { proof: Envelope<AuthProofPayload>; crypto: SessionCrypto } {
    if (challenge.payload === null || typeof challenge.payload !== "object" || Array.isArray(challenge.payload)) {
      throw new Error("SCHEMA_INVALID");
    }
    const p = challenge.payload as { [key: string]: serde_json_value };
    const server_challenge_hex = str(p["server_challenge"]);
    const cert_pem = str(p["server_cert_pem"]);
    const server_eph_b64 = str(p["server_ephemeral_x25519_pub"]);

    const fp16 = fingerprint16(cert_pem);
    if (pinned_fp16 !== "" && pinned_fp16 !== fp16) {
      throw new Error("FINGERPRINT_MISMATCH");
    }

    const server_challenge = from_hex(server_challenge_hex);
    if (server_challenge.length !== CHALLENGE_LEN) {
      throw new Error("SCHEMA_INVALID");
    }
    this.ephemeral = generate_ephemeral();
    const client_eph_pub = this.ephemeral.publicKey;
    const server_eph = from_b64(server_eph_b64);
    const shared = x25519_shared(this.ephemeral, server_eph);
    const transcript = transcript_hash(server_challenge, client_eph_pub, server_eph, fp16);
    const crypto = SessionCrypto.client_side(derive_session_keys(shared, transcript));

    const sig = nacl.sign_detached(server_challenge, this.signing.secretKey);
    const proof = new_envelope("AUTH_PROOF", now_ms(), {
      signature: b64_encode(sig),
      client_ephemeral_x25519_pub: b64_encode(client_eph_pub),
    } as AuthProofPayload);
    return { proof, crypto };
  }
}

/** hex(sha256(cert_pem))[:16] — must equal the hub-side fingerprint. */
export function fingerprint16(cert_pem: string): string {
  const digest = sha256(new TextEncoder().encode(cert_pem));
  return to_hex(digest.subarray(0, 8));
}

function str(v: serde_json_value | undefined): string {
  if (typeof v !== "string") throw new Error("SCHEMA_INVALID");
  return v;
}

function to_hex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function from_hex(text: string): Uint8Array {
  const out = new Uint8Array(text.length >>> 1);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(text.substr(i * 2, 2), 16);
  return out;
}

function from_b64(text: string): Uint8Array {
  return b64_decode(text);
}

function now_ms(): number {
  return Date.now();
}
