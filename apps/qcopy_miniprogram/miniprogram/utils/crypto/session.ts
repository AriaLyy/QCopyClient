/**
 * Directional session codec (T-49) — mirrors hub SessionCrypto.
 *
 * client_side: seals with c2s, opens s2c. Reflection (echoing the peer's
 * frame back) fails the MAC because the directions use different keys.
 */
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

  /** Seals plaintext into `nonce || box` wire bytes. */
  seal(plaintext: Uint8Array): Uint8Array {
    const nonce = nacl.randomBytes(24);
    const box = nacl.secretbox(plaintext, nonce, this.sealKey);
    const out = new Uint8Array(24 + box.length);
    out.set(nonce);
    out.set(box, 24);
    return out;
  }

  /** Opens `nonce || box` wire bytes; null on any failure. */
  open(wire: Uint8Array): Uint8Array | null {
    if (wire.length < SECRETBOX_OVERHEAD) return null;
    const nonce = wire.subarray(0, 24);
    const box = wire.subarray(24);
    const opened = nacl.secretbox_open(box, nonce, this.openKey);
    return opened === undefined ? null : new Uint8Array(opened);
  }
}
