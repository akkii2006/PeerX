// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Move Notices
//
// The operator runs `node dist/migrate.js` on this machine to say "phones,
// use this address as the default" (replace) or "also use this address"
// (backup). The command signs a notice and writes it to migration.json here.
// The running server notices the file, sends the notice to every phone that is
// connected and to each phone as it connects later. Nothing is reachable from
// outside: there is no web page or remote command for this.
// ─────────────────────────────────────────────────────────────────────────────

import fs from "fs";
import path from "path";
import { dataDir, serverId, signText } from "./identity";

export type Notice = { payload: string; sig: string };

export const noticeFile = process.env.MIGRATION_FILE ?? path.join(dataDir, "migration.json");

let current: Notice | null = null;
let lastMtime = -1;

/** Re-reads the file if it changed. Returns true when the notice changed. */
export function refreshNotice(): boolean {
  let mtime = 0;
  try {
    mtime = fs.statSync(noticeFile).mtimeMs;
  } catch {
    mtime = 0;
  }
  if (mtime === lastMtime) return false;
  lastMtime = mtime;
  const before = current?.sig;
  current = null;
  if (mtime !== 0) {
    try {
      const n = JSON.parse(fs.readFileSync(noticeFile, "utf8")) as Notice;
      if (typeof n.payload === "string" && typeof n.sig === "string") current = n;
    } catch (err: any) {
    }
  }
  return current?.sig !== before;
}

export function currentNotice(): Notice | null {
  return current;
}

const ADDRESS = /^wss:\/\/[a-z0-9.-]+(:\d{1,5})?$/;

export function normalizeAddress(raw: string): string | null {
  const s = raw.trim().toLowerCase().replace(/\/+$/, "");
  return ADDRESS.test(s) && s.length <= 200 ? s : null;
}

/** Builds, signs and saves a notice. [newKey] defaults to this server's own identity. */
export function writeNotice(mode: "replace" | "backup", url: string, newKey?: string): Notice {
  const u = normalizeAddress(url);
  if (!u) throw new Error("the address must look like wss://host or wss://host:port");
  const k = newKey ?? serverId;
  if (Buffer.from(k, "base64").length !== 32) throw new Error("the new server's key must be 32 bytes, base64");
  const payload = JSON.stringify({
    v: Math.floor(Date.now() / 1000), // only ever goes up
    m: mode,
    u,
    k,
    s: serverId,
  });
  const notice: Notice = { payload, sig: signText(payload) };
  fs.mkdirSync(path.dirname(noticeFile), { recursive: true });
  const tmp = `${noticeFile}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(notice), { mode: 0o600 });
  fs.renameSync(tmp, noticeFile);
  return notice;
}

// ── "Also lives at" ─────────────────────────────────────────────────────────
// A second address for this same server (e.g. a faster route in). Kept in its
// own file, so it lives alongside a move notice. Phones add it to this server
// after reaching it and seeing this server's own key there; older apps ignore
// it (they don't know the mode).

export const aliasFile = process.env.ALIAS_FILE ?? path.join(dataDir, "alias.json");
let alias: Notice | null = null;
let aliasMtime = -1;

export function refreshAlias(): boolean {
  let mtime = 0;
  try {
    mtime = fs.statSync(aliasFile).mtimeMs;
  } catch {
    mtime = 0;
  }
  if (mtime === aliasMtime) return false;
  aliasMtime = mtime;
  const before = alias?.sig;
  alias = null;
  if (mtime !== 0) {
    try {
      const n = JSON.parse(fs.readFileSync(aliasFile, "utf8")) as Notice;
      if (typeof n.payload === "string" && typeof n.sig === "string") alias = n;
    } catch {}
  }
  return alias?.sig !== before;
}

export function currentAlias(): Notice | null {
  return alias;
}

export function writeAlias(url: string): Notice {
  const u = normalizeAddress(url);
  if (!u) throw new Error("the address must look like wss://host or wss://host:port");
  const payload = JSON.stringify({ v: Math.floor(Date.now() / 1000), m: "alias", u, k: serverId, s: serverId });
  const notice: Notice = { payload, sig: signText(payload) };
  fs.mkdirSync(path.dirname(aliasFile), { recursive: true });
  const tmp = `${aliasFile}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(notice), { mode: 0o600 });
  fs.renameSync(tmp, aliasFile);
  return notice;
}

export function clearAlias(): void {
  try {
    fs.unlinkSync(aliasFile);
  } catch {}
}

export function clearNotice(): void {
  try {
    fs.unlinkSync(noticeFile);
  } catch {}
}
