/**
 * HMAC-SHA256 (RFC 2104) built on the local sha256 (T-49).
 */
import { sha256 } from "./sha256";

const BLOCK = 64;

export function hmac_sha256(key: Uint8Array, message: Uint8Array): Uint8Array {
  let k = key;
  if (k.length > BLOCK) k = sha256(k);
  const padded = new Uint8Array(BLOCK);
  padded.set(k);

  const inner = new Uint8Array(BLOCK + message.length);
  const outer = new Uint8Array(BLOCK + 32);
  for (let i = 0; i < BLOCK; i++) {
    inner[i] = padded[i] ^ 0x36;
    outer[i] = padded[i] ^ 0x5c;
  }
  inner.set(message, BLOCK);
  outer.set(sha256(inner), BLOCK);
  return sha256(outer);
}
