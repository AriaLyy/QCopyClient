/**
 * Resident session manager (T-51): owns the single LAN connection, drives
 * AUTH with the persisted identity, keeps PING alive, and demultiplexes
 * replies (msg_id) and broadcasts for pages.
 *
 * WeChat mini programs have no background execution — the session exists
 * only while the app is foreground; `on_app_show()` reconnects immediately
 * (one budgeted dial), `on_app_hide()` suspends the ping timer.
 */
import { encode_frame } from "../net/frame_buffer";
import { LanSocket } from "../net/tcp";
import { decode_envelope, encode_envelope, Envelope, new_envelope, serde_json_value } from "../protocol/codec";
import { ClientHandshake } from "../protocol/handshake";
import { SessionCrypto } from "../crypto/session";
import { backoff_delay_ms, SocketBudget } from "../protocol/reconnect";
import { load_pairing, PairingState } from "./storage";

export type SessionState = "unpaired" | "disconnected" | "connecting" | "connected";

/** Client heartbeat cadence (contract §2.3). */
const PING_INTERVAL_MS = 30_000;

type Listener = (e: Envelope<serde_json_value>) => void;

class SessionManager {
  private socket: LanSocket | null = null;
  private handshake: ClientHandshake | null = null;
  private crypto: SessionCrypto | null = null;
  private budget = new SocketBudget();
  private attempt = 0;
  private pingTimer: ReturnType<typeof setInterval> | null = null;
  private state: SessionState = "disconnected";
  private device_id: string | null = null;
  private listeners = new Set<Listener>();
  private pending = new Map<string, (e: Envelope<serde_json_value>) => void>();

  get current_state(): SessionState {
    return this.state;
  }

  get paired(): boolean {
    return load_pairing() !== null;
  }

  /** Registers a broadcast listener; returns an unsubscribe fn. */
  on_broadcast(cb: Listener): () => void {
    this.listeners.add(cb);
    return () => this.listeners.delete(cb);
  }

  on_state_change(cb: (s: SessionState) => void): () => void {
    this.stateListeners.add(cb);
    return () => this.stateListeners.delete(cb);
  }

  private stateListeners = new Set<(s: SessionState) => void>();

  private setState(s: SessionState): void {
    this.state = s;
    for (const cb of this.stateListeners) cb(s);
  }

  /** App foreground: try one budgeted reconnect. */
  on_app_show(): void {
    if (this.state === "unpaired") return;
    if (this.state === "connected" || this.state === "connecting") return;
    void this.connect();
  }

  /** App background: stop the heartbeat (socket stays until the OS drops it). */
  on_app_hide(): void {
    this.stop_ping();
  }

  /**
   * Dials + authenticates with stored identity. Safe to call repeatedly —
   * it no-ops while connected/connecting and reschedules itself with
   * backoff on failure (budget permitting).
   */
  async connect(): Promise<void> {
    const pairing: PairingState | null = load_pairing();
    if (!pairing) {
      this.setState("unpaired");
      return;
    }
    if (this.state === "connected" || this.state === "connecting") return;

    const now = Date.now();
    if (!this.budget.can_dial(now)) {
      const wait = this.budget.retry_in_ms(now);
      this.setState("disconnected");
      setTimeout(() => void this.connect(), wait + 50);
      return;
    }
    this.budget.record_dial(now);
    this.setState("connecting");

    try {
      const handshake = new ClientHandshake();
      this.handshake = handshake;
      this.device_id = pairing.device_id;

      const socket = new LanSocket({
        onFrame: (frame) => this.on_frame(frame),
        onClose: () => {
          this.stop_ping();
          this.setState("disconnected");
          this.schedule_reconnect();
        },
      });
      this.socket = socket;
      await socket.connect(pairing.host, pairing.port);

      // AUTH with stored identity.
      await socket.write(encode_frame(encode_envelope(handshake.start(pairing.device_id))));
      const challenge = await this.next_envelope();
      const { proof, crypto } = handshake.on_challenge(challenge, pairing.pinned_fp16);
      this.crypto = crypto;
      await socket.write(encode_frame(encode_envelope(proof)));

      const ok = await this.next_envelope();
      if (ok.kind !== "AUTH_OK") throw new Error(`AUTH_FAIL:${ok.kind}`);

      this.attempt = 0;
      this.start_ping();
      this.setState("connected");
    } catch (e) {
      this.socket?.close();
      this.socket = null;
      this.crypto = null;
      this.setState("disconnected");
      this.schedule_reconnect();
      void e;
    }
  }

  disconnect(): void {
    this.stop_ping();
    this.socket?.close();
    this.socket = null;
    this.crypto = null;
    this.setState("disconnected");
  }

  /** Sends a business envelope and resolves with the msg_id-matched reply. */
  async request(envelope: Envelope<serde_json_value>, timeoutMs = 10_000): Promise<Envelope<serde_json_value>> {
    if (this.state !== "connected" || !this.socket) throw new Error("not connected");
    const msg_id = envelope.msg_id;
    const p = new Promise<Envelope<serde_json_value>>((resolve, reject) => {
      this.pending.set(msg_id, resolve);
      setTimeout(() => {
        if (this.pending.delete(msg_id)) reject(new Error("timeout"));
      }, timeoutMs);
    });
    await this.socket.write(encode_frame(encode_envelope(envelope)));
    return p;
  }

  private next_resolvers: ((e: Envelope<serde_json_value>) => void)[] = [];

  private next_envelope(): Promise<Envelope<serde_json_value>> {
    return new Promise((resolve, reject) => {
      this.next_resolvers.push(resolve);
      setTimeout(() => {
        const i = this.next_resolvers.indexOf(resolve);
        if (i >= 0) {
          this.next_resolvers.splice(i, 1);
          reject(new Error("handshake timeout"));
        }
      }, 8000);
    });
  }

  private on_frame(frame: Uint8Array): void {
    let envelope: Envelope<serde_json_value>;
    try {
      const plain = this.crypto?.open(frame);
      if (!plain) return; // MITM/desync handled by close path
      envelope = decode_envelope(plain);
    } catch {
      return;
    }
    if (envelope.kind === "BROADCAST_CLIP") {
      for (const cb of this.listeners) cb(envelope);
      return;
    }
    const resolver = this.pending.get(envelope.msg_id);
    if (resolver) {
      this.pending.delete(envelope.msg_id);
      resolver(envelope);
    }
  }

  private start_ping(): void {
    this.stop_ping();
    this.pingTimer = setInterval(() => {
      const ping = new_envelope("PING", Date.now(), {});
      void this.request(ping, 5000).catch(() => {});
    }, PING_INTERVAL_MS);
  }

  private stop_ping(): void {
    if (this.pingTimer !== null) {
      clearInterval(this.pingTimer);
      this.pingTimer = null;
    }
  }

  private schedule_reconnect(): void {
    this.attempt += 1;
    const delay = backoff_delay_ms(this.attempt);
    setTimeout(() => void this.connect(), delay);
  }
}

/** Process-wide singleton (mini program has one logical app instance). */
export const session_manager = new SessionManager();
