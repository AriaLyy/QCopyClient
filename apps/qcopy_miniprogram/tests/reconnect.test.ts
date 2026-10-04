// T-51: socket budget + backoff policy.
import { describe, expect, it } from "vitest";
import {
  SocketBudget,
  backoff_delay_ms,
  BACKOFF_MAX_MS,
  BACKOFF_MIN_MS,
} from "../miniprogram/utils/protocol/reconnect";

describe("SocketBudget (5min sliding window, WeChat 20-socket cap)", () => {
  it("allows up to the configured dials, then blocks", () => {
    const budget = new SocketBudget(3, 300_000);
    expect(budget.can_dial(0)).toBe(true);
    budget.record_dial(0);
    budget.record_dial(1);
    budget.record_dial(2);
    expect(budget.can_dial(3)).toBe(false);
    expect(budget.retry_in_ms(3)).toBe(299_997);
  });

  it("frees slots as dials age out of the window", () => {
    const budget = new SocketBudget(2, 100);
    budget.record_dial(0);
    budget.record_dial(10);
    expect(budget.can_dial(50)).toBe(false);
    expect(budget.can_dial(101)).toBe(true); // first dial (t=0) left the window
  });

  it("retry_in_ms counts down to zero", () => {
    const budget = new SocketBudget(1, 100);
    budget.record_dial(0);
    expect(budget.retry_in_ms(40)).toBe(60);
    expect(budget.retry_in_ms(100)).toBe(0);
  });
});

describe("backoff_delay_ms (exponential + jitter)", () => {
  it("doubles from 2s and caps at 60s", () => {
    const noJitter = () => 0.5; // zero jitter
    expect(backoff_delay_ms(1, noJitter)).toBe(BACKOFF_MIN_MS);
    expect(backoff_delay_ms(2, noJitter)).toBe(4_000);
    expect(backoff_delay_ms(3, noJitter)).toBe(8_000);
    expect(backoff_delay_ms(10, noJitter)).toBe(BACKOFF_MAX_MS);
    expect(backoff_delay_ms(99, noJitter)).toBe(BACKOFF_MAX_MS);
  });

  it("applies ±20% jitter", () => {
    const lo = backoff_delay_ms(2, () => 0);
    const hi = backoff_delay_ms(2, () => 1);
    expect(lo).toBeGreaterThanOrEqual(3_200);
    expect(lo).toBeLessThanOrEqual(4_000);
    expect(hi).toBeGreaterThanOrEqual(4_000);
    expect(hi).toBeLessThanOrEqual(4_800);
  });
});
