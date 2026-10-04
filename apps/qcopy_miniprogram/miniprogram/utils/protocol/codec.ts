/**
 * Wire envelope codec (T-49, contract §2.1) — shape-compatible with the hub
 * `Envelope<T>` and the Dart `message_codec` guards (proto=="v1", ≤4MB).
 */
import { MAX_FRAME_BYTES } from "../net/frame_buffer";

export const PROTO_VERSION = "v1";

export interface Envelope<P = Record<string, unknown>> {
  proto: string;
  /** Wire field name is "type" (serde rename on the hub side). */
  kind: string;
  msg_id: string;
  ts: number;
  payload: P;
}

export function new_envelope<P>(kind: string, ts: number, payload: P): Envelope<P> {
  return {
    proto: PROTO_VERSION,
    kind,
    msg_id: random_uuid(),
    ts,
    payload,
  };
}

export function encode_envelope(envelope: Envelope<unknown>): Uint8Array {
  return new TextEncoder().encode(JSON.stringify(envelope));
}

export function decode_envelope(frame: Uint8Array): Envelope<serde_json_value> {
  if (frame.length > MAX_FRAME_BYTES) {
    throw new Error("MSG_TOO_LARGE");
  }
  const parsed = JSON.parse(new TextDecoder().decode(frame)) as Envelope<serde_json_value>;
  if (parsed.proto !== PROTO_VERSION) {
    throw new Error("PROTO_MISMATCH");
  }
  if (typeof parsed.kind !== "string" || typeof parsed.ts !== "number") {
    throw new Error("SCHEMA_INVALID");
  }
  return parsed;
}

// Minimal JSON value alias (WeChat TS lib has no DOM `unknown` ergonomics).
export type serde_json_value =
  | string
  | number
  | boolean
  | null
  | serde_json_value[]
  | { [key: string]: serde_json_value };

function random_uuid(): string {
  const bytes = new Uint8Array(16);
  if (typeof wx !== "undefined" && wx.getRandomValues) {
    // WeChat runtime: synchronous crypto-random availability varies; fall
    // through to Math.random for v4 formatting when unavailable.
    try {
      const res = wx.getRandomValues({ length: 16, success: () => {} });
      const buf = (res as unknown as { randomValues?: ArrayBuffer })?.randomValues;
      if (buf) bytes.set(new Uint8Array(buf));
    } catch {
      fill_random(bytes);
    }
  } else {
    fill_random(bytes);
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // v4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant
  const hexs = Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return `${hexs.slice(0, 8)}-${hexs.slice(8, 12)}-${hexs.slice(12, 16)}-${hexs.slice(16, 20)}-${hexs.slice(20)}`;
}

function fill_random(bytes: Uint8Array): void {
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = Math.floor(Math.random() * 256);
  }
}
