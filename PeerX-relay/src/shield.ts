// ─────────────────────────────────────────────────────────────────────────────
// PeerX Shield: a private DNS on this Pi that blocks ads, trackers and scams.
//
// Lists: HaGeZi Pro (ads, trackers, telemetry) and HaGeZi Threat Intelligence
// (scams, phishing, malware), fetched every night. Clean names are looked up
// through Quad9 (encrypted DNS) and cached. Nothing is logged: only how many
// lookups and blocks there were each day.
//
// Who may use it: people with a PeerX Cloud account (Shield on for them).
// They get "blind passes": the phone makes a random pass, scrambles it, and
// the Pi signs it without seeing it (RSA blind signature, full-domain hash).
// The phone unscrambles the signature. Later, showing the pass proves "someone
// with Cloud", but the Pi can't tell who: it never saw the pass at signing.
// A new signing key every day; passes work for that day and two more. Each
// day's key is signed by this server's identity so phones can tell everyone
// gets the same key (no per-person keys to tag anyone).
//
// Two ways in:
//   Private: an encrypted channel (X25519 + AES-GCM) for each DNS message,
//            so Cloudflare (in front of dns.peerx.win) sees nothing.
//   Light:   standard DNS over HTTPS at https://dns.peerx.win/q/<session>.
// ─────────────────────────────────────────────────────────────────────────────

import { constants, createCipheriv, createDecipheriv, createHash, createHmac, createPrivateKey, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync, privateDecrypt, publicEncrypt, randomBytes, timingSafeEqual } from "crypto";
import fs from "fs";
import { IncomingMessage, ServerResponse } from "http";
import path from "path";

export type ShieldOpts = {
  root: string;
  /** The Cloud account signed in on a request (phones' private route only). */
  who(req: IncomingMessage): string | null;
  isAdmin(id: string): boolean;
  /** Cloud account exists and Shield isn't switched off for it. */
  allowed(id: string): boolean;
  signText(text: string): string;
  now?: () => number;
  /** Tests: look names up here instead of on the internet. */
  upstream?: (query: Buffer) => Promise<Buffer>;
  /** Tests: the lists, instead of downloading. */
  lists?: () => Promise<string[]>;
};

const HZ = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/";
/** Block lists and the level each starts at: 1 Standard, 2 Strong, 3 Strict.
 *  A name blocked at a level is blocked at every level above it too. */
const LISTS: [string, number][] = [
  [HZ + "pro-onlydomains.txt", 1],
  [HZ + "tif.medium-onlydomains.txt", 1],
  [HZ + "pro.plus-onlydomains.txt", 2],
  [HZ + "tif-onlydomains.txt", 2],
  [HZ + "popupads-onlydomains.txt", 2],
  [HZ + "fake-onlydomains.txt", 2],
  [HZ + "ultimate-onlydomains.txt", 3],
  ...["apple", "amazon", "samsung", "xiaomi", "tiktok", "winoffice", "huawei", "lgwebos", "oppo-realme", "vivo", "roku"].map((n): [string, number] => [HZ + `native.${n}-onlydomains.txt`, 3]),
];
export const SHIELD_LEVELS = [1, 2, 3] as const;
const UPSTREAMS = ["https://dns.quad9.net/dns-query", "https://dns10.quad9.net/dns-query"];
const DAY = 86400_000;
const GRACE = 7 * DAY;
const MAX_PER_ACCOUNT_DAY = 8;
const MAX_SESSIONS_PER_PASS = 5;

class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}

// ── DNS messages ────────────────────────────────────────────────────────────

export type Question = { name: string; type: number; cls: number; end: number };

/** The first question of a DNS message. */
export function question(msg: Buffer): Question | null {
  if (msg.length < 12 || msg.readUInt16BE(4) < 1) return null;
  let i = 12;
  const labels: string[] = [];
  for (let n = 0; n < 128; n++) {
    if (i >= msg.length) return null;
    const len = msg[i];
    if (len === 0) { i++; break; }
    if (len & 0xc0) return null; // no pointers in a question
    if (i + 1 + len > msg.length) return null;
    labels.push(msg.subarray(i + 1, i + 1 + len).toString("latin1").toLowerCase());
    i += 1 + len;
  }
  if (i + 4 > msg.length) return null;
  return { name: labels.join("."), type: msg.readUInt16BE(i), cls: msg.readUInt16BE(i + 2), end: i + 4 };
}

/** The answer for a blocked name: 0.0.0.0 / :: for addresses, nothing for the rest. */
export function blockedAnswer(query: Buffer, q: Question): Buffer {
  const head = Buffer.from(query.subarray(0, 12));
  const qpart = query.subarray(12, q.end);
  head[2] = 0x80 | (query[2] & 0x01) | 0x04; // response, keep RD, authoritative
  head[3] = 0x80; // recursion available, NOERROR
  head.writeUInt16BE(1, 4);
  head.writeUInt16BE(0, 8);
  head.writeUInt16BE(0, 10);
  let answer = Buffer.alloc(0);
  if (q.type === 1 || q.type === 28) {
    const rdata = Buffer.alloc(q.type === 1 ? 4 : 16);
    const rr = Buffer.alloc(12);
    rr.writeUInt16BE(0xc00c, 0); // the name in the question
    rr.writeUInt16BE(q.type, 2);
    rr.writeUInt16BE(1, 4);
    rr.writeUInt32BE(60, 6);
    rr.writeUInt16BE(rdata.length, 10);
    answer = Buffer.concat([rr, rdata]);
    head.writeUInt16BE(1, 6);
  } else {
    head.writeUInt16BE(0, 6);
  }
  return Buffer.concat([head, qpart, answer]);
}

/** The smallest TTL in a response's answers (for the cache), or null. */
export function minTtl(msg: Buffer): number | null {
  try {
    const qd = msg.readUInt16BE(4), an = msg.readUInt16BE(6);
    let i = 12;
    const skipName = () => {
      for (let n = 0; n < 128; n++) {
        const len = msg[i];
        if (len === 0) { i++; return; }
        if ((len & 0xc0) === 0xc0) { i += 2; return; }
        i += 1 + len;
      }
      throw new Error("name");
    };
    for (let k = 0; k < qd; k++) { skipName(); i += 4; }
    let min: number | null = null;
    for (let k = 0; k < an; k++) {
      skipName();
      const ttl = msg.readUInt32BE(i + 4);
      const rdlen = msg.readUInt16BE(i + 8);
      i += 10 + rdlen;
      min = min === null ? ttl : Math.min(min, ttl);
    }
    return min;
  } catch {
    return null;
  }
}

// ── Blind signatures (RSA, full-domain hash) ─────────────────────────────────

export const bigOf = (b: Buffer) => BigInt("0x" + (b.length ? b.toString("hex") : "0"));
export function bufOf(x: bigint, len: number): Buffer {
  let h = x.toString(16);
  if (h.length % 2) h = "0" + h;
  const b = Buffer.from(h, "hex");
  if (b.length > len) throw new Error("too big");
  return Buffer.concat([Buffer.alloc(len - b.length), b]);
}

/** The value a pass's signature is on: MGF1-SHA256 over the day and the pass, top bit clear. */
export function passHash(day: string, pass: Buffer, modLen: number): Buffer {
  const seed = Buffer.concat([Buffer.from(`peerx-shield-v1|${day}|`, "utf8"), pass]);
  const out: Buffer[] = [];
  for (let c = 0; out.length * 32 < modLen; c++) {
    const ctr = Buffer.alloc(4);
    ctr.writeUInt32BE(c);
    out.push(createHash("sha256").update(seed).update(ctr).digest());
  }
  const h = Buffer.concat(out).subarray(0, modLen);
  h[0] &= 0x7f;
  return h;
}

type DayKey = { day: string; n: string; e: string; pem: string };

const dayOf = (t: number) => new Date(t).toISOString().slice(0, 10).replace(/-/g, "");

// ── The service ─────────────────────────────────────────────────────────────

type Session = { m: "p" | "l"; k?: string; u: number; tk: string; lv?: number };
type State = { on: boolean; allow: string[]; days: Record<string, { q: number; b: number }>; listsAt: number };

export function createShield(opts: ShieldOpts) {
  const now = opts.now ?? Date.now;
  const dir = path.join(opts.root, "shield");
  try { fs.mkdirSync(dir, { recursive: true, mode: 0o700 }); } catch {}
  const file = (n: string) => path.join(dir, n);
  const read = <T>(n: string, d: T): T => { try { return JSON.parse(fs.readFileSync(file(n), "utf8")) as T; } catch { return d; } };
  const write = (n: string, v: unknown) => {
    try { fs.mkdirSync(dir, { recursive: true, mode: 0o700 }); fs.writeFileSync(file(n) + ".tmp", JSON.stringify(v), { mode: 0o600 }); fs.renameSync(file(n) + ".tmp", file(n)); } catch {}
  };

  let state: State = { on: true, allow: [], days: {}, listsAt: 0, ...read<Partial<State>>("state.json", {}) };
  const hadCounts = Object.keys(state.days ?? {}).length > 0;
  state.days = {}; // counts from older versions: gone
  let keys: DayKey[] = read<DayKey[]>("keys.json", []);
  let sessions: Record<string, Session> = read<Record<string, Session>>("sessions.json", {});
  let dirty = false;
  const saveSoon = () => { dirty = true; };
  if (hadCounts) saveSoon(); // written out without them
  const flushTimer = setInterval(() => { if (dirty) { dirty = false; write("state.json", state); write("sessions.json", sessions); } }, 5000);
  flushTimer.unref();

  // ── Lists ──
  /** Each blocked name, and the lowest level that blocks it. */
  let blocked = new Map<string, number>();
  function useLists(lists: [string[], number][]) {
    const m = new Map<string, number>();
    for (const [lines, lv] of lists) {
      for (const raw of lines) {
        let l = raw.trim().toLowerCase();
        if (!l || l.startsWith("#") || l.includes(" ")) continue;
        let level = lv;
        // Test lists may say "2:name".
        const c = /^([123]):(.+)$/.exec(l);
        if (c) { level = +c[1]; l = c[2]; }
        l = l.replace(/^\*\./, "");
        const had = m.get(l);
        if (had === undefined || level < had) m.set(l, level);
      }
    }
    blocked = m;
  }
  function loadSavedLists() {
    const lists: [string[], number][] = [];
    for (let i = 0; i < LISTS.length; i++) {
      try { lists.push([fs.readFileSync(file(`list${i}.txt`), "utf8").split("\n"), LISTS[i][1]]); } catch {}
    }
    if (lists.length) useLists(lists);
  }
  async function updateLists(): Promise<boolean> {
    try {
      if (opts.lists) { useLists([[await opts.lists(), 1]]); state.listsAt = now(); saveSoon(); return true; }
      const texts: string[] = [];
      for (const [u] of LISTS) {
        const r = await fetch(u, { signal: AbortSignal.timeout(90_000) });
        if (!r.ok) throw new Error("list");
        const t = await r.text();
        if (t.split("\n").length < 40) throw new Error("short list");
        texts.push(t);
      }
      texts.forEach((t, i) => { fs.writeFileSync(file(`list${i}.txt`) + ".tmp", t); fs.renameSync(file(`list${i}.txt`) + ".tmp", file(`list${i}.txt`)); });
      useLists(texts.map((t, i): [string[], number] => [t.split("\n"), LISTS[i][1]]));
      state.listsAt = now();
      saveSoon();
      return true;
    } catch {
      return false; // the old lists stay
    }
  }
  loadSavedLists();
  if (opts.lists) void updateLists();
  if (!opts.lists) {
    const nightly = setInterval(() => { if (now() - state.listsAt > 20 * 3600_000) void updateLists(); }, 3600_000);
    nightly.unref();
    if (now() - state.listsAt > 20 * 3600_000 || blocked.size === 0) void updateLists();
  }

  function isBlocked(name: string, level = 1): boolean {
    if (!name) return false;
    const allow = state.allow;
    let n = name;
    for (;;) {
      if (allow.includes(n)) return false;
      const lv = blocked.get(n);
      if (lv !== undefined && lv <= level) return true;
      const dot = n.indexOf(".");
      if (dot < 0) return false;
      n = n.slice(dot + 1);
      // A bare top-level name ("com") is never blocked, only names under it.
      if (!n.includes(".")) return false;
    }
  }

  // ── Lookups ──
  const cache = new Map<string, { resp: Buffer; until: number }>();
  async function upstream(query: Buffer): Promise<Buffer> {
    if (opts.upstream) return opts.upstream(query);
    let last: unknown;
    for (const u of UPSTREAMS) {
      try {
        const r = await fetch(u, { method: "POST", headers: { "content-type": "application/dns-message", accept: "application/dns-message" }, body: new Uint8Array(query), signal: AbortSignal.timeout(4000) });
        if (r.ok) return Buffer.from(await r.arrayBuffer());
      } catch (e) { last = e; }
    }
    throw last ?? new Error("upstream");
  }
  // Nothing is counted here: no lookups, no blocks, no days.
  function count(_b: boolean) {}

  /** Answers one DNS message. [filter] off: no blocking (a pass past its time). */
  async function resolve(query: Buffer, filter: boolean, level = 1): Promise<{ resp: Buffer; blocked: boolean }> {
    const q = question(query);
    if (!q) throw new Fail(400, "Bad request");
    if (filter && state.on && isBlocked(q.name, level)) {
      count(true);
      return { resp: blockedAnswer(query, q), blocked: true };
    }
    count(false);
    const key = `${q.name}|${q.type}|${q.cls}`;
    const hit = cache.get(key);
    if (hit && hit.until > now()) {
      const r = Buffer.from(hit.resp);
      query.copy(r, 0, 0, 2); // this query's id
      return { resp: r, blocked: false };
    }
    const resp = await upstream(query);
    const ttl = Math.min(3600, Math.max(30, minTtl(resp) ?? 60));
    if ((resp[3] & 0x0f) === 0 || (resp[3] & 0x0f) === 3) {
      if (cache.size > 20_000) cache.delete(cache.keys().next().value!);
      cache.set(key, { resp, until: now() + ttl * 1000 });
    }
    const r = Buffer.from(resp);
    query.copy(r, 0, 0, 2);
    return { resp: r, blocked: false };
  }

  // ── Daily keys ──
  function ensureKeys() {
    const t = now();
    const want = [dayOf(t - 2 * DAY), dayOf(t - DAY), dayOf(t), dayOf(t + DAY)];
    let changed = false;
    for (const d of want.slice(2)) {
      if (keys.some((k) => k.day === d)) continue;
      const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048, publicExponent: 65537 });
      const jwk = privateKey.export({ format: "jwk" }) as { n: string; e: string };
      keys.push({ day: d, n: jwk.n, e: jwk.e, pem: privateKey.export({ format: "pem", type: "pkcs8" }) as string });
      changed = true;
    }
    const before = keys.length;
    keys = keys.filter((k) => want.includes(k.day));
    if (changed || keys.length !== before) write("keys.json", keys);
  }
  const keyFor = (day: string) => { ensureKeys(); return keys.find((k) => k.day === day); };
  function publicKeys() {
    ensureKeys();
    return keys.map((k) => ({ day: k.day, n: k.n, e: k.e, sig: opts.signText(`peerx-shield-key|${k.day}|${k.n}|${k.e}`) }));
  }

  // ── Issuing (signed in to Cloud) ──
  let issueDay = "", issueSecret = randomBytes(32);
  const issued = new Map<string, number>();
  function issue(me: string, body: any) {
    if (!state.on) throw new Fail(403, "Shield is off");
    if (!opts.allowed(me)) throw new Fail(403, "Shield is off for this account");
    const day = typeof body.day === "string" ? body.day : "";
    const t = now();
    if (day !== dayOf(t) && day !== dayOf(t + DAY)) throw new Fail(400, "Bad request");
    const k = keyFor(day);
    if (!k) throw new Fail(400, "Bad request");
    // How many passes this account had today, counted under a stand-in for
    // it that's thrown away (with its secret) every day.
    const today = dayOf(t);
    if (today !== issueDay) { issueDay = today; issueSecret = randomBytes(32); issued.clear(); }
    const tag = createHmac("sha256", issueSecret).update(me).digest("base64url");
    const n = (issued.get(tag) ?? 0) + 1;
    if (n > MAX_PER_ACCOUNT_DAY) throw new Fail(429, "Try again tomorrow");
    issued.set(tag, n);
    const blinded = Buffer.from(typeof body.blinded === "string" ? body.blinded : "", "base64");
    const modLen = Buffer.from(k.n, "base64url").length;
    if (blinded.length !== modLen || bigOf(blinded) >= bigOf(Buffer.from(k.n, "base64url"))) throw new Fail(400, "Bad request");
    // Raw RSA: blinded^d mod n.
    const sig = privateDecrypt({ key: createPrivateKey(k.pem), padding: constants.RSA_NO_PADDING }, blinded);
    return { sig: sig.toString("base64") };
  }

  // ── Redeeming (anyone with a pass) ──
  const passUses = new Map<string, number>();
  function verifyPass(day: string, pass: Buffer, sig: Buffer): boolean {
    const t = now();
    if (![dayOf(t), dayOf(t - DAY), dayOf(t - 2 * DAY)].includes(day) || pass.length !== 32) return false;
    const k = keys.find((x) => x.day === day);
    if (!k) return false;
    const n = Buffer.from(k.n, "base64url");
    if (sig.length !== n.length) return false;
    try {
      const pub = createPublicKey({ key: { kty: "RSA", n: k.n, e: k.e }, format: "jwk" });
      const back = publicEncrypt({ key: pub, padding: constants.RSA_NO_PADDING }, sig);
      const want = passHash(day, pass, n.length);
      return back.length === want.length && timingSafeEqual(back, want);
    } catch {
      return false;
    }
  }
  function redeem(body: any) {
    if (!state.on) throw new Fail(403, "Shield is off");
    ensureKeys();
    const day = typeof body.day === "string" ? body.day : "";
    const pass = Buffer.from(typeof body.pass === "string" ? body.pass : "", "base64");
    const sig = Buffer.from(typeof body.sig === "string" ? body.sig : "", "base64");
    if (!verifyPass(day, pass, sig)) throw new Fail(403, "That pass doesn't work");
    const tk = createHash("sha256").update(pass).digest("base64url");
    const uses = passUses.get(tk) ?? Object.values(sessions).filter((s) => s.tk === tk).length;
    if (uses >= MAX_SESSIONS_PER_PASS) throw new Fail(429, "That pass is used up");
    passUses.set(tk, uses + 1);
    // Works until the end of the pass's third day.
    const until = Date.UTC(+day.slice(0, 4), +day.slice(4, 6) - 1, +day.slice(6, 8)) + 3 * DAY;
    const sid = randomBytes(18).toString("base64url");
    const lv = levelOf(body.level);
    if (body.mode === "l") {
      sessions[sid] = { m: "l", u: until, tk, lv };
      saveSoon();
      return { sid, until };
    }
    const clientPub = Buffer.from(typeof body.pub === "string" ? body.pub : "", "base64");
    if (clientPub.length !== 32) throw new Fail(400, "Bad request");
    const eph = generateKeyPairSync("x25519");
    const ephPub = Buffer.from((eph.publicKey.export({ format: "jwk" }) as { x: string }).x, "base64url");
    const theirs = createPublicKey({ key: { kty: "OKP", crv: "X25519", x: clientPub.toString("base64url") }, format: "jwk" });
    const shared = diffieHellman({ privateKey: eph.privateKey, publicKey: theirs });
    const k = Buffer.from(hkdfSync("sha256", shared, Buffer.concat([clientPub, ephPub]), Buffer.from("peerx-shield"), 32));
    sessions[sid] = { m: "p", k: k.toString("base64"), u: until, tk, lv };
    saveSoon();
    return { sid, until, pub: ephPub.toString("base64"), sig: opts.signText(`peerx-shield-session|${sid}|${ephPub.toString("base64")}|${clientPub.toString("base64")}`) };
  }
  function levelOf(v: unknown): number {
    return v === 2 || v === 3 ? v : 1;
  }
  function sessionOf(sid: string): { s: Session; filter: boolean } | null {
    const s = Object.prototype.hasOwnProperty.call(sessions, sid) ? sessions[sid] : undefined;
    if (!s) return null;
    const t = now();
    if (t > s.u + GRACE) { delete sessions[sid]; saveSoon(); return null; }
    return { s, filter: t <= s.u };
  }
  const sweep = setInterval(() => {
    const t = now();
    for (const [sid, s] of Object.entries(sessions)) if (t > s.u + GRACE) { delete sessions[sid]; saveSoon(); }
    passUses.clear();
  }, 3600_000);
  sweep.unref();

  // ── HTTP ──
  function body(req: IncomingMessage, max: number): Promise<Buffer> {
    return new Promise((ok, no) => {
      const c: Buffer[] = []; let n = 0;
      req.on("data", (x: Buffer) => { n += x.length; if (n > max) { no(new Fail(413, "Too big")); req.destroy(); return; } c.push(x); });
      req.on("end", () => ok(Buffer.concat(c)));
      req.on("error", no);
    });
  }
  const json = async (req: IncomingMessage) => { const b = await body(req, 16 * 1024); try { return b.length ? JSON.parse(b.toString("utf8")) : {}; } catch { throw new Fail(400, "Bad request"); } };

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const raw = req.url ?? "/";
    if (!raw.startsWith("/shield/") && !raw.startsWith("/q/")) return false;
    const url = new URL(raw, "http://x");
    const parts = url.pathname.split("/").filter(Boolean);
    const viaEdge = !!req.headers["cf-ray"];
    const send = (s: number, b: object) => { if (res.headersSent) return; res.writeHead(s, { "Content-Type": "application/json", "Cache-Control": "no-store" }); res.end(JSON.stringify(b)); };
    const run = async () => {
      // Light: plain DNS over HTTPS.
      if (parts[0] === "q" && parts.length === 2) {
        const sess = sessionOf(parts[1]);
        if (!sess || sess.s.m !== "l") { req.resume(); res.writeHead(403); res.end(); return; }
        let q: Buffer;
        if (req.method === "GET") q = Buffer.from(url.searchParams.get("dns") ?? "", "base64url");
        else if (req.method === "POST") q = await body(req, 4096);
        else { req.resume(); res.writeHead(405); res.end(); return; }
        const r = await resolve(q, sess.filter, sess.s.lv ?? 1);
        res.writeHead(200, { "Content-Type": "application/dns-message", "Cache-Control": "no-store" });
        res.end(r.resp);
        return;
      }
      const p = parts.slice(1).join("/");
      if (p === "keys" && req.method === "GET") return send(200, { on: state.on, keys: publicKeys() });
      if (p === "redeem" && req.method === "POST") return send(200, redeem(await json(req)));
      if (p === "level" && req.method === "POST") {
        // How hard a session blocks; the session's own id is the key to it.
        const b = await json(req);
        const sid = typeof b.sid === "string" ? b.sid : "";
        const sess = sessionOf(sid);
        if (!sess) return send(403, { error: "Get a new pass" });
        sess.s.lv = levelOf(b.level);
        saveSoon();
        return send(200, { ok: true, level: sess.s.lv });
      }
      if (p === "q" && req.method === "POST") {
        // Private: [nonce][sealed DNS] in, [nonce][sealed 1 byte (blocked?) + DNS] out.
        const sid = String(req.headers["x-sid"] ?? "");
        const sess = sessionOf(sid);
        const blob = await body(req, 8192);
        if (!sess || sess.s.m !== "p" || !sess.s.k) return send(403, { error: "Get a new pass" });
        const key = Buffer.from(sess.s.k, "base64");
        let q: Buffer;
        try {
          const d = createDecipheriv("aes-256-gcm", key, blob.subarray(0, 12));
          d.setAAD(Buffer.from("px-shield-q"));
          d.setAuthTag(blob.subarray(blob.length - 16));
          q = Buffer.concat([d.update(blob.subarray(12, blob.length - 16)), d.final()]);
        } catch { return send(400, { error: "Bad request" }); }
        const r = await resolve(q, sess.filter, sess.s.lv ?? 1);
        const iv = randomBytes(12);
        const c = createCipheriv("aes-256-gcm", key, iv);
        c.setAAD(Buffer.from("px-shield-a"));
        const out = Buffer.concat([iv, c.update(Buffer.concat([Buffer.from([r.blocked ? 1 : 0]), r.resp])), c.final(), c.getAuthTag()]);
        res.writeHead(200, { "Content-Type": "application/octet-stream", "Cache-Control": "no-store" });
        res.end(out);
        return;
      }
      // Signed-in calls: only on the private address, never through Cloudflare.
      if (viaEdge) { req.resume(); return send(403, { error: "Use the private address" }); }
      const me = opts.who(req);
      if (!me) { req.resume(); return send(401, { error: "Log in again" }); }
      if (p === "issue" && req.method === "POST") return send(200, issue(me, await json(req)));
      if (p === "admin") {
        if (!opts.isAdmin(me)) { req.resume(); return send(403, { error: "Only the admin can do that" }); }
        if (req.method === "POST") {
          const b = await json(req);
          if (typeof b.on === "boolean") state.on = b.on;
          if (Array.isArray(b.allow)) state.allow = b.allow.filter((x: unknown) => typeof x === "string" && /^[a-z0-9.-]{1,253}$/.test(x.toLowerCase().trim())).map((x: string) => x.toLowerCase().trim()).slice(0, 500);
          saveSoon();
        }
        const t = now();
        return send(200, { on: state.on, allow: state.allow, listsAt: state.listsAt, listSize: blocked.size });
      }
      req.resume();
      send(404, { error: "Not found" });
    };
    run().catch((e) => send(e instanceof Fail ? e.status : 502, { error: e instanceof Fail ? e.message : "Couldn't look that up" }));
    return true;
  }

  return {
    handle,
    updateLists,
    isBlocked,
    isOn: () => state.on,
    allowList: () => [...state.allow],
    close() { clearInterval(flushTimer); clearInterval(sweep); write("state.json", state); write("sessions.json", sessions); },
  };
}
