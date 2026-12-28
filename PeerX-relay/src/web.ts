// ─────────────────────────────────────────────────────────────────────────────
// PeerX Cloud and PeerX Mail on a computer (cloud.peerx.win, mail.peerx.win)
//
// Signing in: the browser makes a one-time X25519 key and shows it as a QR
// code (with a pairing id from here). The phone scans it, asks how long, and
// sends this server a new session: a random session key, its end time, and
// a box sealed to the browser's key (from the QR itself, so nobody on the way
// can swap it) holding the session key and the keys to open the files (and,
// for Mail, the mail key). This server never sees the file or mail keys.
//
// After that every request from the browser is one encrypted envelope to
// /web/x (AES-256-GCM with the session key), so Cloudflare, which unlocks
// TLS for these names, sees only scrambled data, sizes and timing. Inside is
// a normal Cloud or Mail request, run here as the session's account, limited
// to what that kind of session may do.
//
//   request  = nonce(12) | ct | tag(16), aad "px-web-req|<session id>"
//              plain: [u32 head length][head JSON {m, p, t}][body]
//   response = nonce(12) | ct | tag(16), aad "px-web-res|<request nonce b64>"
//              plain: [u32 head length][head JSON {s, ct}][body]
//
// Kept on disk: each session's account, kind, key, end time, start time and
// the short label the browser gave ("Chrome on macOS"). Nothing else.
// ─────────────────────────────────────────────────────────────────────────────

import { createCipheriv, createDecipheriv, randomBytes } from "crypto";
import fs from "fs";
import { IncomingMessage, ServerResponse } from "http";
import path from "path";

export type WebKind = "c" | "m" | "a";
type Session = { owner: string; kind: WebKind; key: string; until: number; pw?: boolean; auth?: boolean };
type Pending = { pub: string; kind: WebKind; label: string; until: number; done?: { sid: string; box: string } };
export type Inner = (method: string, path: string, headers: Record<string, string>, body: Buffer) => Promise<{ status: number; type: string; body: Buffer }>;

export type WebOpts = {
  root: string;
  who(req: IncomingMessage): string | null;
  tokenFor(id: string): string;
  inner: Inner;
  now?: () => number;
};

const PAIR_MS = 3 * 60_000;
const SKEW_MS = 5 * 60_000;
const MAX_BODY = 64 * 1024 * 1024;
const B64U = /^[A-Za-z0-9_-]+$/;
const FILE_ID = "[A-Za-z0-9_-]{8,64}";

/** What each kind of session may ask for (method + path without the query). */
const CLOUD_ALLOWED: [string, RegExp][] = [
  ["GET", /^\/cloud\/me$/],
  ["GET", /^\/cloud\/files$/],
  ["POST", /^\/cloud\/files$/],
  ["GET", new RegExp(`^/cloud/files/${FILE_ID}/c/\\d{1,6}$`)],
  ["PUT", new RegExp(`^/cloud/files/${FILE_ID}/c/\\d{1,6}$`)],
  ["POST", new RegExp(`^/cloud/files/${FILE_ID}/(done|meta|delete)$`)],
];
/** Sharing, from a Cloud (or every-site) sign-in: public links, short links,
 *  shared folders. Sealed in the browser like on the phone. */
const SHARE_ALLOWED: [string, RegExp][] = [
  ["GET", /^\/cloud\/links$/],
  ["POST", /^\/cloud\/links$/],
  ["POST", /^\/cloud\/links\/[A-Za-z0-9_-]{4,64}\/delete$/],
  ["GET", /^\/cloud\/short$/],
  ["POST", /^\/cloud\/short$/],
  ["POST", /^\/cloud\/short\/[A-Za-z0-9_-]{4,64}\/delete$/],
  ["POST", /^\/cloud\/shares$/],
  ["GET", /^\/cloud\/shares\/[A-Za-z0-9_-]{4,64}\/people$/],
  ["POST", /^\/cloud\/shares\/[A-Za-z0-9_-]{4,64}\/(invite|meta|remove|uninvite|delete)$/],
  ["GET", /^\/pub\/f\/[A-Za-z0-9_-]{4,64}$/],
  ["POST", /^\/pub\/f\/[A-Za-z0-9_-]{4,64}\/files$/],
  ["GET", new RegExp(`^/pub/f/[A-Za-z0-9_-]{4,64}/files/${FILE_ID}/c/\\d{1,6}$`)],
  ["PUT", new RegExp(`^/pub/f/[A-Za-z0-9_-]{4,64}/files/${FILE_ID}/c/\\d{1,6}$`)],
  ["POST", new RegExp(`^/pub/f/[A-Za-z0-9_-]{4,64}/files/${FILE_ID}/(done|meta|delete)$`)],
];
const MAIL_ALLOWED: [string, RegExp][] = [
  ...CLOUD_ALLOWED,
  ["GET", /^\/mail\/me$/],
  ["GET", /^\/mail\/key$/],
  ["GET", /^\/mail\/picture$/],
  ["POST", /^\/mail\/session$/],
  ["GET", /^\/mail\/waiting$/],
  ["GET", /^\/mail\/waiting\/[A-Za-z0-9_-]{16,32}$/],
  ["POST", /^\/mail\/ack$/],
  ["POST", /^\/mail\/send$/],
];

/** Cloud records a computer may use: notes and calendar always (Cloud
 *  sessions), passwords and authenticator codes only if ticked on the phone. */
function recordAllowed(kind: WebKind, method: string, bare: string, flags: { pw?: boolean; auth?: boolean }): boolean {
  const m = /^\/cloud\/r\/(notes|cal|pw|auth)(\/delete)?$/.exec(bare);
  if (!m || kind === "m") return false;
  if ((m[2] && method !== "POST") || (!m[2] && method !== "GET" && method !== "POST")) return false;
  if (m[1] === "pw") return !!flags.pw;
  if (m[1] === "auth") return !!flags.auth;
  return true;
}

export function allowedFor(kind: WebKind, method: string, p: string, flags: { pw?: boolean; auth?: boolean } = {}): boolean {
  const bare = p.split("?")[0];
  if (bare.startsWith("/cloud/r/")) return recordAllowed(kind, method, bare, flags);
  if (kind !== "m" && SHARE_ALLOWED.some(([m, re]) => m === method && re.test(bare))) return true;
  return (kind === "c" ? CLOUD_ALLOWED : MAIL_ALLOWED).some(([m, re]) => m === method && re.test(bare));
}

export function sealEnv(key: Buffer, aad: string, plain: Buffer): Buffer {
  const iv = randomBytes(12);
  const c = createCipheriv("aes-256-gcm", key, iv);
  c.setAAD(Buffer.from(aad, "utf8"));
  return Buffer.concat([iv, c.update(plain), c.final(), c.getAuthTag()]);
}

export function openEnv(key: Buffer, aad: string, blob: Buffer): Buffer | null {
  if (blob.length < 28) return null;
  try {
    const d = createDecipheriv("aes-256-gcm", key, blob.subarray(0, 12));
    d.setAAD(Buffer.from(aad, "utf8"));
    d.setAuthTag(blob.subarray(blob.length - 16));
    return Buffer.concat([d.update(blob.subarray(12, blob.length - 16)), d.final()]);
  } catch {
    return null;
  }
}

export function frame(head: object, body: Buffer = Buffer.alloc(0)): Buffer {
  const h = Buffer.from(JSON.stringify(head), "utf8");
  const n = Buffer.alloc(4);
  n.writeUInt32BE(h.length, 0);
  return Buffer.concat([n, h, body]);
}

export function unframe(b: Buffer): { head: any; body: Buffer } | null {
  if (b.length < 4) return null;
  const n = b.readUInt32BE(0);
  if (n > 64 * 1024 || 4 + n > b.length) return null;
  try {
    return { head: JSON.parse(b.subarray(4, 4 + n).toString("utf8")), body: b.subarray(4 + n) };
  } catch {
    return null;
  }
}

class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}

export function createWeb(opts: WebOpts) {
  const now = opts.now ?? Date.now;
  const file = path.join(opts.root, "web.json");
  let sessions: Record<string, Session> = {};
  try {
    const j = JSON.parse(fs.readFileSync(file, "utf8"));
    if (j && typeof j.sessions === "object") sessions = j.sessions;
    for (const x of Object.values(sessions) as any[]) { delete x.at; delete x.label; } // not kept any more
  } catch {}
  let dirty = false;
  function save() {
    dirty = false;
    try {
      fs.mkdirSync(opts.root, { recursive: true });
      const tmp = `${file}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify({ sessions }), { mode: 0o600 });
      fs.renameSync(tmp, file);
    } catch {}
  }
  const changed = () => { dirty = true; };
  const flushTimer = setInterval(() => { if (dirty) save(); }, 2000);
  flushTimer.unref();

  const pending = new Map<string, Pending>();
  const waiters = new Map<string, Set<() => void>>();
  const seen = new Map<string, number>(); // request nonces, against replays

  function sweep() {
    const t = now();
    for (const [id, p] of pending) if (p.until < t) { pending.delete(id); wake(id); }
    for (const [n, until] of seen) if (until < t) seen.delete(n);
    for (const [id, s] of Object.entries(sessions)) if (s.until && s.until < t) { delete sessions[id]; changed(); }
  }
  const sweepTimer = setInterval(sweep, 30_000);
  sweepTimer.unref();

  function wake(pid: string) {
    const w = waiters.get(pid);
    if (!w) return;
    waiters.delete(pid);
    for (const f of w) f();
  }

  const hits = new Map<string, { n: number; from: number }>();
  function limited(key: string, max: number, windowMs = 60_000): boolean {
    const t = now();
    if (hits.size > 20_000) hits.clear();
    const h = hits.get(key);
    if (!h || t - h.from > windowMs) { hits.set(key, { n: 1, from: t }); return false; }
    h.n++;
    return h.n > max;
  }
  const ipOf = (req: IncomingMessage) =>
    String(req.headers["cf-connecting-ip"] ?? req.headers["x-forwarded-for"] ?? "").split(",")[0].trim() || req.socket.remoteAddress || "?";

  function readBody(req: IncomingMessage, max: number): Promise<Buffer> {
    return new Promise((resolve, reject) => {
      const chunks: Buffer[] = [];
      let n = 0;
      req.on("data", (c: Buffer) => {
        n += c.length;
        if (n > max) { reject(new Fail(413, "Too big")); req.destroy(); return; }
        chunks.push(c);
      });
      req.on("end", () => resolve(Buffer.concat(chunks)));
      req.on("error", reject);
    });
  }
  async function json(req: IncomingMessage): Promise<any> {
    const b = await readBody(req, 64 * 1024);
    try { return b.length ? JSON.parse(b.toString("utf8")) : {}; } catch { throw new Fail(400, "Bad request"); }
  }
  const str = (v: unknown, max: number) => (typeof v === "string" && v.length <= max ? v : "");

  // ── Pairing ──────────────────────────────────────────────────────────────

  function start(body: any, ip: string) {
    if (limited(`start:${ip}`, 30) || limited("start:all", 2000)) throw new Fail(429, "Slow down a little");
    const pub = str(body.pub, 64);
    const kind: WebKind = body.kind === "m" ? "m" : body.kind === "a" ? "a" : "c";
    if (!B64U.test(pub) || Buffer.from(pub, "base64url").length !== 32) throw new Fail(400, "Bad request");
    const label = str(body.label, 60).replace(/[^\w .()-]/g, "").slice(0, 40);
    if (pending.size > 5000) sweep();
    if (pending.size > 5000) throw new Fail(503, "Try again in a minute");
    const pid = randomBytes(16).toString("base64url");
    pending.set(pid, { pub, kind, label, until: now() + PAIR_MS });
    return { pid, ttl: PAIR_MS };
  }

  /** The browser waits here (up to ~25 s a call) for the phone's answer. */
  async function wait(pid: string, res: ServerResponse, send: (s: number, b: object) => void) {
    const p = pending.get(pid);
    if (!p || p.until < now()) return send(410, { error: "That code ran out. Here's a new one" });
    if (p.done) {
      pending.delete(pid);
      return send(200, p.done);
    }
    let finished = false;
    const done = () => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      const q = pending.get(pid);
      if (q?.done) {
        pending.delete(pid);
        send(200, q.done);
      } else if (!q || q.until < now()) {
        send(410, { error: "That code ran out. Here's a new one" });
      } else {
        send(200, { wait: true });
      }
    };
    const timer = setTimeout(done, 25_000);
    if (!waiters.has(pid)) waiters.set(pid, new Set());
    waiters.get(pid)!.add(done);
    res.on("close", () => { waiters.get(pid)?.delete(done); finished = true; clearTimeout(timer); });
  }

  /** The phone (signed in to its Cloud account) says yes. */
  function approve(me: string, body: any) {
    const pid = str(body.pid, 64);
    const p = pending.get(pid);
    if (!p || p.until < now() || p.done) throw new Fail(410, "That code ran out. Scan the new one");
    const kind: WebKind = body.kind === "m" ? "m" : body.kind === "a" ? "a" : "c";
    if (kind !== p.kind) throw new Fail(400, "Bad request");
    const key = str(body.sk, 64);
    if (Buffer.from(key, "base64").length !== 32) throw new Fail(400, "Bad request");
    const box = str(body.box, 64 * 1024);
    if (!box) throw new Fail(400, "Bad request");
    const until = typeof body.until === "number" && Number.isSafeInteger(body.until) ? body.until : -1;
    if (until !== 0 && (until < now() || until > now() + 400 * 86400_000)) throw new Fail(400, "Bad request");
    const mine = Object.entries(sessions).filter(([, s]) => s.owner === me);
    if (mine.length >= 20) throw new Fail(409, "Sign out of a computer first");
    const sid = randomBytes(18).toString("base64url");
    sessions[sid] = { owner: me, kind, key, until, ...(kind !== "m" && body.pw === true ? { pw: true } : {}), ...(kind !== "m" && body.auth === true ? { auth: true } : {}) };
    changed();
    save();
    p.done = { sid, box };
    wake(pid);
    // The browser's name goes back to the phone, which keeps it; not kept here.
    return { id: sid, label: p.label };
  }

  function list(me: string) {
    sweep();
    return {
      sessions: Object.entries(sessions)
        .filter(([, s]) => s.owner === me)
        .map(([id, s]) => ({ id, kind: s.kind, until: s.until }))
        .sort((a, b) => b.until - a.until),
    };
  }

  function end(me: string, body: any) {
    let n = 0;
    for (const [id, s] of Object.entries(sessions)) {
      if (s.owner !== me) continue;
      if (body.all === true || id === body.id) { delete sessions[id]; n++; }
    }
    if (n) { changed(); save(); }
    return { ok: true, ended: n };
  }

  // ── The encrypted channel ────────────────────────────────────────────────

  async function exchange(req: IncomingMessage, res: ServerResponse) {
    const sid = String(req.headers["x-pxw"] ?? "");
    const s = sessions[sid];
    const blob = await readBody(req, MAX_BODY);
    if (!s) return plain(res, 401, { error: "Signed out", gone: true });
    if (s.until && s.until < now()) {
      delete sessions[sid];
      changed();
      return plain(res, 401, { error: "Your session ended", gone: true });
    }
    const key = Buffer.from(s.key, "base64");
    const opened = openEnv(key, `px-web-req|${sid}`, blob);
    const f = opened && unframe(opened);
    if (!f) return plain(res, 400, { error: "Bad request" });
    const n = blob.subarray(0, 12).toString("base64");
    const t = Number(f.head.t);
    if (!Number.isFinite(t) || Math.abs(now() - t) > SKEW_MS || seen.has(n)) return plain(res, 400, { error: "Check this computer's clock" });
    seen.set(n, now() + 2 * SKEW_MS);
    if (seen.size > 200_000) sweep();
    if (limited(`x:${sid}`, 3000)) return answer(res, key, n, 429, { error: "Slow down a little" });

    const method = String(f.head.m ?? "GET").toUpperCase();
    const p = String(f.head.p ?? "");
    if (p === "/web/me") return answer(res, key, n, 200, { kind: s.kind, until: s.until, id: s.owner, pw: !!s.pw, auth: !!s.auth });
    if (p === "/web/bye") {
      delete sessions[sid];
      changed();
      save();
      return answer(res, key, n, 200, { ok: true });
    }
    if (!p.startsWith("/") || p.includes("..") || !allowedFor(s.kind, method, p, s)) return answer(res, key, n, 403, { error: "Not from a computer" });
    try {
      const r = await opts.inner(method, p, {
        authorization: `Bearer ${opts.tokenFor(s.owner)}`,
        "content-type": String(f.head.ct ?? (method === "PUT" ? "application/octet-stream" : "application/json")),
      }, Buffer.from(f.body));
      const out = sealEnv(key, `px-web-res|${n}`, frame({ s: r.status, ct: r.type }, r.body));
      res.writeHead(200, { "Content-Type": "application/octet-stream", "Cache-Control": "no-store" });
      res.end(out);
    } catch {
      answer(res, key, n, 500, { error: "Something went wrong" });
    }
  }

  function plain(res: ServerResponse, status: number, body: object) {
    if (res.headersSent) return;
    res.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
    res.end(JSON.stringify(body));
  }
  function answer(res: ServerResponse, key: Buffer, n: string, status: number, body: object) {
    const out = sealEnv(key, `px-web-res|${n}`, frame({ s: status, ct: "application/json" }, Buffer.from(JSON.stringify(body))));
    res.writeHead(200, { "Content-Type": "application/octet-stream", "Cache-Control": "no-store" });
    res.end(out);
  }

  // ── Routing ──────────────────────────────────────────────────────────────

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const raw = req.url ?? "/";
    if (!raw.startsWith("/web/")) return false;
    const url = new URL(raw, "http://x");
    const parts = url.pathname.split("/").filter(Boolean); // ["web", ...]
    const viaEdge = !!req.headers["cf-ray"];
    const send = (status: number, body: object) => plain(res, status, body);
    const run = async () => {
      if (parts[1] === "start" && parts.length === 2 && req.method === "POST") return send(200, start(await json(req), ipOf(req)));
      if (parts[1] === "wait" && parts.length === 3 && req.method === "GET") return wait(parts[2], res, send);
      if (parts[1] === "x" && parts.length === 2 && req.method === "POST") return exchange(req, res);
      // The phone's own calls: only on the private address, never through Cloudflare.
      if (viaEdge) { req.resume(); return send(403, { error: "Use the private address" }); }
      const me = opts.who(req);
      if (!me) { req.resume(); return send(401, { error: "Log in again" }); }
      if (parts[1] === "approve" && req.method === "POST") return send(200, approve(me, await json(req)));
      // A typed or pasted code (instead of the QR): the browser's key for it.
      // The phone checks it against the fingerprint in the code itself.
      if (parts[1] === "pub" && parts.length === 3 && req.method === "GET") {
        const p = pending.get(parts[2]);
        if (!p || p.until < now() || p.done) return send(410, { error: "That code ran out. Use the new one" });
        return send(200, { pub: p.pub, kind: p.kind });
      }
      if (parts[1] === "sessions" && req.method === "GET") return send(200, list(me));
      if (parts[1] === "end" && req.method === "POST") return send(200, end(me, await json(req)));
      req.resume();
      send(404, { error: "Not found" });
    };
    run().catch((e) => {
      if (e instanceof Fail) send(e.status, { error: e.message });
      else send(500, { error: "Something went wrong" });
    });
    return true;
  }

  return {
    handle,
    /** An account was deleted: its computers are signed out. */
    accountGone(id: string) {
      for (const [sid, s] of Object.entries(sessions)) if (s.owner === id) delete sessions[sid];
      changed();
      save();
    },
    close() { clearInterval(flushTimer); clearInterval(sweepTimer); if (dirty) save(); },
  };
}
