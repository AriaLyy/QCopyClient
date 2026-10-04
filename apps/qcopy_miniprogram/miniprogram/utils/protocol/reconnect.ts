/**
 * Reconnect throttling primitives (T-51).
 *
 * WeChat hard-caps TCPSocket creation at **20 per 5 minutes**; a reconnect
 * storm would lock the mini program out entirely. Two guards:
 *
 * - [`SocketBudget`] — sliding-window allowance (default 10, half the cap)
 *   consumed before every dial; when exhausted the caller must wait.
 * - [`backoff_delay_ms`] — exponential 2s → 60s with ±20% jitter.
 */

/** Sliding window length (ms) — matches the platform cap window. */
export const BUDGET_WINDOW_MS = 5 * 60 * 1000;

/** Default dial allowance per window (half of the platform's 20). */
export const DEFAULT_BUDGET = 10;

/** Exponential backoff bounds. */
export const BACKOFF_MIN_MS = 2_000;
export const BACKOFF_MAX_MS = 60_000;

/**
 * Sliding-window socket-dial budget.
 */
export class SocketBudget {
  private stamps: number[] = [];

  constructor(
    private readonly max: number = DEFAULT_BUDGET,
    private readonly windowMs: number = BUDGET_WINDOW_MS,
  ) {}

  /** Whether a dial is allowed right now (without consuming). */
  can_dial(now: number): boolean {
    this.prune(now);
    return this.stamps.length < this.max;
  }

  /** Records a dial. Call **after** `can_dial` returned true. */
  record_dial(now: number): void {
    this.prune(now);
    this.stamps.push(now);
  }

  /** ms until the oldest dial leaves the window (0 when a slot is free). */
  retry_in_ms(now: number): number {
    this.prune(now);
    if (this.stamps.length < this.max) return 0;
    const oldest = this.stamps[0];
    return Math.max(0, oldest + this.windowMs - now);
  }

  private prune(now: number): void {
    this.stamps = this.stamps.filter((t) => now - t < this.windowMs);
  }
}

/**
 * Exponential backoff with ±20% jitter: 2s, 4s, 8s, … capped at 60s.
 */
export function backoff_delay_ms(attempt: number, random: () => number = Math.random): number {
  const base = Math.min(BACKOFF_MIN_MS * Math.pow(2, Math.max(0, attempt - 1)), BACKOFF_MAX_MS);
  const jitter = base * 0.2 * (random() * 2 - 1);
  return Math.round(base + jitter);
}
