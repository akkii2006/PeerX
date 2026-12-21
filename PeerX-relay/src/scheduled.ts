// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Scheduled Messages
//
// Holds an encrypted message until the time its sender chose, then hands it
// to the normal delivery path. The relay can't read it (it is encrypted
// between the two phones); it only knows who it is for and when it goes.
// Kept in the state file so a restart doesn't lose it.
// ─────────────────────────────────────────────────────────────────────────────

import { loadState, markDirty } from "./persist";

export type ScheduledItem = {
  from:      string;
  to:        string;
  messageId: string;
  payload:   string;
  at:        number; // when to send, ms since epoch
  createdAt: number;
  ring?:     boolean; // a call to my own phone ("Call me"): it rings like a call
  ringId?:   string;
};

const MAX_PER_SENDER = 50;
const MAX_TOTAL      = 5000;
const MAX_AHEAD_MS   = 60 * 24 * 60 * 60 * 1000; // 60 days
const MAX_PAYLOAD    = 64 * 1024;                 // text only

const items = new Map<string, ScheduledItem>();
const keyOf = (from: string, messageId: string) => `${from}:${messageId}`;

(function restore() {
  const saved = loadState();
  for (const it of (saved?.scheduled ?? []) as ScheduledItem[]) {
    if (it && it.from && it.to && it.messageId && typeof it.at === "number" && typeof it.payload === "string") {
      items.set(keyOf(it.from, it.messageId), it);
    }
  }
})();

export type ScheduleResult = "ok" | "too_soon" | "too_far" | "too_big" | "limit";

/** Adds or replaces (same sender and message ID) a scheduled message. */
export function addScheduled(it: Omit<ScheduledItem, "createdAt">, now = Date.now()): ScheduleResult {
  if (it.payload.length > MAX_PAYLOAD) return "too_big";
  if (it.at <= now + 3_000) return "too_soon";
  if (it.at > now + MAX_AHEAD_MS) return "too_far";
  const key = keyOf(it.from, it.messageId);
  const replacing = items.has(key);
  if (!replacing) {
    if (items.size >= MAX_TOTAL) return "limit";
    let mine = 0;
    for (const v of items.values()) if (v.from === it.from) mine++;
    if (mine >= MAX_PER_SENDER) return "limit";
  }
  items.set(key, { ...it, createdAt: replacing ? (items.get(key)!.createdAt) : now });
  markDirty();
  return "ok";
}

/** Removes a scheduled message. Only its sender can. */
export function removeScheduled(from: string, messageId: string): boolean {
  const ok = items.delete(keyOf(from, messageId));
  if (ok) markDirty();
  return ok;
}

/** Takes out everything whose time has come. */
export function takeDue(now = Date.now()): ScheduledItem[] {
  const due: ScheduledItem[] = [];
  for (const [k, v] of items) {
    if (v.at <= now) {
      due.push(v);
      items.delete(k);
    }
  }
  if (due.length > 0) markDirty();
  return due.sort((a, b) => a.at - b.at);
}

export function exportScheduled(): ScheduledItem[] {
  return [...items.values()];
}

export function scheduledCount(): number {
  return items.size;
}
