/**
 * Session key agreement (T-49) — mirrors hub crates/gateway/src/crypto.rs.
 *
 * shared     = X25519(own_eph, peer_eph)
 * transcript = SHA256("qcopy-lan-v1" || server_challenge || client_eph || server_eph || fp16)
 * okm        = HKDF-SHA256(shared, salt=transcript, info="qcopy-session", 64)
 * c2s = okm[0..32], s2c = okm[32..64]
 */
import * as nacl from "tweetnacl-ts";
import { sha256 } from "./sha256";
import { hkdf_sha256 } from "./hkdf";

export const LAN_PROTOCOL_ID = "qcopy-lan-v1";
export const HKDF_INFO = "qcopy-session";
export const X25519_PUB_LEN = 32;
export const CHALLENGE_LEN = 32;

export interface SessionKeys {
  /** Client seals, server opens. */
  client_to_server: Uint8Array;
  /** Server seals, client opens. */
  server_to_client: Uint8Array;
}

export function generate_ephemeral(): nacl.BoxKeyPair {
  return nacl.box_keyPair();
}

export function x25519_shared(own: nacl.BoxKeyPair, peerPub: Uint8Array): Uint8Array {
  return nacl.scalarMult(own.secretKey, peerPub);
}

export function transcript_hash(
  server_challenge: Uint8Array,
  client_eph_pub: Uint8Array,
  server_eph_pub: Uint8Array,
  fingerprint_hex16: string,
): Uint8Array {
  const parts = [
    new TextEncoder().encode(LAN_PROTOCOL_ID),
    server_challenge,
    client_eph_pub,
    server_eph_pub,
    new TextEncoder().encode(fingerprint_hex16),
  ];
  const total = parts.reduce((n, p) => n + p.length, 0);
  const buf = new Uint8Array(total);
  let off = 0;
  for (const p of parts) {
    buf.set(p, off);
    off += p.length;
  }
  return sha256(buf);
}

export function derive_session_keys(shared: Uint8Array, transcript: Uint8Array): SessionKeys {
  const okm = hkdf_sha256(shared, transcript, new TextEncoder().encode(HKDF_INFO), 64);
  return {
    client_to_server: okm.slice(0, 32),
    server_to_client: okm.slice(32, 64),
  };
}
