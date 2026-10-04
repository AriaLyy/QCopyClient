/**
 * One-shot LAN pairing session (T-50): dial → PAIR_BY_CODE → AUTH_OK,
 * persisting the pairing state on success. Reused by T-51's resident
 * connection for the post-pairing sync session.
 */
import { encode_frame } from "./frame_buffer";
import { LanSocket } from "./tcp";
import {
  decode_envelope,
  encode_envelope,
  Envelope,
  new_envelope,
  serde_json_value,
} from "../protocol/codec";
import { ClientHandshake, fingerprint16 } from "../protocol/handshake";
import { PairingState, save_pairing } from "../store/storage";

/** Dial timeout per attempt. */
const CONNECT_TIMEOUT_MS = 8000;

export interface PairOptions {
  host: string;
  port: number;
  pair_code: string;
  device_name: string;
  /** Pinned fingerprint from QR ("": trust-on-first-use over LAN + code). */
  pinned_fp16?: string;
}

/**
 * Runs the pairing flow and resolves with the persisted state.
 * Errors surface as Error with contract codes (BLOCKED/PAIRING_USED/...).
 */
export async function pair_with_code(opts: PairOptions): Promise<PairingState> {
  const handshake = new ClientHandshake();
  let socket: LanSocket | null = new LanSocket({
    onFrame: (frame) => {
      const envelope = decode_envelope(frame);
      pending_resolvers.shift()?.(envelope);
    },
    onClose: (err) => {
      fail_all(new Error(err ?? "connection closed"));
    },
  });

  const pending_resolvers: ((e: Envelope<serde_json_value>) => void)[] = [];
  const fail_all = (e: Error) => {
    while (pending_resolvers.length) {
      pending_resolvers.shift()?.(null as unknown as Envelope<serde_json_value>);
    }
    pending_resolvers.length = 0;
  };

  const next_frame = (timeoutMs: number): Promise<Envelope<serde_json_value>> =>
    new Promise((resolve, reject) => {
      let settled = false;
      pending_resolvers.push((e) => {
        if (settled) return;
        settled = true;
        if (e === (null as unknown)) reject(new Error("connection closed"));
        else resolve(e);
      });
      setTimeout(() => {
        if (settled) return;
        settled = true;
        reject(new Error("timeout"));
      }, timeoutMs);
    });

  try {
    await with_timeout(socket.connect(opts.host, opts.port), CONNECT_TIMEOUT_MS, "connect timeout");

    // Step 1: PAIR_BY_CODE (server replies with AUTH_CHALLENGE directly).
    await socket.write(encode_frame(encode_envelope(handshake.pair_by_code(opts.pair_code, opts.device_name))));
    const challenge = await next_frame(6000);
    if (challenge.kind !== "AUTH_CHALLENGE") {
      const code = (challenge.payload as { code?: string })["code"] ?? challenge.kind;
      throw new Error(`PAIR_FAIL:${code}`);
    }

    // Step 2: proof (fingerprint check happens inside on_challenge).
    const { proof, crypto } = handshake.on_challenge(challenge, opts.pinned_fp16 ?? "");
    await socket.write(encode_frame(encode_envelope(proof)));

    // Step 3: AUTH_OK (plaintext per contract v1.2).
    const ok = await next_frame(6000);
    if (ok.kind !== "AUTH_OK") {
      throw new Error(`AUTH_FAIL:${ok.kind}`);
    }
    const okPayload = (ok.payload ?? {}) as { device_id?: string };
    const device_id = String(okPayload["device_id"] ?? "");

    // Re-key: AUTH_OK is the last plaintext frame; the business codec is
    // handed to the resident session in T-51 — here we persist identity.
    const state: PairingState = {
      device_id,
      secret_key_hex: handshake.secret_key_hex,
      public_key_hex: handshake.pubkey_hex,
      host: opts.host,
      port: opts.port,
      pinned_fp16: opts.pinned_fp16 ?? fingerprint_of(challenge),
      device_name: opts.device_name,
    };
    save_pairing(state);
    void crypto;
    socket.close();
    socket = null;
    return state;
  } finally {
    socket?.close();
  }
}

function with_timeout<T>(p: Promise<T>, ms: number, message: string): Promise<T> {
  return Promise.race([
    p,
    new Promise<T>((_, reject) => setTimeout(() => reject(new Error(message)), ms)),
  ]);
}

function fingerprint_of(challenge: Envelope<serde_json_value>): string {
  const p = challenge.payload as { server_cert_pem?: string };
  if (!p.server_cert_pem) return "";
  return fingerprint16(p.server_cert_pem);
}

function to_hex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}
