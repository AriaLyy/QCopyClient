/**
 * Promise wrapper over wx.createTCPSocket with frame framing (T-48).
 *
 * The mini-program socket API is event-based and its onMessage may deliver
 * partial frames; FrameBuffer reassembles them so callers see exactly one
 * callback per protocol frame. Socket budget: WeChat allows at most 20
 * TCPSocket instances per 5 minutes — reconnect throttling lives in
 * utils/protocol/reconnect.ts (T-51).
 */
import { encode_frame, FrameBuffer } from "./frame_buffer";

export interface LanSocketHandlers {
  onFrame: (payload: Uint8Array) => void;
  onClose: (err?: string) => void;
}

export class LanSocket {
  private socket: WechatMiniprogram.TCPSocket | null = null;
  private buffer = new FrameBuffer();
  private handlers: LanSocketHandlers;

  constructor(handlers: LanSocketHandlers) {
    this.handlers = handlers;
  }

  /** Dials a LAN hub (host may be an IPv4/IPv6 literal, not a hostname). */
  connect(host: string, port: number): Promise<void> {
    return new Promise((resolve, reject) => {
      const socket = wx.createTCPSocket();
      this.socket = socket;
      socket.onConnect(() => resolve());
      socket.onError((res) => {
        if (this.socket === socket) {
          this.handlers.onClose(res.errMsg);
        }
        reject(new Error(res.errMsg));
      });
      socket.onClose(() => {
        if (this.socket === socket) {
          this.socket = null;
          this.handlers.onClose();
        }
      });
      socket.onMessage((res) => {
        const chunk = new Uint8Array(res.message as ArrayBuffer);
        try {
          for (const frame of this.buffer.feed(chunk)) {
            this.handlers.onFrame(frame);
          }
        } catch (e) {
          // Framing violation is unrecoverable — drop the connection.
          this.close();
          this.handlers.onClose(String(e));
        }
      });
      socket.connect({ address: host, port });
    });
  }

  /** Sends one framed payload. Send failures surface via onClose. */
  write(payload: Uint8Array): Promise<void> {
    const socket = this.socket;
    if (!socket) return Promise.reject(new Error("socket closed"));
    const framed = encode_frame(payload).buffer as ArrayBuffer;
    socket.write(framed);
    return Promise.resolve();
  }

  /** Closes the socket and detaches handlers. */
  close(): void {
    const socket = this.socket;
    this.socket = null;
    socket?.close();
  }

  get connected(): boolean {
    return this.socket !== null;
  }
}
