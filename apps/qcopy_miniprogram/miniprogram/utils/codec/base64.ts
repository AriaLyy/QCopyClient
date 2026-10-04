/**
 * Standard-alphabet base64 (T-48). Hand-rolled so both the WeChat runtime
 * and vitest behave identically (wx.arrayBufferToBase64 is deprecated and
 * pad/URL variants differ).
 */
const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

export function b64_encode(bytes: Uint8Array): string {
  let out = "";
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i];
    const b1 = i + 1 < bytes.length ? bytes[i + 1] : 0;
    const b2 = i + 2 < bytes.length ? bytes[i + 2] : 0;
    const n = (b0 << 16) | (b1 << 8) | b2;
    out += ALPHABET[(n >>> 18) & 63];
    out += ALPHABET[(n >>> 12) & 63];
    out += i + 1 < bytes.length ? ALPHABET[(n >>> 6) & 63] : "=";
    out += i + 2 < bytes.length ? ALPHABET[n & 63] : "=";
  }
  return out;
}

export function b64_decode(text: string): Uint8Array {
  const clean = text.replace(/[\s=]/g, "");
  const out: number[] = [];
  for (let i = 0; i < clean.length; i += 4) {
    const c0 = ALPHABET.indexOf(clean[i]);
    const c1 = ALPHABET.indexOf(clean[i + 1]);
    const c2 = i + 2 < clean.length ? ALPHABET.indexOf(clean[i + 2]) : -1;
    const c3 = i + 3 < clean.length ? ALPHABET.indexOf(clean[i + 3]) : -1;
    if (c0 < 0 || c1 < 0) throw new Error("invalid base64");
    const n = (c0 << 18) | (c1 << 12) | (c2 < 0 ? 0 : c2 << 6) | (c3 < 0 ? 0 : c3);
    out.push((n >>> 16) & 0xff);
    if (c2 >= 0) out.push((n >>> 8) & 0xff);
    if (c3 >= 0) out.push(n & 0xff);
  }
  return new Uint8Array(out);
}
