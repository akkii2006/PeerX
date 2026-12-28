// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Cloud Storage
//
// Encrypted file storage on a separate drive. Every file arrives already
// encrypted by the phone (contents, name, type and preview); this server never
// holds a key that opens any of it. It knows only random file numbers, sizes,
// times, and each account's public signing key.
//
// Accounts are their own thing: a Cloud ID comes from its own key pair and has
// nothing to do with PeerX or PeerZ. New accounts need an invite code made by
// the admin (the first account on a server), each with the storage it grants.
//
// Shared links: the file's key travels in the part of the link after "#",
// which browsers never send, so a shared file is still unreadable here.
//
// Set CLOUD=off to run without it.
// ─────────────────────────────────────────────────────────────────────────────

import { createHash, createHmac, createPublicKey, randomBytes, timingSafeEqual, verify as verifySig } from "crypto";
import fs from "fs";
import path from "path";
import { IncomingMessage, ServerResponse } from "http";
import { linkPage, folderPage, sendPage } from "./cloudWeb";

const GB = 1024 ** 3;
const DAY = 86400_000;
const num = (v: string | undefined, d: number) => (v && Number.isFinite(Number(v)) ? Number(v) : d);

export const CHUNK = 4 * 1024 * 1024;           // plaintext per piece
export const CHUNK_MAX = CHUNK + 12 + 16;       // nonce + tag
const MAX_META = 96 * 1024;
const MAX_LMETA = 4 * 1024;
const MAX_JSON = 256 * 1024;
const TOKEN_MS = 12 * 3600_000;
const INVITE_MS = 30 * DAY;
const PENDING_MS = 7 * DAY;
const ID_RE = /^(c|PeerX)-[0-9a-f]{20}$/;
/** Cloud IDs used to start "c-"; they are "PeerX-" now. Both log in. */
export const canonId = (id: string) => (id.startsWith("c-") ? `PeerX-${id.slice(2)}` : id);
const SHARE_RE = /^[A-Za-z0-9_-]{16}$/;
const MEMBER_RE = /^m-[A-Za-z0-9_-]{16}$/;
const TAG_RE = /^[A-Za-z0-9_-]{22}$/;
const MAX_SHORT_CT = 4 * 1024;
const SHORTS_PER_DAY = 30;
const FILE_RE = /^[A-Za-z0-9_-]{22}$/;
const LINK_RE = /^[A-Za-z0-9_-]{16}$/;
const CODE_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/** No "last used" and no invite code: the server doesn't track when people
 *  use their account, or which invite brought them. */
type Account = {
  pub: string; quota: number; used: number;
  linksOff?: boolean; sharesOff?: boolean; mailOff?: boolean; shieldOff?: boolean;
};
/** [share]: in a shared folder; [by]: who added it (an account or member id). */
type CloudFile = { owner: string; size: number; chunks: number; meta: string; at: number; done: boolean; got: number[]; share?: string; by?: string };
type Member = { secret: string; at: number; web: boolean };
type ShareInvite = { at: number; expires: number; max: number; joined: number };
/** A shared folder: its files count toward the owner's storage. [meta] is sealed with the folder's key. */
type Share = { owner: string; at: number; meta: string; members: Record<string, Member>; invites: Record<string, ShareInvite> };
/** A short link: only a lookup tag and the sealed address are kept. */
type Short = { owner: string; ct: string; at: number; expires: number; pw: boolean };
/** [used]: only that it was used, never by whom. */
type Invite = { quota: number; at: number; expires: number; used?: boolean; cancelled?: boolean };
type Link = { owner: string; file: string; at: number; expires: number; max: number; downloads: number; lmeta: string };
type State = {
  admin?: string;
  accounts: Record<string, Account>;
  files: Record<string, CloudFile>;
  invites: Record<string, Invite>;
  links: Record<string, Link>;
  shares?: Record<string, Share>;
  shorts?: Record<string, Short>;
};

class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}

const has = <T>(o: Record<string, T>, k: string): T | undefined => (Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined);

export type CloudOptions = {
  root: string;
  /** Refuse to work unless [root] is its own mounted drive (not a folder on the SD card). */
  requireMount?: boolean;
  /** Space kept free on the drive, never given out. */
  reserve?: number;
  /** For tests: pretend the drive is this big. */
  capacity?: number;
  adminId?: string;
  now?: () => number;
  /** Counts from elsewhere for the admin screen (chat links). */
  extraStats?: () => Record<string, unknown>;
  setChatLinksOff?: (off: boolean) => void;
  /** The server's notice (short) and description (long), shown to everyone. */
  setServerText?: (notice: string, desc: string) => void;
  /** A message from "PeerX" to every phone; returns how many. */
  broadcast?: (text: string) => number;
  /** Asks every Android phone to download the newest app now. */
  pushUpdate?: () => number;
  /** Mail counts for an account, for the admin's list (never contents). */
  mailStats?: (id: string) => Record<string, unknown>;
  /** VPN settings for an account, for the admin's list. */
  vpnOf?: (id: string) => Record<string, unknown>;
  /** An account was deleted: its Mail goes too. */
  onAccountGone?: (id: string) => void;
};

export function createCloud(opts: CloudOptions) {
  const root = opts.root;
  const FILES = path.join(root, "files");
  const STATE = path.join(root, "cloud.json");
  const reserve = opts.reserve ?? 10 * GB;
  const now = opts.now ?? Date.now;
  let state: State = { accounts: {}, files: {}, invites: {}, links: {}, shares: {}, shorts: {} };
  const shares = () => (state.shares ??= {});
  const shorts = () => (state.shorts ??= {});
  let dirty = false;
  let loaded = false;

  // ── The drive ─────────────────────────────────────────────────────────────

  /** The drive is there: its own mount, not the folder it hangs on. */
  function online(): boolean {
    try {
      const st = fs.statSync(root);
      if (!st.isDirectory()) return false;
      if (!opts.requireMount) return true;
      return st.dev !== fs.statSync(path.dirname(root)).dev;
    } catch {
      return false;
    }
  }

  function load(): void {
    if (loaded || !online()) return;
    try {
      state = { ...state, ...JSON.parse(fs.readFileSync(STATE, "utf8")) };
    } catch (err: any) {
      // A damaged file must not be overwritten by an empty one.
      if (err?.code !== "ENOENT") throw new Error(`Cloud data is unreadable: ${STATE}`);
    }
    fs.mkdirSync(FILES, { recursive: true, mode: 0o700 });
    loaded = true;
    migrateIds();
    forgetTracking();
  }

  /** Older servers kept when each account was last used, which invite code
   *  each account came from (and who used it), and when shared-folder members
   *  were last around. None of it is kept now: wiped here, once. */
  function forgetTracking(): void {
    let gone = false;
    for (const a of Object.values(state.accounts) as any[]) {
      if ("lastActive" in a) { delete a.lastActive; gone = true; }
      if ("code" in a) { delete a.code; gone = true; }
      if ("at" in a) { delete a.at; gone = true; } // when it was made: not kept
    }
    for (const i of Object.values(state.invites) as any[]) {
      if ("usedBy" in i) { if (i.usedBy) i.used = true; delete i.usedBy; gone = true; }
    }
    for (const x of Object.values(shares())) {
      for (const m of Object.values(x.members) as any[]) if ("lastActive" in m) { delete m.lastActive; gone = true; }
    }
    if (gone) { changed(); flush(); }
  }

  /** Old "c-" Cloud IDs become "PeerX-": in the records and the folders. */
  function migrateIds(): void {
    let moved = false;
    for (const old of Object.keys(state.accounts)) {
      if (!old.startsWith("c-")) continue;
      const id = canonId(old);
      if (!has(state.accounts, id)) state.accounts[id] = state.accounts[old];
      delete state.accounts[old];
      try {
        const from = path.join(FILES, old);
        if (fs.existsSync(from)) fs.renameSync(from, path.join(FILES, id));
      } catch {}
      moved = true;
    }
    if (!moved && !(state.admin ?? "").startsWith("c-")) return;
    if (state.admin) state.admin = canonId(state.admin);
    for (const f of Object.values(state.files)) { f.owner = canonId(f.owner); if (f.by) f.by = canonId(f.by); }
    for (const l of Object.values(state.links)) l.owner = canonId(l.owner);
    for (const x of Object.values(shares())) x.owner = canonId(x.owner);
    for (const x of Object.values(shorts())) x.owner = canonId(x.owner);
    changed();
    flush();
  }

  function flush(): void {
    // Never write while the drive is away: that would land on the SD card.
    if (!dirty || !loaded || !online()) return;
    dirty = false;
    try {
      const tmp = `${STATE}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(state), { mode: 0o600 });
      fs.renameSync(tmp, STATE);
    } catch {
      dirty = true;
    }
  }
  const changed = () => { dirty = true; };

  function driveTotal(): number {
    if (opts.capacity !== undefined) return opts.capacity;
    try {
      const s = fs.statfsSync(root);
      return s.blocks * s.bsize;
    } catch {
      return 0;
    }
  }
  function driveFree(): number {
    if (opts.capacity !== undefined) return Math.max(0, opts.capacity - usedTotal());
    try {
      const s = fs.statfsSync(root);
      return s.bavail * s.bsize;
    } catch {
      return 0;
    }
  }
  const capacity = () => Math.max(0, driveTotal() - reserve);
  const usedTotal = () => Object.values(state.accounts).reduce((a, x) => a + x.used, 0);
  const liveInvite = (i: Invite) => !i.used && !i.cancelled && i.expires > now();
  /** Promised to people: every account's storage plus codes not used yet. */
  function given(): number {
    let n = 0;
    for (const a of Object.values(state.accounts)) n += a.quota;
    for (const i of Object.values(state.invites)) if (liveInvite(i)) n += i.quota;
    return n;
  }
  const left = () => Math.max(0, capacity() - given());

  // ── Housekeeping ─────────────────────────────────────────────────────────

  function fileDir(owner: string, id: string) {
    return path.join(FILES, owner, id);
  }

  function dropFile(id: string): void {
    const f = has(state.files, id);
    if (!f) return;
    const a = has(state.accounts, f.owner);
    if (a) a.used = Math.max(0, a.used - f.size);
    delete state.files[id];
    for (const [lid, l] of Object.entries(state.links)) if (l.file === id) delete state.links[lid];
    try { fs.rmSync(fileDir(f.owner, id), { recursive: true, force: true }); } catch {}
    changed();
  }

  function dropShare(sid: string): void {
    for (const [fid, f] of Object.entries(state.files)) if (f.share === sid) dropFile(fid);
    delete shares()[sid];
    changed();
  }

  function dropAccount(id: string): void {
    for (const [sid, x] of Object.entries(shares())) if (x.owner === id) dropShare(sid);
    for (const [tag, x] of Object.entries(shorts())) if (x.owner === id) delete shorts()[tag];
    for (const [fid, f] of Object.entries(state.files)) if (f.owner === id) dropFile(fid);
    delete state.accounts[id];
    try { fs.rmSync(path.join(FILES, id), { recursive: true, force: true }); } catch {}
    changed();
    try { opts.onAccountGone?.(id); } catch {}
  }

  function purge(): void {
    if (!loaded) return;
    const t = now();
    for (const [id, f] of Object.entries(state.files)) if (!f.done && t - f.at > PENDING_MS) dropFile(id);
    for (const [id, l] of Object.entries(state.links)) if (l.expires && t > l.expires + DAY) { delete state.links[id]; changed(); }
    for (const [tag, x] of Object.entries(shorts())) if (x.expires && t > x.expires) { delete shorts()[tag]; changed(); }
    for (const x of Object.values(shares())) {
      for (const [iid, i] of Object.entries(x.invites)) if (t > i.expires + DAY) { delete x.invites[iid]; changed(); }
    }
    for (const [code, i] of Object.entries(state.invites)) {
      if (!i.used && (i.cancelled || i.expires < t - 30 * DAY)) { delete state.invites[code]; changed(); }
    }
    // No account is ever removed for not being used: only by its owner or the admin.
  }

  const adminId = () => (opts.adminId ? canonId(opts.adminId) : state.admin);

  // ── Signatures and tokens ────────────────────────────────────────────────

  const idOf = (pub: Buffer) => `PeerX-${createHash("sha256").update(pub).digest("hex").slice(0, 20)}`;

  function checkSig(pubB64: string, text: string, sigB64: string): boolean {
    try {
      const pub = Buffer.from(pubB64, "base64");
      const sig = Buffer.from(sigB64, "base64");
      if (pub.length !== 32 || sig.length !== 64) return false;
      const key = createPublicKey({ key: { kty: "OKP", crv: "Ed25519", x: pub.toString("base64url") }, format: "jwk" });
      return verifySig(null, Buffer.from(text, "utf8"), key, sig);
    } catch {
      return false;
    }
  }

  const secret = randomBytes(32);
  const mac = (text: string) => createHmac("sha256", secret).update(text).digest("base64url");
  function token(id: string): string {
    const body = `${id}.${now() + TOKEN_MS}`;
    return `${body}.${mac(body)}`;
  }
  function who(req: IncomingMessage): string | null {
    const h = req.headers.authorization ?? "";
    if (!h.startsWith("Bearer ")) return null;
    const [id, exp, m] = h.slice(7).split(".");
    if (!id || !exp || !m) return null;
    const want = Buffer.from(mac(`${id}.${exp}`));
    const got = Buffer.from(m);
    if (want.length !== got.length || !timingSafeEqual(want, got) || Number(exp) < now()) return null;
    return has(state.accounts, id) ? id : null;
  }

  const nonces = new Map<string, { id: string; until: number }>();

  // ── Limits ───────────────────────────────────────────────────────────────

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
    String(req.headers["x-forwarded-for"] ?? "").split(",")[0].trim() || req.socket.remoteAddress || "?";

  // ── Helpers ──────────────────────────────────────────────────────────────

  const str = (v: unknown, max: number) => (typeof v === "string" && v.length <= max ? v : "");
  const int = (v: unknown) => (typeof v === "number" && Number.isSafeInteger(v) ? v : NaN);
  const normCode = (c: unknown) => (typeof c === "string" ? c.toUpperCase().replace(/[^0-9A-Z]/g, "").replace(/O/g, "0").replace(/[IL]/g, "1") : "");

  function newCode(): string {
    for (;;) {
      const b = randomBytes(8);
      let c = "";
      for (let i = 0; i < 8; i++) c += CODE_ALPHABET[b[i] & 31];
      if (!has(state.invites, c)) return c;
    }
  }
  const showCode = (c: string) => `${c.slice(0, 4)}-${c.slice(4)}`;

  function account(id: string): Account {
    const a = has(state.accounts, id);
    if (!a) throw new Fail(401, "Log in again");
    return a;
  }

  function myself(id: string) {
    const a = account(id);
    return {
      id, quota: a.quota, used: a.used, admin: id === adminId(),
      linksOff: !!a.linksOff, mailOff: !!a.mailOff, shieldOff: !!a.shieldOff,
    };
  }

  // ── Accounts ─────────────────────────────────────────────────────────────

  function checkInvite(body: any) {
    const code = normCode(body.code);
    const i = has(state.invites, code);
    if (!i || !liveInvite(i)) return { ok: false };
    return { ok: true, quota: i.quota, expires: i.expires };
  }

  function register(body: any) {
    const pub = str(body.pub, 64);
    const at = int(body.at);
    const sig = str(body.sig, 128);
    const code = normCode(body.code);
    if (!pub || !sig || !Number.isFinite(at) || Math.abs(now() - at) > 10 * 60_000) throw new Fail(400, "Bad request");
    if (!checkSig(pub, `peerx-cloud-register|${pub}|${code}|${at}`, sig)) throw new Fail(403, "That key doesn't check out");
    const raw = Buffer.from(pub, "base64");
    const id = idOf(raw);
    if (has(state.accounts, id)) throw new Fail(409, "That account already exists. Log in instead");
    // The very first account needs no code and becomes the admin (or, with
    // CLOUD_ADMIN_ID set, only that account may be the first).
    const first = !state.admin && Object.keys(state.accounts).length === 0 && (!opts.adminId || opts.adminId === id);
    let quota: number;
    let inv: Invite | undefined;
    if (first) {
      quota = Math.min(5 * GB, capacity());
      if (quota <= 0) throw new Fail(507, "The drive has no room");
    } else {
      inv = has(state.invites, code);
      if (!inv || !liveInvite(inv)) throw new Fail(403, "That code doesn't work");
      quota = inv.quota;
    }
    const t = now();
    state.accounts[id] = { pub, quota, used: 0 };
    if (inv) inv.used = true;
    if (first && !opts.adminId) state.admin = id;
    changed();
    flush();
    return { ...myself(id), token: token(id) };
  }

  function challenge(body: any) {
    const id = canonId(str(body.id, 40));
    if (!ID_RE.test(id) || !has(state.accounts, id)) throw new Fail(404, "No account with that Cloud ID");
    const nonce = randomBytes(24).toString("base64url");
    if (nonces.size > 5000) nonces.clear();
    nonces.set(nonce, { id, until: now() + 2 * 60_000 });
    return { nonce };
  }

  function login(body: any) {
    const rawId = str(body.id, 40);
    const id = canonId(rawId);
    const nonce = str(body.nonce, 64);
    const sig = str(body.sig, 128);
    const n = nonces.get(nonce);
    nonces.delete(nonce);
    const a = has(state.accounts, id);
    if (!n || n.id !== id || n.until < now() || !a) throw new Fail(403, "Log in failed. Try again");
    if (!checkSig(a.pub, `peerx-cloud-login|${rawId}|${nonce}`, sig)) throw new Fail(403, "That key doesn't match this Cloud ID");
    return { ...myself(id), token: token(id) };
  }

  // ── Files ────────────────────────────────────────────────────────────────

  function listFiles(me: string) {
    const files = [];
    for (const [id, f] of Object.entries(state.files)) {
      // "have": which pieces are in, so a cut-off upload carries on from there.
      if (f.owner === me && !f.share) files.push({ id, size: f.size, chunks: f.chunks, meta: f.meta, at: f.at, done: f.done, have: f.done ? "" : f.got.map((x) => (x >= 0 ? "1" : "0")).join("") });
    }
    return { files, ...myself(me) };
  }

  function newFile(me: string, body: any, share?: string, by?: string) {
    const a = account(me);
    const size = int(body.size);
    const chunks = int(body.chunks);
    const meta = str(body.meta, MAX_META);
    if (!meta || !Number.isFinite(size) || size < 0 || !Number.isFinite(chunks) || chunks < 0) throw new Fail(400, "Bad request");
    if ((size === 0) !== (chunks === 0) || chunks > Math.ceil(size / 28) || size > chunks * CHUNK_MAX) throw new Fail(400, "Bad request");
    if (a.used + size > a.quota) throw new Fail(403, "Not enough Cloud Storage left");
    if (driveFree() - size < 512 * 1024 * 1024) throw new Fail(507, "The drive is full");
    const count = Object.values(state.files).filter((f) => f.owner === me).length;
    if (count >= 100_000) throw new Fail(403, "Too many files");
    const id = randomBytes(16).toString("base64url");
    state.files[id] = { owner: me, size, chunks, meta, at: now(), done: size === 0, got: new Array(chunks).fill(-1), ...(share ? { share, by } : {}) };
    a.used += size;
    changed();
    return { id };
  }

  function mine(me: string, id: string): CloudFile {
    const f = FILE_RE.test(id) ? has(state.files, id) : undefined;
    if (!f || f.owner !== me || f.share) throw new Fail(404, "No such file");
    return f;
  }

  function putChunk(resolve: () => CloudFile, id: string, index: number, req: IncomingMessage, res: ServerResponse, reply: (s: number, b: object) => void): void {
    let f: CloudFile;
    try {
      f = resolve();
    } catch (e: any) {
      req.resume();
      return reply(e.status ?? 404, { error: e.message });
    }
    const size = Number(req.headers["content-length"] ?? "-1");
    const refuse = (status: number, message: string) => {
      if (!res.headersSent) {
        res.writeHead(status, { "Content-Type": "application/json", Connection: "close" });
        res.end(JSON.stringify({ error: message }), () => req.destroy());
      }
    };
    if (f.done) return refuse(409, "That file is already complete");
    if (!Number.isInteger(index) || index < 0 || index >= f.chunks) return refuse(400, "Bad piece number");
    if (!Number.isInteger(size) || size < 28 || size > CHUNK_MAX) return refuse(413, "Bad piece size");
    // The pieces can never add up to more than was declared (and paid for).
    const others = f.got.reduce((acc, x, i) => (i !== index && x > 0 ? acc + x : acc), 0);
    if (others + size > f.size) return refuse(413, "More than the file's size");
    const dir = fileDir(f.owner, id);
    fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
    const tmp = path.join(dir, `${index}.part`);
    const out = fs.createWriteStream(tmp, { mode: 0o600 });
    let got = 0, finished = false;
    const end = (ok: boolean, status = 400, message = "Upload failed") => {
      if (finished) return;
      finished = true;
      if (!ok) {
        out.destroy();
        try { fs.unlinkSync(tmp); } catch {}
        return refuse(status, message);
      }
      try {
        fs.renameSync(tmp, path.join(dir, String(index)));
      } catch {
        return refuse(507, "The drive could not save that");
      }
      const cur = has(state.files, id);
      if (cur) { cur.got[index] = got; changed(); }
      reply(200, { ok: true });
    };
    req.on("data", (c: Buffer) => {
      got += c.length;
      if (got > size) end(false, 413, "Bad piece size");
    });
    req.on("aborted", () => end(false));
    req.on("error", () => end(false));
    out.on("error", () => end(false, 507, "The drive could not save that"));
    out.on("finish", () => end(got === size));
    req.pipe(out);
  }

  function finishFile(f: CloudFile) {
    if (f.done) return { ok: true };
    const total = f.got.reduce((a, x) => a + (x > 0 ? x : 0), 0);
    if (f.got.some((x) => x < 0)) throw new Fail(409, "Some pieces are missing");
    if (total !== f.size) throw new Fail(409, "The pieces don't add up");
    f.done = true;
    changed();
    return { ok: true };
  }

  function getChunk(dir: string, index: number, req: IncomingMessage, res: ServerResponse): void {
    const file = path.join(dir, String(index));
    const stream = fs.createReadStream(file);
    stream.on("error", () => { if (!res.headersSent) { res.writeHead(404); } res.end(); });
    stream.on("open", () => {
      let size = 0;
      try { size = fs.statSync(file).size; } catch {}
      res.writeHead(200, { "Content-Type": "application/octet-stream", "Content-Length": size, "Cache-Control": "no-store" });
      stream.pipe(res);
    });
    res.on("close", () => stream.destroy());
  }

  function setMeta(f: CloudFile, body: any) {
    const meta = str(body.meta, MAX_META);
    if (!meta) throw new Fail(400, "Bad request");
    f.meta = meta;
    changed();
    return { ok: true };
  }

  // ── Links ────────────────────────────────────────────────────────────────

  function newLink(me: string, body: any) {
    const a = account(me);
    if (a.linksOff) throw new Fail(403, "Shared links are turned off for this account");
    const file = str(body.file, 40);
    const f = mine(me, file);
    if (!f.done || f.size === 0) throw new Fail(400, "That file can't be shared");
    const expires = int(body.expires);
    const max = int(body.max);
    const lmeta = str(body.lmeta, MAX_LMETA);
    if (!lmeta || !Number.isFinite(expires) || expires < 0 || !Number.isFinite(max) || max < 0 || max > 1_000_000) throw new Fail(400, "Bad request");
    if (expires && expires < now()) throw new Fail(400, "That time has passed");
    if (Object.values(state.links).filter((l) => l.owner === me).length >= 1000) throw new Fail(403, "Too many links");
    let id: string;
    do { id = randomBytes(12).toString("base64url"); } while (has(state.links, id));
    state.links[id] = { owner: me, file, at: now(), expires, max, downloads: 0, lmeta };
    changed();
    return { id };
  }

  function listLinks(me: string) {
    const links = [];
    for (const [id, l] of Object.entries(state.links)) if (l.owner === me) links.push({ id, file: l.file, at: l.at, expires: l.expires, max: l.max, downloads: l.downloads });
    return { links };
  }

  /** A link anyone may open, or why not. */
  function openLink(id: string): { l: Link; f: CloudFile } {
    const l = LINK_RE.test(id) ? has(state.links, id) : undefined;
    const f = l ? has(state.files, l.file) : undefined;
    const a = l ? has(state.accounts, l.owner) : undefined;
    if (!l || !f || !a || a.linksOff || !f.done) throw new Fail(404, "This link doesn't work");
    if (l.expires && now() > l.expires) throw new Fail(410, "This link has expired");
    if (l.max && l.downloads >= l.max) throw new Fail(410, "This link has been used up");
    return { l, f };
  }

  // ── Admin ────────────────────────────────────────────────────────────────

  function needAdmin(me: string) {
    if (me !== adminId()) throw new Fail(403, "Only the admin can do that");
  }

  function overview(me: string) {
    needAdmin(me);
    const people = Object.entries(state.accounts).map(([id, a]) => ({
      id, quota: a.quota, used: a.used, linksOff: !!a.linksOff, mailOff: !!a.mailOff, shieldOff: !!a.shieldOff, admin: id === adminId(),
      sharesOff: !!a.sharesOff, ...(opts.vpnOf?.(id) ?? {}),
    }));
    const invites = Object.entries(state.invites)
      .filter(([, i]) => !i.cancelled)
      .map(([c, i]) => ({ code: showCode(c), quota: i.quota, at: i.at, expires: i.expires, used: !!i.used, expired: !i.used && i.expires <= now() }));
    return { driveTotal: driveTotal(), driveFree: driveFree(), capacity: capacity(), given: given(), left: left(), reserve, people, invites, ...(opts.extraStats?.() ?? {}) };
  }

  function makeInvite(me: string, body: any) {
    needAdmin(me);
    const quota = int(body.quota);
    if (!Number.isFinite(quota) || quota < 100 * 1024 * 1024) throw new Fail(400, "Give at least 0.1 GB");
    const room = left();
    if (quota > room) throw new Fail(403, `Only ${(room / GB).toFixed(1)} GB left to give`);
    const code = newCode();
    const t = now();
    state.invites[code] = { quota, at: t, expires: t + INVITE_MS };
    changed();
    flush();
    return { code: showCode(code), quota, expires: t + INVITE_MS };
  }

  function cancelInvite(me: string, body: any) {
    needAdmin(me);
    const i = has(state.invites, normCode(body.code));
    if (!i || i.used) throw new Fail(404, "No such code");
    i.cancelled = true;
    changed();
    return { ok: true };
  }

  function setQuota(me: string, body: any) {
    needAdmin(me);
    const id = canonId(str(body.id, 40));
    const a = has(state.accounts, id);
    const quota = int(body.quota);
    if (!a || !Number.isFinite(quota)) throw new Fail(400, "Bad request");
    if (quota < a.used) throw new Fail(403, `They already use ${(a.used / GB).toFixed(2)} GB`);
    if (quota - a.quota > left()) throw new Fail(403, `Only ${(left() / GB).toFixed(1)} GB left to give`);
    a.quota = quota;
    changed();
    return { ok: true };
  }

  function adminDelete(me: string, body: any) {
    needAdmin(me);
    const id = canonId(str(body.id, 40));
    if (!has(state.accounts, id)) throw new Fail(404, "No such account");
    if (id === adminId()) throw new Fail(403, "Delete your own account from its settings");
    dropAccount(id);
    return { ok: true };
  }

  function adminShares(me: string, body: any) {
    needAdmin(me);
    const a = has(state.accounts, canonId(str(body.id, 40)));
    if (!a) throw new Fail(404, "No such account");
    a.sharesOff = body.off === true;
    changed();
    return { ok: true };
  }

  function adminLinks(me: string, body: any) {
    needAdmin(me);
    const a = has(state.accounts, canonId(str(body.id, 40)));
    if (!a) throw new Fail(404, "No such account");
    a.linksOff = body.off === true;
    changed();
    return { ok: true };
  }


  // ── Shared folders ───────────────────────────────────────────────────────
  //
  // A shared folder has its own key, which the server never sees: it travels
  // in a PeerX message or after "#" in an invite link. Members need no Cloud
  // account: joining gives them a random member ID and secret, nothing more.
  // Everything they add counts toward the owner's storage.

  const sha = (t: string) => createHash("sha256").update(t).digest("base64url");

  function share(sid: string): Share {
    const x = SHARE_RE.test(sid) ? has(shares(), sid) : undefined;
    if (!x) throw new Fail(404, "This shared folder is gone");
    return x;
  }

  function ownShare(me: string, sid: string): Share {
    const x = share(sid);
    if (x.owner !== me) throw new Fail(404, "This shared folder is gone");
    return x;
  }

  /** Who is asking about [sid]: its owner (signed in) or one of its members. */
  function inShare(req: IncomingMessage, sid: string): { x: Share; by: string; owner: boolean } {
    const x = share(sid);
    const a = has(state.accounts, x.owner);
    if (!a || a.sharesOff) throw new Fail(403, "This shared folder is turned off");
    const me = who(req);
    if (me && me === x.owner) return { x, by: me, owner: true };
    const h = req.headers.authorization ?? "";
    if (h.startsWith("Member ")) {
      const [id, secret] = h.slice(7).split(".");
      const m = id ? has(x.members, id) : undefined;
      if (m && secret) {
        const want = Buffer.from(m.secret);
        const got = Buffer.from(sha(secret));
        if (want.length === got.length && timingSafeEqual(want, got)) {
          return { x, by: id, owner: false };
        }
      }
    }
    throw new Fail(401, "You are not in this shared folder");
  }

  function newShare(me: string, body: any) {
    const a = account(me);
    if (a.sharesOff) throw new Fail(403, "Shared folders are turned off for this account");
    const meta = str(body.meta, MAX_LMETA);
    if (!meta) throw new Fail(400, "Bad request");
    if (Object.values(shares()).filter((x) => x.owner === me).length >= 200) throw new Fail(403, "Too many shared folders");
    let id: string;
    do { id = randomBytes(12).toString("base64url"); } while (has(shares(), id));
    shares()[id] = { owner: me, at: now(), meta, members: {}, invites: {} };
    changed();
    return { id };
  }

  function myShares(me: string) {
    const out = [];
    for (const [id, x] of Object.entries(shares())) {
      if (x.owner !== me) continue;
      let used = 0, files = 0;
      for (const f of Object.values(state.files)) if (f.share === id) { used += f.size; files++; }
      out.push({ id, at: x.at, members: Object.keys(x.members).length, invites: Object.values(x.invites).filter((i) => i.expires > now() && i.joined < i.max).length, used, files });
    }
    return { shares: out };
  }

  function sharePeople(me: string, sid: string) {
    const x = ownShare(me, sid);
    return {
      members: Object.entries(x.members).map(([id, m]) => ({ id, at: m.at, web: m.web })),
      invites: Object.entries(x.invites).map(([id, i]) => ({ id, at: i.at, expires: i.expires, max: i.max, joined: i.joined })),
    };
  }

  function shareInvite(me: string, sid: string, body: any) {
    const x = ownShare(me, sid);
    const expires = int(body.expires);
    const max = int(body.max);
    if (!Number.isFinite(expires) || expires < now() || expires > now() + 365 * DAY) throw new Fail(400, "Pick when it ends");
    if (!Number.isFinite(max) || max < 1 || max > 500) throw new Fail(400, "Pick how many people");
    if (Object.keys(x.invites).length >= 100) throw new Fail(403, "Too many invites");
    let id: string;
    do { id = randomBytes(12).toString("base64url"); } while (Object.values(shares()).some((y) => has(y.invites, id)));
    x.invites[id] = { at: now(), expires, max, joined: 0 };
    changed();
    return { id, expires, max };
  }

  function join(body: any, web: boolean) {
    const iid = str(body.invite, 20);
    let found: [string, Share, ShareInvite] | undefined;
    for (const [sid, x] of Object.entries(shares())) {
      const i = SHARE_RE.test(iid) ? has(x.invites, iid) : undefined;
      if (i) { found = [sid, x, i]; break; }
    }
    if (!found) throw new Fail(404, "This invite doesn't work");
    const [sid, x, i] = found;
    const a = has(state.accounts, x.owner);
    if (!a || a.sharesOff) throw new Fail(403, "This shared folder is turned off");
    if (i.expires < now()) throw new Fail(410, "This invite has expired");
    if (i.joined >= i.max) throw new Fail(410, "This invite is full");
    if (Object.keys(x.members).length >= 500) throw new Fail(403, "This shared folder is full");
    const id = `m-${randomBytes(12).toString("base64url")}`;
    const secret = randomBytes(24).toString("base64url");
    x.members[id] = { secret: sha(secret), at: now(), web };
    i.joined++;
    changed();
    flush();
    return { share: sid, member: id, secret, meta: x.meta };
  }

  function shareFiles(req: IncomingMessage, sid: string) {
    const { x, by, owner } = inShare(req, sid);
    const o = has(state.accounts, x.owner)!;
    const files = [];
    for (const [id, f] of Object.entries(state.files)) {
      if (f.share !== sid) continue;
      files.push({ id, size: f.size, chunks: f.chunks, meta: f.meta, at: f.at, done: f.done, have: f.done ? "" : f.got.map((g) => (g >= 0 ? "1" : "0")).join(""), mine: f.by === by });
    }
    return { files, meta: x.meta, me: by, owner, room: Math.max(0, o.quota - o.used) };
  }

  function shareNewFile(req: IncomingMessage, sid: string, body: any) {
    const { x, by } = inShare(req, sid);
    const r = newFile(x.owner, body, sid, by);
    return r;
  }

  /** A file in a shared folder that [req] may use; [write]: only its adder or the owner. */
  function shareFile(req: IncomingMessage, sid: string, fid: string, write: boolean): { f: CloudFile; by: string } {
    const { by, owner } = inShare(req, sid);
    const f = FILE_RE.test(fid) ? has(state.files, fid) : undefined;
    if (!f || f.share !== sid) throw new Fail(404, "No such file");
    if (write && !owner && f.by !== by) throw new Fail(403, "Only the person who added it can change that");
    return { f, by };
  }

  // ── Short links ──────────────────────────────────────────────────────────
  //
  // The phone turns the 5-letter code into a lookup tag and a key; only the
  // tag and the sealed address come here. Without the code (and password, if
  // set) the address can't be read, and the admin never sees short links.

  function newShort(me: string, body: any) {
    account(me);
    const tag = str(body.tag, 22);
    const ct = str(body.ct, MAX_SHORT_CT);
    const expires = int(body.expires);
    if (!TAG_RE.test(tag) || !ct || !Number.isFinite(expires) || expires < 0) throw new Fail(400, "Bad request");
    if (expires && expires < now()) throw new Fail(400, "That time has passed");
    if (has(shorts(), tag)) throw new Fail(409, "Taken");
    const t = now();
    const today = Object.values(shorts()).filter((x) => x.owner === me && t - x.at < DAY).length;
    if (today >= SHORTS_PER_DAY) throw new Fail(429, `Up to ${SHORTS_PER_DAY} short links a day`);
    if (Object.values(shorts()).filter((x) => x.owner === me).length >= 2000) throw new Fail(403, "Too many short links");
    shorts()[tag] = { owner: me, ct, at: t, expires, pw: body.pw === true };
    changed();
    return { ok: true };
  }

  function myShorts(me: string) {
    return { shorts: Object.entries(shorts()).filter(([, x]) => x.owner === me).map(([tag, x]) => ({ tag, at: x.at, expires: x.expires, pw: x.pw })) };
  }

  function lookShort(tag: string) {
    const x = TAG_RE.test(tag) ? has(shorts(), tag) : undefined;
    if (!x || (x.expires && x.expires < now())) throw new Fail(404, "This link doesn't work");
    return { ct: x.ct, pw: x.pw };
  }

  // ── Routing ──────────────────────────────────────────────────────────────

  function readJson(req: IncomingMessage): Promise<any> {
    return new Promise((resolve, reject) => {
      let size = 0;
      const parts: Buffer[] = [];
      req.on("data", (c: Buffer) => {
        size += c.length;
        if (size > MAX_JSON) { reject(new Fail(413, "Too big")); req.destroy(); return; }
        parts.push(c);
      });
      req.on("end", () => {
        try {
          const j = parts.length ? JSON.parse(Buffer.concat(parts).toString("utf8")) : {};
          resolve(j && typeof j === "object" ? j : {});
        } catch {
          reject(new Fail(400, "Bad request"));
        }
      });
      req.on("error", reject);
    });
  }

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const raw = req.url ?? "/";
    const page = raw.startsWith("/s/");
    if (raw.startsWith("/f/")) { sendPage(res, folderPage); return true; }
    if (!raw.startsWith("/cloud/") && !raw.startsWith("/pub/f/") && !raw.startsWith("/pub/s/") && !page) return false;
    const reply = (status: number, body: object) => {
      if (res.headersSent) return;
      res.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
      res.end(JSON.stringify(body));
    };
    if (page) {
      // The page itself holds nothing: it reads the key from after "#".
      sendPage(res, linkPage);
      return true;
    }
    load();
    // Checked on every request: if the drive drops off, nothing may be read
    // from or written to the folder it was mounted on.
    if (!loaded || !online()) { req.resume(); reply(503, { error: "PeerX Cloud is offline right now" }); return true; }

    const url = new URL(raw, "http://x");
    const p = url.pathname;
    const ip = ipOf(req);
    const parts = p.split("/").filter(Boolean); // ["cloud", ...]

    const run = async () => {
      // ── Short links (anyone with the code) ──
      if (parts[0] === "pub" && parts[1] === "s" && parts.length === 3 && req.method === "GET") {
        if (limited(`short:${ip}`, 60) || limited("short:all", 3000)) throw new Fail(429, "Slow down a little");
        return reply(200, lookShort(parts[2]));
      }
      // ── Shared folders (members and the owner) ──
      if (parts[0] === "pub" && parts[1] === "f") {
        if (limited(`sf:${ip}`, 1200)) throw new Fail(429, "Slow down a little");
        if (parts[2] === "join" && parts.length === 3 && req.method === "POST") {
          if (limited(`join:${ip}`, 20)) throw new Fail(429, "Slow down a little");
          const body = await readJson(req);
          return reply(200, join(body, body.web === true));
        }
        const sid = parts[2] ?? "";
        if (parts.length === 3 && req.method === "GET") return reply(200, shareFiles(req, sid));
        if (parts.length === 4 && parts[3] === "leave" && req.method === "POST") {
          const { x, by, owner } = inShare(req, sid);
          if (!owner) { delete x.members[by]; changed(); }
          return reply(200, { ok: true });
        }
        if (parts.length === 4 && parts[3] === "files" && req.method === "POST") {
          return reply(200, shareNewFile(req, sid, await readJson(req)));
        }
        if (parts[3] === "files" && parts.length === 7 && parts[5] === "c") {
          const fid = parts[4];
          const i = Number(parts[6]);
          if (req.method === "PUT") return putChunk(() => { const r = shareFile(req, sid, fid, true); if (r.f.by !== r.by) throw new Fail(403, "Not yours"); return r.f; }, fid, i, req, res, reply);
          if (req.method === "GET") {
            const { f } = shareFile(req, sid, fid, false);
            if (!Number.isInteger(i) || i < 0 || i >= f.chunks) throw new Fail(404, "No such piece");
            return getChunk(fileDir(f.owner, fid), i, req, res);
          }
        }
        if (parts[3] === "files" && parts.length === 6 && req.method === "POST") {
          const fid = parts[4];
          const body = await readJson(req);
          if (parts[5] === "done") return reply(200, finishFile(shareFile(req, sid, fid, true).f));
          if (parts[5] === "meta") return reply(200, setMeta(shareFile(req, sid, fid, true).f, body));
          if (parts[5] === "delete") {
            shareFile(req, sid, fid, true);
            const drop = (id: string) => {
              dropFile(id);
            };
            drop(fid);
            return reply(200, { ok: true });
          }
        }
        throw new Fail(404, "Not found");
      }
      // ── Anyone ──
      if (parts[1] === "l" && req.method === "GET") {
        if (limited(`link:${parts[2]}`, 600)) throw new Fail(429, "Slow down a little");
        const { l, f } = openLink(parts[2] ?? "");
        if (parts.length === 3) return reply(200, { size: f.size, chunks: f.chunks, lmeta: l.lmeta });
        if (parts.length === 5 && parts[3] === "c") {
          const i = Number(parts[4]);
          if (!Number.isInteger(i) || i < 0 || i >= f.chunks) throw new Fail(404, "No such piece");
          if (i === 0) { l.downloads++; changed(); }
          return getChunk(fileDir(l.owner, l.file), i, req, res);
        }
        throw new Fail(404, "Not found");
      }
      if (req.method === "POST" && ["invite", "register", "challenge", "login"].includes(parts[1]) && parts.length <= 3) {
        const body = await readJson(req);
        if (p === "/cloud/invite/check") {
          if (limited(`check:${ip}`, 30) || limited("check:all", 300)) throw new Fail(429, "Slow down a little");
          const r = checkInvite(body);
          if (!r.ok && limited("badcode", 60, 3600_000)) throw new Fail(429, "Too many wrong codes. Try later");
          return reply(200, r);
        }
        if (p === "/cloud/register") {
          if (limited(`reg:${ip}`, 10)) throw new Fail(429, "Slow down a little");
          return reply(200, register(body));
        }
        if (p === "/cloud/challenge") {
          if (limited(`ch:${ip}`, 60)) throw new Fail(429, "Slow down a little");
          return reply(200, challenge(body));
        }
        if (p === "/cloud/login") {
          if (limited(`login:${ip}`, 60)) throw new Fail(429, "Slow down a little");
          return reply(200, login(body));
        }
      }
      if (p === "/cloud/setup" && req.method === "GET") {
        // Whether a first account (the admin) can still be made without a code.
        return reply(200, { open: !state.admin && Object.keys(state.accounts).length === 0 });
      }

      // ── Signed in ──
      const me = who(req);
      if (!me) throw new Fail(401, "Log in again");
      if (limited(`all:${me}`, 2400)) throw new Fail(429, "Slow down a little");

      if (parts[1] === "files" && parts.length === 5 && parts[3] === "c") {
        const id = parts[2];
        const i = Number(parts[4]);
        if (req.method === "PUT") return putChunk(() => mine(me, id), id, i, req, res, reply);
        if (req.method === "GET") {
          const f = mine(me, id);
          if (!Number.isInteger(i) || i < 0 || i >= f.chunks) throw new Fail(404, "No such piece");
          return getChunk(fileDir(me, id), i, req, res);
        }
      }
      if (req.method === "GET") {
        if (p === "/cloud/me") return reply(200, myself(me));
        if (p === "/cloud/files") return reply(200, listFiles(me));
        if (p === "/cloud/links") return reply(200, listLinks(me));
        if (p === "/cloud/admin") return reply(200, overview(me));
        if (p === "/cloud/shares") return reply(200, myShares(me));
        if (parts[1] === "shares" && parts.length === 4 && parts[3] === "people") return reply(200, sharePeople(me, parts[2]));
        if (p === "/cloud/short") return reply(200, myShorts(me));
      }
      if (req.method === "POST") {
        const body = await readJson(req);
        if (p === "/cloud/files") return reply(200, newFile(me, body));
        if (parts[1] === "files" && parts.length === 4) {
          if (parts[3] === "done") return reply(200, finishFile(mine(me, parts[2])));
          if (parts[3] === "meta") return reply(200, setMeta(mine(me, parts[2]), body));
          if (parts[3] === "delete") { mine(me, parts[2]); dropFile(parts[2]); return reply(200, { ok: true }); }
        }
        if (p === "/cloud/links") return reply(200, newLink(me, body));
        if (parts[1] === "links" && parts.length === 4 && parts[3] === "delete") {
          const l = has(state.links, parts[2]);
          if (!l || l.owner !== me) throw new Fail(404, "No such link");
          delete state.links[parts[2]];
          changed();
          return reply(200, { ok: true });
        }
        if (p === "/cloud/account/delete") {
          if (me === adminId() && Object.keys(state.accounts).length > 1) throw new Fail(403, "Delete everyone else's accounts first");
          dropAccount(me);
          if (me === state.admin) delete state.admin;
          flush();
          return reply(200, { ok: true });
        }
        if (p === "/cloud/admin/invite") return reply(200, makeInvite(me, body));
        if (p === "/cloud/admin/invite/cancel") return reply(200, cancelInvite(me, body));
        if (p === "/cloud/admin/quota") return reply(200, setQuota(me, body));
        if (p === "/cloud/admin/delete") return reply(200, adminDelete(me, body));
        if (p === "/cloud/admin/links") return reply(200, adminLinks(me, body));
        if (p === "/cloud/admin/shares") return reply(200, adminShares(me, body));
        if (p === "/cloud/admin/text") {
          needAdmin(me);
          if (typeof body.notice !== "string" || typeof body.desc !== "string") throw new Fail(400, "Bad request");
          opts.setServerText?.(body.notice.slice(0, 280), body.desc.slice(0, 2000));
          return reply(200, { ok: true });
        }
        if (p === "/cloud/admin/broadcast") {
          needAdmin(me);
          const text = typeof body.text === "string" ? body.text.trim() : "";
          if (!text || text.length > 4000) throw new Fail(400, "Write a message (up to 4000 characters)");
          if (limited(`bc:${me}`, 5, 3600_000)) throw new Fail(429, "Up to 5 of these an hour");
          return reply(200, { sent: opts.broadcast?.(text) ?? 0 });
        }
        if (p === "/cloud/admin/pushupdate") {
          needAdmin(me);
          if (limited(`pu:${me}`, 3, 3600_000)) throw new Fail(429, "Up to 3 of these an hour");
          return reply(200, { sent: opts.pushUpdate?.() ?? 0 });
        }
        if (p === "/cloud/admin/mail") {
          needAdmin(me);
          const a = has(state.accounts, canonId(str(body.id, 40)));
          if (!a) throw new Fail(404, "No such account");
          a.mailOff = body.off === true;
          changed();
          return reply(200, { ok: true });
        }
        if (p === "/cloud/admin/shield") {
          needAdmin(me);
          const a = has(state.accounts, canonId(str(body.id, 40)));
          if (!a) throw new Fail(404, "No such account");
          a.shieldOff = body.off === true;
          changed();
          return reply(200, { ok: true });
        }
        if (p === "/cloud/admin/chatlinks") { needAdmin(me); opts.setChatLinksOff?.(body.off === true); return reply(200, { ok: true }); }
        if (p === "/cloud/shares") return reply(200, newShare(me, body));
        if (parts[1] === "shares" && parts.length === 4) {
          const sid = parts[2];
          if (parts[3] === "invite") return reply(200, shareInvite(me, sid, body));
          if (parts[3] === "meta") {
            const x = ownShare(me, sid);
            const meta = str(body.meta, MAX_LMETA);
            if (!meta) throw new Fail(400, "Bad request");
            x.meta = meta;
            changed();
            return reply(200, { ok: true });
          }
          if (parts[3] === "remove") {
            const x = ownShare(me, sid);
            delete x.members[str(body.member, 40)];
            changed();
            return reply(200, { ok: true });
          }
          if (parts[3] === "uninvite") {
            const x = ownShare(me, sid);
            delete x.invites[str(body.invite, 20)];
            changed();
            return reply(200, { ok: true });
          }
          if (parts[3] === "delete") {
            ownShare(me, sid);
            dropShare(sid);
            return reply(200, { ok: true });
          }
        }
        if (p === "/cloud/short") return reply(200, newShort(me, body));
        if (parts[1] === "short" && parts.length === 4 && parts[3] === "delete") {
          const x = has(shorts(), parts[2]);
          if (!x || x.owner !== me) throw new Fail(404, "No such link");
          delete shorts()[parts[2]];
          changed();
          return reply(200, { ok: true });
        }
      }
      throw new Fail(404, "Not found");
    };
    run().catch((err) => {
      // Nothing is written down about it, not even the error.
      req.resume();
      if (err instanceof Fail) return reply(err.status, { error: err.message });
      reply(500, { error: "The server had a problem" });
    });
    return true;
  }

  const flushTimer = setInterval(flush, 3_000);
  const purgeTimer = setInterval(() => { load(); purge(); }, 3600_000);
  flushTimer.unref();
  purgeTimer.unref();
  load();
  purge();

  return {
    handle,
    flush,
    purge,
    /** For PeerX Mail: who a request is signed in as, and the account's state. */
    who(req: IncomingMessage) { load(); return loaded && online() ? who(req) : null; },
    online() { load(); return loaded && online(); },
    isAdmin: (id: string) => id === adminId(),
    /** For a computer signed in through the phone: requests run as this account. */
    tokenFor: (id: string) => token(id),
    mailOk(id: string) { load(); const a = has(state.accounts, id); return !!a && !a.mailOff; },
    shieldOk(id: string) { load(); const a = has(state.accounts, id); return !!a && !a.shieldOff; },
    exists(id: string) { load(); return !!has(state.accounts, id); },
    /** For Cloud records: adds (or frees) storage, refusing what won't fit. */
    charge(id: string, delta: number) {
      load();
      const a = has(state.accounts, id);
      if (!a) throw new Fail(401, "Log in again");
      if (delta > 0 && a.used + delta > a.quota) throw new Fail(403, "Not enough Cloud Storage left");
      a.used = Math.max(0, a.used + delta);
      changed();
    },
    close() { clearInterval(flushTimer); clearInterval(purgeTimer); flush(); },
  };
}

export const cloudEnabled = (process.env.CLOUD ?? "on").toLowerCase() !== "off";
