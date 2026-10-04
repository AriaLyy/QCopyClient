/**
 * Length-prefixed frame splitter (T-48, mirrors hub frame.rs).
 *
 * Wire: `[4-byte big-endian length][payload]`; zero-length frames and
 * payloads above MAX_FRAME_BYTES are protocol errors. The buffer is
 * deliberately allocation-light: it appends incoming chunks and slides a
 * cursor instead of re-copying per byte.
 */
export const MAX_FRAME_BYTES = 4 * 1024 * 1024;

export class FrameError extends Error {}

/** Minimal growable byte sink with a read cursor. */
class ByteCursor {
  private chunks: Uint8Array[] = [];
  private length = 0;
  private consumed = 0;

  get available(): number {
    return this.length - this.consumed;
  }

  push(data: Uint8Array): void {
    if (data.length === 0) return;
    this.chunks.push(data);
    this.length += data.length;
  }

  /** Reads n bytes from the cursor, or null if not yet available. */
  take(n: number): Uint8Array | null {
    if (this.available < n) return null;
    const out = new Uint8Array(n);
    let filled = 0;
    while (filled < n) {
      const head = this.chunks[0];
      const headStart = this.consumed;
      const headAvail = head.length - headStart;
      const want = Math.min(headAvail, n - filled);
      out.set(head.subarray(headStart, headStart + want), filled);
      filled += want;
      this.consumed += want;
      if (this.consumed === head.length) {
        this.chunks.shift();
        this.consumed = 0;
        this.length -= head.length;
      }
    }
    return out;
  }
}

function u32be(bytes: Uint8Array): number {
  return ((bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3]) >>> 0;
}

/**
 * Incremental frame parser: feed network chunks, collect whole frames.
 */
export class FrameBuffer {
  private cursor = new ByteCursor();
  private header: Uint8Array | null = null;

  /**
   * Feeds one network chunk; returns every complete frame, in order.
   * Throws FrameError on zero-length or oversized announcements.
   */
  feed(chunk: Uint8Array): Uint8Array[] {
    this.cursor.push(chunk);
    const frames: Uint8Array[] = [];
    for (;;) {
      if (this.header === null) {
        const head = this.cursor.take(4);
        if (head === null) break;
        const len = u32be(head);
        if (len === 0) throw new FrameError("empty frame");
        if (len > MAX_FRAME_BYTES) {
          throw new FrameError(`frame too large: ${len}`);
        }
        this.header = head;
      }
      const len = u32be(this.header);
      const payload = this.cursor.take(len);
      if (payload === null) break; // wait for more chunks
      frames.push(payload);
      this.header = null;
    }
    return frames;
  }
}

/** Encodes one frame for the wire. */
export function encode_frame(payload: Uint8Array): Uint8Array {
  if (payload.length === 0) throw new FrameError("empty frame");
  if (payload.length > MAX_FRAME_BYTES) throw new FrameError("frame too large");
  const out = new Uint8Array(4 + payload.length);
  const len = payload.length;
  out[0] = (len >>> 24) & 0xff;
  out[1] = (len >>> 16) & 0xff;
  out[2] = (len >>> 8) & 0xff;
  out[3] = len & 0xff;
  out.set(payload, 4);
  return out;
}
