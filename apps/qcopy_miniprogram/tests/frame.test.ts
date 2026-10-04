// T-48: frame splitter tests (mirrors hub frame.rs suite).
import { describe, expect, it } from "vitest";
import { encode_frame, FrameBuffer, FrameError, MAX_FRAME_BYTES } from "../miniprogram/utils/net/frame_buffer";

function be32(n: number): Uint8Array {
  return new Uint8Array([(n >>> 24) & 0xff, (n >>> 16) & 0xff, (n >>> 8) & 0xff, n & 0xff]);
}

describe("FrameBuffer", () => {
  it("roundtrips a small frame", () => {
    const fb = new FrameBuffer();
    const frames = fb.feed(encode_frame(new TextEncoder().encode("hello")));
    expect(frames).toHaveLength(1);
    expect(new TextDecoder().decode(frames[0])).toBe("hello");
  });

  it("preserves boundaries across multiple frames in one chunk", () => {
    const fb = new FrameBuffer();
    const chunk = new Uint8Array([
      ...encode_frame(new TextEncoder().encode("one")),
      ...encode_frame(new TextEncoder().encode("two-two")),
    ]);
    const frames = fb.feed(chunk);
    expect(frames.map((f) => new TextDecoder().decode(f))).toEqual(["one", "two-two"]);
  });

  it("assembles frames split across arbitrary chunk boundaries", () => {
    const fb = new FrameBuffer();
    const whole = encode_frame(new TextEncoder().encode("split-across-writes"));
    const got: Uint8Array[] = [];
    for (const byte of whole) {
      got.push(...fb.feed(new Uint8Array([byte])));
    }
    expect(got).toHaveLength(1);
    expect(new TextDecoder().decode(got[0])).toBe("split-across-writes");
  });

  it("holds a partial payload until complete", () => {
    const fb = new FrameBuffer();
    const whole = encode_frame(new Uint8Array([1, 2, 3, 4, 5]));
    expect(fb.feed(whole.subarray(0, 3))).toHaveLength(0);
    expect(fb.feed(whole.subarray(3))).toHaveLength(1);
  });

  it("rejects zero-length announcements", () => {
    const fb = new FrameBuffer();
    expect(() => fb.feed(be32(0))).toThrow(FrameError);
  });

  it("rejects oversized announcements before allocation", () => {
    const fb = new FrameBuffer();
    expect(() => fb.feed(be32(MAX_FRAME_BYTES + 1))).toThrow(FrameError);
  });
});

describe("encode_frame", () => {
  it("writes a 4-byte big-endian length prefix", () => {
    const framed = encode_frame(new Uint8Array([9, 8, 7]));
    expect(framed.length).toBe(7);
    expect(Array.from(framed.subarray(0, 4))).toEqual([0, 0, 0, 3]);
  });

  it("rejects empty payloads locally", () => {
    expect(() => encode_frame(new Uint8Array(0))).toThrow(FrameError);
  });
});
