/**
 * How many notifications a phone gets. Every message gets its own push,
 * within a flood cap: per phone, and per sender to that phone. Past the cap,
 * one catch-up push follows shortly for the newest message held back. Each
 * message is pushed at most once, however often it is re-queued.
 */
export interface Pushable { messageId: string; from: string }

export class PushLimiter<E extends Pushable = Pushable> {
  constructor(
    /** Sends the catch-up push. Returns false if it was not needed. */
    private readonly catchUpSend: (deviceId: string, env: E) => boolean,
    private readonly opts = { windowMs: 60_000, perPhone: 30, perSender: 10, catchUpMs: 8_000 },
    private readonly now: () => number = Date.now,
  ) {}

  private times = new Map<string, number[]>();
  private pushed = new Set<string>();
  private pending = new Map<string, { env: E; timer: ReturnType<typeof setTimeout> }>();

  private recent(key: string, now: number): number[] {
    const l = (this.times.get(key) ?? []).filter(t => now - t < this.opts.windowMs);
    this.times.set(key, l);
    return l;
  }

  private mark(id: string): void {
    if (this.pushed.size > 20_000) this.pushed.clear();
    this.pushed.add(id);
  }

  /** Whether this message may be pushed now. Marks it pushed if so. */
  allow(deviceId: string, env: E): boolean {
    if (this.pushed.has(env.messageId)) return false;
    const now = this.now();
    if (this.times.size > 5000) this.times.clear();
    const phone = this.recent(deviceId, now);
    const pair = this.recent(`${env.from}>${deviceId}`, now);
    if (phone.length >= this.opts.perPhone || pair.length >= this.opts.perSender) {
      this.later(deviceId, env);
      return false;
    }
    phone.push(now);
    pair.push(now);
    this.mark(env.messageId);
    return true;
  }

  private later(deviceId: string, env: E): void {
    const p = this.pending.get(deviceId);
    if (p) {
      p.env = env;
      return;
    }
    const entry = {
      env,
      timer: setTimeout(() => {
        this.pending.delete(deviceId);
        if (this.pushed.has(entry.env.messageId)) return;
        if (this.catchUpSend(deviceId, entry.env)) this.mark(entry.env.messageId);
      }, this.opts.catchUpMs),
    };
    (entry.timer as { unref?: () => void }).unref?.();
    this.pending.set(deviceId, entry);
  }
}
