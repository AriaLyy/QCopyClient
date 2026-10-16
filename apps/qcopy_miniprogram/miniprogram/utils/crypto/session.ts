/**
 * Directional session codec (T-49) — mirrors hub SessionCrypto.
 *
 * AEAD is XChaCha20-Poly1305 (hub commit 618f65c switched away from
 * XSalsa20-Poly1305 / nacl.secretbox); this module follows.
 *
 * Wire layout is unchanged: `nonce(24) || ciphertext || tag(16)`, empty AAD.
 * QCopy frames carry no associated data, so `seal`/`open` pass none.
 *
 * client_side: seals with c2s, opens s2c. Reflection (echoing the peer's
 * frame back) fails the MAC because the directions use different keys.
 */
import { xchacha20poly1305 } from "@noble/ciphers/chacha";
import * as nacl from "tweetnacl-ts";
import { SessionKeys } from "./keys";

export const SECRETBOX_OVERHEAD = 24 + 16;

export class SessionCrypto {
  private sealKey: Uint8Array;
  private openKey: Uint8Array;

  private constructor(sealKey: Uint8Array, openKey: Uint8Array) {
    this.sealKey = sealKey;
    this.openKey = openKey;
  }

  /** Symmetric single-key codec (tests). */
  static new(key: Uint8Array): SessionCrypto {
    return new SessionCrypto(key, key);
  }

  /** Client: seals c2s, opens s2c. */
  static client_side(keys: SessionKeys): SessionCrypto {
    return new SessionCrypto(keys.client_to_server, keys.server_to_client);
  }

  /** Server: seals s2c, opens c2s. */
  static server_side(keys: SessionKeys): SessionCrypto {
    return new SessionCrypto(keys.server_to_client, keys.client_to_server);
  }

  /** Seals plaintext into `nonce || ciphertext || tag` wire bytes. */
  seal(plaintext: Uint8Array): Uint8Array {
    const nonce = nacl.randomBytes(24);
    const sealed = xchacha20poly1305(this.sealKey, nonce).encrypt(plaintext);
    const out = new Uint8Array(24 + sealed.length);
    out.set(nonce);
    out.set(sealed, 24);
    return out;
  }

  /** Opens `nonce || ciphertext || tag` wire bytes; null on any failure. */
  open(wire: Uint8Array): Uint8Array | null {
    if (wire.length < SECRETBOX_OVERHEAD) return null;
    const nonce = wire.subarray(0, 24);
    const ctAndTag = wire.subarray(24);
    try {
      return xchacha20poly1305(this.openKey, nonce).decrypt(ctAndTag);
    } catch {
      return null;
    }
  }
}
