// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Chat links
//
// A PeerX user opens a link (chat.peerx.win/c/<id>#<key>) and anyone with it
// can chat with them from a browser until it ends. Every message is sealed
// with the link's key, which stays after "#" and never reaches this server.
//
// Kept: each link's random ID, when it ends, a hash of its owner secret and a
// random push topic. Never a PeerX ID, never a message: those only wait in
// memory until they are picked up (or a few days pass).
// ─────────────────────────────────────────────────────────────────────────────

import { createHash, timingSafeEqual } from "crypto";
import fs from "fs";
import path from "path";
import { IncomingMessage } from "http";
import { WebSocket } from "ws";

const ID_RE = /^[A-Za-z0-9_-]{16}$/;
const VID_RE = /^[A-Za-z0-9_-]{16}$/;
const TOPIC_RE = /^cl_[A-Za-z0-9_-]{16,40}$/;
const MAX_DATA = 512 * 1024;
const OWNER_KEEP_MS = 7 * 86400_000;
const VISITOR_KEEP_MS = 3600_000;
const MAX_LINKS_PER_OWNER = 50;

type Link = { owner: string; expires: number; at: number; topic?: string };
type Saved = { links: Record<string, Link>; off?: boolean };
type Held = { v?: string; d: string; at: number };

const has = <T>(o: Record<string, T>, k: string): T | undefined => (Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined);
const sha = (t: string) => createHash("sha256").update(t).digest("base64url");

export type ChatLinkOptions = {
  file: string;
  push?: (topic: string, linkId: string) => void;
  now?: () => number;
};

export function createChatLinks(opts: ChatLinkOptions) {
  const now = opts.now ?? Date.now;
  let saved: Saved = { links: {} };
  try {
    saved = { links: {}, ...JSON.parse(fs.readFileSync(opts.file, "utf8")) };
  } catch {}
  let dirty = false;
  function flush(): void {
    if (!dirty) return;
    dirty = false;
    try {
      fs.mkdirSync(path.dirname(opts.file), { recursive: true });
      const tmp = `${opts.file}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(saved), { mode: 0o600 });
      fs.renameSync(tmp, opts.file);
    } catch {
      dirty = true;
    }
  }
  const changed = () => { dirty = true; };

  const owners = new Map<string, Set<WebSocket>>();
  const visitors = new Map<string, Set<WebSocket>>();
  const forOwner = new Map<string, Held[]>();
  const forVisitor = new Map<string, Held[]>();
  const lastPush = new Map<string, number>();

  const live = (l: Link | undefined): l is Link => !!l && (!l.expires || l.expires > now());

  function send(ws: WebSocket, o: object): void {
    try { if (ws.readyState === ws.OPEN) ws.send(JSON.stringify(o)); } catch {}
  }

  function hold(map: Map<string, Held[]>, key: string, h: Held, max: number): void {
    const list = map.get(key) ?? [];
    list.push(h);
    while (list.length > max) list.shift();
    map.set(key, list);
  }

  function ownerOk(l: Link, secret: unknown): boolean {
    if (typeof secret !== "string" || secret.length < 16 || secret.length > 64) return false;
    const a = Buffer.from(l.owner);
    const b = Buffer.from(sha(secret));
    return a.length === b.length && timingSafeEqual(a, b);
  }

  function end(id: string): void {
    delete saved.links[id];
    changed();
    forOwner.delete(id);
    owners.delete(id);
    for (const [k, set] of visitors) {
      if (!k.startsWith(`${id}:`)) continue;
      for (const ws of set) { send(ws, { t: "gone" }); try { ws.close(1000); } catch {} }
      visitors.delete(k);
      forVisitor.delete(k);
    }
  }

  function purge(): void {
    const t = now();
    for (const [id, l] of Object.entries(saved.links)) if (!live(l)) end(id);
    for (const [k, list] of forOwner) { const keep = list.filter((h) => t - h.at < OWNER_KEEP_MS); keep.length ? forOwner.set(k, keep) : forOwner.delete(k); }
    for (const [k, list] of forVisitor) { const keep = list.filter((h) => t - h.at < VISITOR_KEEP_MS); keep.length ? forVisitor.set(k, keep) : forVisitor.delete(k); }
    if (lastPush.size > 5000) lastPush.clear();
    flush();
  }

  // ── The owner's phone ───────────────────────────────────────────────────

  function ownerSocket(ws: WebSocket): void {
    const mine = new Set<string>();
    let count = 0, from = now();
    ws.on("message", (raw: Buffer) => {
      if (now() - from > 60_000) { from = now(); count = 0; }
      if (++count > 600 || raw.length > MAX_DATA + 1024) return;
      let m: any;
      try { m = JSON.parse(raw.toString("utf8")); } catch { return; }
      if (!m || typeof m !== "object") return;
      if (m.t === "open" || m.t === "sub") {
        const list = m.t === "open" ? [m] : Array.isArray(m.links) ? m.links.slice(0, 200) : [];
        for (const x of list) {
          const id = typeof x.id === "string" ? x.id : "";
          if (!ID_RE.test(id)) continue;
          let l = has(saved.links, id);
          if (!l && m.t === "open") {
            if (saved.off) { send(ws, { t: "refused", l: id, why: "off" }); continue; }
            const expires = typeof x.expires === "number" && Number.isSafeInteger(x.expires) ? x.expires : -1;
            const secret = typeof x.s === "string" && x.s.length >= 16 && x.s.length <= 64 ? x.s : "";
            if (!secret || expires < 0 || (expires && expires < now())) { send(ws, { t: "refused", l: id }); continue; }
            const hash = sha(secret);
            if (Object.values(saved.links).filter((y) => y.owner === hash).length >= MAX_LINKS_PER_OWNER) { send(ws, { t: "refused", l: id, why: "many" }); continue; }
            l = { owner: hash, expires, at: now(), ...(typeof x.topic === "string" && TOPIC_RE.test(x.topic) ? { topic: x.topic } : {}) };
            saved.links[id] = l;
            changed();
            flush();
          }
          if (!live(l) || !ownerOk(l, x.s)) { send(ws, { t: "gone", l: id }); continue; }
          mine.add(id);
          const set = owners.get(id) ?? new Set();
          set.add(ws);
          owners.set(id, set);
          send(ws, { t: "ok", l: id, expires: l.expires });
          const held = forOwner.get(id);
          if (held) {
            forOwner.delete(id);
            for (const h of held) send(ws, { t: "m", l: id, v: h.v, d: h.d, at: h.at });
          }
        }
        return;
      }
      const id = typeof m.l === "string" ? m.l : "";
      if (!mine.has(id)) return;
      const l = has(saved.links, id);
      if (!live(l)) { send(ws, { t: "gone", l: id }); return; }
      if (m.t === "m") {
        const v = typeof m.v === "string" && VID_RE.test(m.v) ? m.v : "";
        const d = typeof m.d === "string" && m.d.length <= MAX_DATA ? m.d : "";
        if (!v || !d) return;
        const key = `${id}:${v}`;
        const set = visitors.get(key);
        if (set && set.size) for (const w of set) send(w, { t: "m", d });
        else hold(forVisitor, key, { d, at: now() }, 100);
        return;
      }
      if (m.t === "end") { end(id); flush(); return; }
    });
    ws.on("close", () => {
      for (const id of mine) {
        const set = owners.get(id);
        set?.delete(ws);
        if (set && !set.size) owners.delete(id);
      }
    });
  }

  // ── A browser ───────────────────────────────────────────────────────────

  function visitorSocket(ws: WebSocket, id: string, v: string): void {
    const l = ID_RE.test(id) && VID_RE.test(v) ? has(saved.links, id) : undefined;
    if (saved.off || !live(l)) { send(ws, { t: "gone" }); try { ws.close(1000); } catch {} return; }
    const key = `${id}:${v}`;
    const set = visitors.get(key) ?? new Set();
    set.add(ws);
    visitors.set(key, set);
    send(ws, { t: "info", expires: l.expires, now: now() });
    const held = forVisitor.get(key);
    if (held) { forVisitor.delete(key); for (const h of held) send(ws, { t: "m", d: h.d }); }
    let count = 0, from = now();
    ws.on("message", (raw: Buffer) => {
      if (now() - from > 60_000) { from = now(); count = 0; }
      if (++count > 120 || raw.length > MAX_DATA + 256) return;
      const cur = has(saved.links, id);
      if (!live(cur)) { send(ws, { t: "gone" }); try { ws.close(1000); } catch {} return; }
      let m: any;
      try { m = JSON.parse(raw.toString("utf8")); } catch { return; }
      if (m?.t !== "m" || typeof m.d !== "string" || m.d.length > MAX_DATA) return;
      const at = now();
      const os = owners.get(id);
      if (os && os.size) {
        for (const w of os) send(w, { t: "m", l: id, v, d: m.d, at });
        return;
      }
      hold(forOwner, id, { v, d: m.d, at }, 400);
      // The owner's phone is away: a push to its random topic, now and then.
      if (cur.topic && opts.push && at - (lastPush.get(key) ?? 0) > 60_000) {
        lastPush.set(key, at);
        opts.push(cur.topic, id);
      }
    });
    ws.on("close", () => {
      set.delete(ws);
      if (!set.size) visitors.delete(key);
    });
  }

  /** A WebSocket opened on /pub/c/ws. */
  function connect(ws: WebSocket, req: IncomingMessage): void {
    const url = new URL(req.url ?? "/", "http://x");
    if (url.searchParams.get("role") === "owner") return ownerSocket(ws);
    visitorSocket(ws, url.searchParams.get("l") ?? "", url.searchParams.get("v") ?? "");
  }

  const timer = setInterval(purge, 60_000);
  timer.unref();
  const flushTimer = setInterval(flush, 5_000);
  flushTimer.unref();

  return {
    connect,
    stats: () => ({ chatLinks: Object.values(saved.links).filter(live).length, chatLinksOff: !!saved.off }),
    setOff(off: boolean) { saved.off = off; changed(); flush(); },
    purge,
    close() { clearInterval(timer); clearInterval(flushTimer); flush(); },
  };
}
