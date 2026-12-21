// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, State Persistence
//
// Keeps the key bindings, push tokens and offline queue across restarts in a
// single JSON file. Writes are debounced and atomic (tmp + rename) to keep SD
// card wear low and avoid a half-written file on power loss.
// ─────────────────────────────────────────────────────────────────────────────

import fs from "fs";
import path from "path";
import { QueuedMessage } from "./types";

export type PersistedState = {
  publicKeys: Record<string, string>;
  pushTokens: Record<string, string>;
  pushPlatforms?: Record<string, string>;
  voipTokens?: Record<string, string>;
  queue:      Record<string, QueuedMessage[]>;
  scheduled?: unknown[];
};

const STATE_FILE = process.env.STATE_FILE ?? "./data/state.json";
const FLUSH_MS   = 5_000;

let dirty    = false;
let snapshot: (() => PersistedState) | null = null;

export function loadState(): PersistedState | null {
  try {
    return JSON.parse(fs.readFileSync(STATE_FILE, "utf8")) as PersistedState;
  } catch (err: any) {
    if (err?.code !== "ENOENT") {
    }
    return null;
  }
}

export function startPersistence(fn: () => PersistedState): void {
  snapshot = fn;
  setInterval(flushNow, FLUSH_MS).unref();
}

export function markDirty(): void {
  dirty = true;
}

export function flushNow(): void {
  if (!dirty || !snapshot) return;
  dirty = false;
  try {
    fs.mkdirSync(path.dirname(STATE_FILE), { recursive: true });
    const tmp = `${STATE_FILE}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(snapshot()), { mode: 0o600 });
    fs.renameSync(tmp, STATE_FILE);
  } catch (err: any) {
    dirty = true;
  }
}
