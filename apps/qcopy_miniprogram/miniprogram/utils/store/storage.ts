/**
 * Persistent pairing state (T-50): device identity + hub coordinates.
 *
 * The ed25519 keypair IS the device identity — it lives in wx storage
 * (per-user sandbox). The pinned server fingerprint guards every future
 * AUTH exchange (MITM hard-stop).
 */

export interface PairingState {
  device_id: string;
  /** hex ed25519 secret key (64B = seed||pub). */
  secret_key_hex: string;
  /** hex ed25519 public key (32B). */
  public_key_hex: string;
  /** Hub host (IP literal). */
  host: string;
  /** Hub LAN gateway port (9443). */
  port: number;
  /** hex(sha256(server_cert_pem))[:16], pinned at pairing time. */
  pinned_fp16: string;
  /** User-visible device name. */
  device_name: string;
}

const KEY = "qcopy_pairing_v1";

export function load_pairing(): PairingState | null {
  try {
    const raw = wx.getStorageSync(KEY);
    if (typeof raw === "string" && raw.length > 0) {
      return JSON.parse(raw) as PairingState;
    }
  } catch {
    // corrupted storage — fall through to null
  }
  return null;
}

export function save_pairing(state: PairingState): void {
  wx.setStorageSync(KEY, JSON.stringify(state));
}

export function clear_pairing(): void {
  try {
    wx.removeStorageSync(KEY);
  } catch {
    // best-effort
  }
}
