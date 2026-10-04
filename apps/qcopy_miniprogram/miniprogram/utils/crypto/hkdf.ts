/**
 * HKDF-SHA256 (RFC 5869) — extract + expand (T-49).
 *
 * Mirrors the hub derivation (crates/gateway/src/crypto.rs) bit-for-bit.
 */
import { hmac_sha256 } from "./hmac";

export function hkdf_sha256(
  ikm: Uint8Array,
  salt: Uint8Array | null,
  info: Uint8Array,
  length: number,
): Uint8Array {
  const actualSalt = salt && salt.length > 0 ? salt : new Uint8Array(32);
  const prk = hmac_sha256(actualSalt, ikm);

  const blocks: Uint8Array[] = [];
  let prev = new Uint8Array(0);
  const n = Math.ceil(length / 32);
  for (let i = 1; i <= n; i++) {
    const input = new Uint8Array(prev.length + info.length + 1);
    input.set(prev);
    input.set(info, prev.length);
    input[input.length - 1] = i;
    const next = hmac_sha256(prk, input);
    prev = new Uint8Array(next);
    blocks.push(prev);
  }
  const out = new Uint8Array(length);
  let filled = 0;
  for (const block of blocks) {
    const want = Math.min(block.length, length - filled);
    out.set(block.subarray(0, want), filled);
    filled += want;
    if (filled >= length) break;
  }
  return out;
}
