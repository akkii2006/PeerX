// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, PeerX Mail
//
// Email at @peerx.win for PeerX Cloud accounts. The Cloud key is the only
// password; nothing here touches PeerX IDs, contacts or push tokens.
//
// Receiving: Cloudflare Email Routing hands each email to a small Worker,
// which posts it here (through the tunnel) with a shared secret. An email for
// a mail address is sealed to that account's mail key the moment it arrives,
// held only until the account's device takes it (at most 30 days), then
// deleted. Forwarding addresses pass mail straight on and keep nothing.
//
// Sending: phones seal mail between @peerx.win addresses themselves (end to
// end; it never leaves this server). Mail to anyone else is signed (DKIM) and
// delivered straight to their mail server over IPv4. A copy is kept only
// while a server is retrying, at most 2 days, sealed with this server's key.
//
// Nothing is logged about who wrote to whom. The one thing kept about other
// people is opt-in: "Replies stay private" on a forwarding alias keeps each
// sender's address (sealed) until the owner deletes them.
// ─────────────────────────────────────────────────────────────────────────────

import { createCipheriv, createDecipheriv, createHash, createHmac, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync, randomBytes, timingSafeEqual } from "crypto";
import { promises as dnsp } from "dns";
import fs from "fs";
import https from "https";
import path from "path";
import { IncomingMessage, ServerResponse } from "http";
import nodemailer from "nodemailer";

const DAY = 86400_000;
const MAX_RAW = 26 * 1024 * 1024;
const WAIT_MS = 30 * DAY;
const RETRY_MS = 2 * DAY;
const MAX_ALIASES = 5000;
const MAX_DESTS = 50;
const NAME_RE = /^[a-z0-9](?:[a-z0-9._-]{0,30}[a-z0-9])?$/;
const SID_RE = /^[A-Za-z0-9_-]{16,40}$/;
const ID_RE = /^[A-Za-z0-9_-]{16,32}$/;
const EMAIL_RE = /^[^\s@<>()",;:\\[\]]{1,64}@[A-Za-z0-9.-]{1,253}\.[A-Za-z]{2,}$/;

/** Names nobody can take (besides retired ones and the admin's own list). */
export const BUILT_IN_RESERVED = [
  "admin", "administrator", "postmaster", "abuse", "support", "noreply", "no-reply", "root", "security", "hostmaster",
  "webmaster", "mailer-daemon", "bounces", "bounce", "peerx", "help", "contact", "team", "staff", "system", "server",
  "relay", "cloud", "chat", "public", "www", "api", "info", "mail", "billing", "legal", "privacy", "news", "official",
];

/** An address's picture: a small photo (JPEG/PNG, base64) or a gradient style and seed. */
type Picture = { k: "photo"; d: string; at: number } | { k: "grad"; s: number; n: number; at: number };
type Address = { owner: string; kind: "mail" | "forward"; at: number; dest?: string; pic?: Picture };
type Alias = { owner: string; parent: string; at: number; on: boolean; dest?: string; private?: boolean };
type Dest = { confirmed: boolean; token?: string; at: number };
type MailAccount = { pub: string; topic: string; mode: "device" | "cloud"; active?: string; sessions: string[]; move?: { from: string; to: string; at: number; have: string[] } };
type Waiting = { id: string; at: number; size: number };
type Reverse = { owner: string; alias: string; s: string; at: number };
type Outgoing = { id: string; owner: string; from: string; to: string[]; tries: number; next: number; until: number; notify: boolean };
type State = {
  accounts: Record<string, MailAccount>;
  addresses: Record<string, Address>;
  aliases: Record<string, Alias>;
  dests: Record<string, Record<string, Dest>>;
  waiting: Record<string, Waiting[]>;
  reverse: Record<string, Reverse>;
  revIndex: Record<string, string>;
  outbox: Outgoing[];
  retired: string[];
  reserved: string[];
};

class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}

const has = <T>(o: Record<string, T>, k: string): T | undefined => (Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined);
const str = (v: unknown, max: number) => (typeof v === "string" && v.length <= max ? v : "");

// ── Sealing to a mail key ───────────────────────────────────────────────────
//
//   sealed = ephemeral X25519 public (32) | nonce (12) | ciphertext | tag (16)
//   key    = HKDF-SHA256(X25519(ephemeral, recipient), salt = eph | recipient,
//            info "peerx-mail", 32 bytes); AES-256-GCM.
// The phone does the same (lib/core/mail/mail_crypto.dart).

function x25519Key(raw: Buffer) {
  return createPublicKey({ key: { kty: "OKP", crv: "X25519", x: raw.toString("base64url") }, format: "jwk" });
}

export function sealTo(pubB64: string, plain: Buffer): Buffer {
  const recipient = Buffer.from(pubB64, "base64");
  if (recipient.length !== 32) throw new Error("bad key");
  const { publicKey, privateKey } = generateKeyPairSync("x25519");
  const eph = Buffer.from((publicKey.export({ format: "jwk" }) as { x: string }).x, "base64url");
  const shared = diffieHellman({ privateKey, publicKey: x25519Key(recipient) });
  const key = Buffer.from(hkdfSync("sha256", shared, Buffer.concat([eph, recipient]), Buffer.from("peerx-mail"), 32));
  const nonce = randomBytes(12);
  const c = createCipheriv("aes-256-gcm", key, nonce);
  const ct = Buffer.concat([c.update(plain), c.final()]);
  return Buffer.concat([eph, nonce, ct, c.getAuthTag()]);
}

/** What goes inside a sealed mail: a short JSON header, then the email. */
export function packMail(head: Record<string, unknown>, raw: Buffer): Buffer {
  const h = Buffer.from(JSON.stringify(head), "utf8");
  const len = Buffer.alloc(4);
  len.writeUInt32BE(h.length);
  return Buffer.concat([len, h, raw]);
}

// ── Reading just enough of an email ────────────────────────────────────────

/** Splits an email into its header lines (unfolded) and body. */
export function splitMail(raw: Buffer): { headers: { name: string; value: string; raw: string }[]; body: Buffer; eol: string } {
  let cut = raw.indexOf("\r\n\r\n");
  let eol = "\r\n";
  let gap = 4;
  if (cut < 0) {
    cut = raw.indexOf("\n\n");
    eol = "\n";
    gap = 2;
  }
  if (cut < 0) return { headers: [], body: raw, eol: "\r\n" };
  const headText = raw.subarray(0, cut).toString("latin1");
  const lines = headText.split(/\r?\n/);
  const headers: { name: string; value: string; raw: string }[] = [];
  for (const line of lines) {
    if (/^[ \t]/.test(line) && headers.length) {
      const last = headers[headers.length - 1];
      last.raw += eol + line;
      last.value += " " + line.trim();
      continue;
    }
    const i = line.indexOf(":");
    if (i <= 0) continue;
    headers.push({ name: line.slice(0, i).trim(), value: line.slice(i + 1).trim(), raw: line });
  }
  return { headers, body: raw.subarray(cut + gap), eol };
}

export const header = (hs: { name: string; value: string }[], name: string) => hs.find((h) => h.name.toLowerCase() === name.toLowerCase())?.value ?? "";

/** Decodes =?charset?B/Q?...?= words in a header. */
export function decodeWords(v: string): string {
  return v.replace(/=\?([^?]+)\?([bqBQ])\?([^?]*)\?=(\s+(?==\?))?/g, (_m, cs: string, enc: string, text: string) => {
    try {
      const bytes = enc.toUpperCase() === "B"
        ? Buffer.from(text, "base64")
        : Buffer.from(text.replace(/_/g, " ").replace(/=([0-9A-Fa-f]{2})/g, (_x, h) => String.fromCharCode(parseInt(h, 16))), "latin1");
      return new TextDecoder(cs.toLowerCase() === "utf8" ? "utf-8" : cs.toLowerCase()).decode(bytes);
    } catch {
      return text;
    }
  });
}

/** The address part of a From/To value. */
export function addrOf(v: string): string {
  const m = v.match(/<([^>]+)>/);
  return (m ? m[1] : v).trim().replace(/^"|"$/g, "").toLowerCase();
}

/** The name part of a From value, if any. */
export function nameOf(v: string): string {
  const m = v.match(/^\s*"?([^"<]*?)"?\s*</);
  return m ? decodeWords(m[1]).trim() : "";
}

/** Whether Cloudflare found the email signed by (or sent from) [domain]'s own servers. */
export function authenticFor(hs: { name: string; value: string }[], domain: string): boolean {
  const d = domain.toLowerCase();
  for (const h of hs) {
    const n = h.name.toLowerCase();
    if (n !== "arc-authentication-results" && n !== "authentication-results") continue;
    const v = h.value.toLowerCase();
    if (/\bdmarc=pass\b/.test(v) && (v.includes(`header.from=${d}`) || !v.includes("header.from="))) return true;
    const dk = v.match(/\bdkim=pass\b[^;]*header\.(?:d|i)=@?([a-z0-9.-]+)/);
    if (dk && (dk[1] === d || d.endsWith("." + dk[1]) || dk[1].endsWith("." + d))) return true;
  }
  return false;
}

/** Signature, routing and tracing headers that must not survive a rewrite. */
const DROP_ON_REWRITE = /^(dkim-signature|arc-.*|authentication-results|received.*|return-path|x-google.*|x-gm-.*|x-received|delivered-to|sender|reply-to|x-forwarded-.*|x-originating-ip|x-mailer|cc|bcc|x-peerx-.*)$/i;

export type DeliverResult = { ok: true } | { ok: false; permanent: boolean; error: string };

export type MailOptions = {
  root: string;
  domain?: string;
  who: (req: IncomingMessage) => string | null;
  isAdmin: (id: string) => boolean;
  /** The Cloud account exists and its Mail isn't switched off. */
  accountOk: (id: string) => boolean;
  online: () => boolean;
  inSecret?: string;
  dkimKey?: string;
  dkimSelector?: string;
  /** A push on a Mail account's own channel. */
  push?: (topic: string, data: Record<string, string>, alert: boolean) => void;
  /** Hands an email to another mail server (tests use their own). */
  deliver?: (from: string, to: string[], raw: Buffer) => Promise<DeliverResult>;
  now?: () => number;
  /** Where confirmation links point (https://cloud.peerx.win). */
  confirmBase?: string;
  dnsToken?: string;
  publicIp?: () => Promise<string | null>;
  /** Tests: where a domain's mail goes, instead of DNS. */
  mxFor?: (domain: string) => Promise<{ host: string; ip: string; port: number }[]>;
};

export function createMail(opts: MailOptions) {
  const root = opts.root;
  const domain = (opts.domain ?? "peerx.win").toLowerCase();
  const STATE = path.join(root, "mail.json");
  const BLOBS = path.join(root, "blobs");
  const OUT = path.join(root, "out");
  const now = opts.now ?? Date.now;
  let state: State = { accounts: {}, addresses: {}, aliases: {}, dests: {}, waiting: {}, reverse: {}, revIndex: {}, outbox: [], retired: [], reserved: [] };
  let loaded = false;
  let dirty = false;
  let serverKey: Buffer = randomBytes(32);

  function load(): boolean {
    if (loaded) return true;
    if (!opts.online()) return false;
    fs.mkdirSync(BLOBS, { recursive: true, mode: 0o700 });
    fs.mkdirSync(OUT, { recursive: true, mode: 0o700 });
    try {
      state = { ...state, ...JSON.parse(fs.readFileSync(STATE, "utf8")) };
    } catch (err: any) {
      if (err?.code !== "ENOENT") throw new Error(`Mail data is unreadable: ${STATE}`);
    }
    const keyFile = path.join(root, "server.key");
    try {
      serverKey = fs.readFileSync(keyFile);
      if (serverKey.length !== 32) throw new Error("bad");
    } catch {
      serverKey = randomBytes(32);
      fs.writeFileSync(keyFile, serverKey, { mode: 0o600 });
    }
    loaded = true;
    return true;
  }

  function flush(): void {
    if (!dirty || !loaded || !opts.online()) return;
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

  // Sealed with this server's own key: the outbox and private-reply senders.
  function lock(plain: Buffer): Buffer {
    const n = randomBytes(12);
    const c = createCipheriv("aes-256-gcm", serverKey, n);
    return Buffer.concat([n, c.update(plain), c.final(), c.getAuthTag()]);
  }
  function unlock(blob: Buffer): Buffer {
    const d = createDecipheriv("aes-256-gcm", serverKey, blob.subarray(0, 12));
    d.setAuthTag(blob.subarray(blob.length - 16));
    return Buffer.concat([d.update(blob.subarray(12, blob.length - 16)), d.final()]);
  }

  // ── Names ────────────────────────────────────────────────────────────────

  const reservedSet = () => new Set([...BUILT_IN_RESERVED, ...state.reserved, ...state.retired]);

  function nameProblem(name: string): string | null {
    if (!NAME_RE.test(name) || name.includes("..") || name.length < 2) return "Use 2 to 32 letters, numbers, dots, dashes or underscores";
    if (name.startsWith("r-") || name.startsWith("srs")) return "That name isn't available";
    if (reservedSet().has(name)) return "That name isn't available";
    if (has(state.addresses, name) || has(state.aliases, name)) return "That name is taken";
    return null;
  }

  const retire = (name: string) => { if (!state.retired.includes(name)) state.retired.push(name); };

  function randomName(): string {
    const abc = "abcdefghjkmnpqrstuvwxyz23456789";
    for (;;) {
      const b = randomBytes(8);
      let s = abc[b[0] % 23];
      for (let i = 1; i < 8; i++) s += abc[b[i] % abc.length];
      if (!nameProblem(s)) return s;
    }
  }

  /** Which address or alias [local] is, and whose. */
  function lookup(local: string): { owner: string; kind: "mail" | "forward"; address: string; alias?: Alias; name: string } | null {
    const a = has(state.addresses, local);
    if (a) return { owner: a.owner, kind: a.kind, address: local, name: local };
    const al = has(state.aliases, local);
    if (al) {
      const p = has(state.addresses, al.parent);
      if (!p) return null;
      return { owner: al.owner, kind: p.kind, address: al.parent, alias: al, name: local };
    }
    return null;
  }

  const forwardingOf = (owner: string) => Object.entries(state.addresses).find(([, a]) => a.owner === owner && a.kind === "forward");

  // ── Accounts ─────────────────────────────────────────────────────────────

  function acct(me: string): MailAccount {
    if (!opts.accountOk(me)) throw new Fail(403, "Mail is off for this account");
    const a = has(state.accounts, me);
    if (!a) throw new Fail(409, "Set up Mail first");
    return a;
  }

  function setup(me: string, body: any) {
    if (!opts.accountOk(me)) throw new Fail(403, "Mail is off for this account");
    const pub = str(body.pub, 64);
    if (Buffer.from(pub, "base64").length !== 32) throw new Fail(400, "Bad request");
    const a = has(state.accounts, me);
    if (a) {
      a.pub = pub;
    } else {
      state.accounts[me] = { pub, topic: `pxm-${randomBytes(16).toString("base64url")}`, mode: "device", sessions: [] };
    }
    changed();
    flush();
    return mine(me);
  }

  function mine(me: string) {
    const a = acct(me);
    const addresses = Object.entries(state.addresses).filter(([, x]) => x.owner === me).map(([name, x]) => ({ name, kind: x.kind, at: x.at, dest: x.dest ?? "", pic: picSummary(x.pic) }));
    const aliases = Object.entries(state.aliases).filter(([, x]) => x.owner === me).map(([name, x]) => ({
      name, parent: x.parent, at: x.at, on: x.on, dest: x.dest ?? "", private: !!x.private,
      saved: Object.values(state.reverse).filter((r) => r.owner === me && r.alias === name).length,
    }));
    const dests = Object.entries(state.dests[me] ?? {}).map(([email, d]) => ({ email, confirmed: d.confirmed }));
    return { domain, topic: a.topic, mode: a.mode, active: a.active ?? "", addresses, aliases, dests, waiting: (state.waiting[me] ?? []).length, max: 0 }; // 0: no limit
  }

  // ── Pictures ─────────────────────────────────────────────────────────────
  //
  // Public on purpose (anyone with PeerX Mail who gets an email from the
  // address can see it), and only what the owner chose. Removing it removes it.

  const MAX_PHOTO = 48 * 1024;
  function picSummary(p?: Picture) {
    if (!p) return null;
    return p.k === "grad" ? { k: "grad", s: p.s, n: p.n, at: p.at } : { k: "photo", at: p.at };
  }
  function setPicture(me: string, body: any) {
    acct(me);
    const name = str(body.name, 64).toLowerCase();
    const a = has(state.addresses, name);
    if (!a || a.owner !== me || a.kind !== "mail") throw new Fail(404, "No such address");
    const kind = body.kind;
    if (kind === "none") delete a.pic;
    else if (kind === "grad") {
      const s = Number(body.style), n = Number(body.seed);
      if (!Number.isInteger(s) || s < 0 || s > 15 || !Number.isInteger(n) || n < 0 || n > 0x7fffffff) throw new Fail(400, "Bad request");
      a.pic = { k: "grad", s, n, at: now() };
    } else if (kind === "photo") {
      const d = str(body.data, MAX_PHOTO * 2);
      let raw: Buffer;
      try { raw = Buffer.from(d, "base64"); } catch { throw new Fail(400, "Bad request"); }
      const jpeg = raw.length > 3 && raw[0] === 0xff && raw[1] === 0xd8;
      const png = raw.length > 8 && raw.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]));
      if (!raw.length || raw.length > MAX_PHOTO || (!jpeg && !png)) throw new Fail(400, "That picture won't work");
      a.pic = { k: "photo", d: raw.toString("base64"), at: now() };
    } else throw new Fail(400, "Bad request");
    changed();
    flush();
    return mine(me);
  }
  /** The picture for an address (an alias shows its address's). */
  function pictureOf(addr: string) {
    const a = addr.toLowerCase().trim();
    if (!a.endsWith("@" + domain)) return { k: "none" };
    const hit = lookup(a.slice(0, -1 - domain.length));
    if (!hit || hit.kind !== "mail" || (hit.alias && !hit.alias.on) || !opts.accountOk(hit.owner)) return { k: "none" };
    const p = has(state.addresses, hit.address)?.pic;
    if (!p) return { k: "none" };
    return p.k === "grad" ? { k: "grad", s: p.s, n: p.n, at: p.at } : { k: "photo", d: p.d, at: p.at };
  }

  function check(body: any) {
    const name = str(body.name, 64).toLowerCase().trim();
    const problem = nameProblem(name);
    return { free: !problem, why: problem ?? "" };
  }

  function newAddress(me: string, body: any) {
    acct(me);
    const name = str(body.name, 64).toLowerCase().trim();
    const kind = body.kind === "forward" ? "forward" : "mail";
    const problem = nameProblem(name);
    if (problem) throw new Fail(409, problem);
    const own = Object.values(state.addresses).filter((x) => x.owner === me);
    if (kind === "forward" && own.some((x) => x.kind === "forward")) throw new Fail(403, "You already have a forwarding address");
    let dest: string | undefined;
    if (kind === "forward") {
      dest = str(body.dest, 254).toLowerCase().trim();
      if (dest && !EMAIL_RE.test(dest)) throw new Fail(400, "That email doesn't look right");
      if (dest && dest.endsWith("@" + domain)) throw new Fail(400, "Forward to an address outside PeerX");
      if (dest) askConfirm(me, dest);
    }
    state.addresses[name] = { owner: me, kind, at: now(), ...(dest ? { dest } : {}) };
    changed();
    flush();
    return mine(me);
  }

  function renameAddress(me: string, body: any) {
    acct(me);
    const from = str(body.from, 64).toLowerCase();
    const to = str(body.to, 64).toLowerCase().trim();
    const a = has(state.addresses, from);
    if (!a || a.owner !== me) throw new Fail(404, "No such address");
    const problem = nameProblem(to);
    if (problem) throw new Fail(409, problem);
    state.addresses[to] = a;
    delete state.addresses[from];
    for (const al of Object.values(state.aliases)) if (al.parent === from) al.parent = to;
    if (body.release === true) {
      // Let go: anyone can take the old name now.
      state.retired = state.retired.filter((n) => n !== from);
    } else {
      // The old name keeps working as an alias until it's switched off.
      state.aliases[from] = { owner: me, parent: to, at: now(), on: true };
    }
    changed();
    flush();
    return mine(me);
  }

  function deleteAddress(me: string, body: any) {
    acct(me);
    const name = str(body.name, 64).toLowerCase();
    const a = has(state.addresses, name);
    if (!a || a.owner !== me) throw new Fail(404, "No such address");
    const release = body.release === true;
    for (const [n, al] of Object.entries(state.aliases)) {
      if (al.parent === name) { dropReverse(me, n); delete state.aliases[n]; if (!release) retire(n); }
    }
    delete state.addresses[name];
    // Kept reserved unless the owner chose to let the name go.
    if (!release) retire(name);
    changed();
    flush();
    return mine(me);
  }

  function newAlias(me: string, body: any) {
    acct(me);
    const parent = str(body.parent, 64).toLowerCase();
    const p = has(state.addresses, parent);
    if (!p || p.owner !== me) throw new Fail(404, "No such address");
    if (Object.values(state.aliases).filter((x) => x.owner === me).length >= MAX_ALIASES) throw new Fail(403, "Too many aliases");
    let name = str(body.name, 64).toLowerCase().trim();
    if (!name) name = randomName();
    const problem = nameProblem(name);
    if (problem) throw new Fail(409, problem);
    const dest = str(body.dest, 254).toLowerCase().trim();
    if (dest) {
      if (p.kind !== "forward") throw new Fail(400, "Only forwarding aliases forward");
      if (!EMAIL_RE.test(dest) || dest.endsWith("@" + domain)) throw new Fail(400, "That email doesn't look right");
      askConfirm(me, dest);
    }
    state.aliases[name] = { owner: me, parent, at: now(), on: true, ...(dest ? { dest } : {}) };
    changed();
    flush();
    return { ...mine(me), created: name };
  }

  function updateAlias(me: string, body: any) {
    acct(me);
    const name = str(body.name, 64).toLowerCase();
    const al = has(state.aliases, name);
    if (!al || al.owner !== me) throw new Fail(404, "No such alias");
    if (typeof body.on === "boolean") al.on = body.on;
    const parent = has(state.addresses, al.parent);
    if (typeof body.dest === "string") {
      const dest = body.dest.toLowerCase().trim();
      if (dest) {
        if (parent?.kind !== "forward") throw new Fail(400, "Only forwarding aliases forward");
        if (!EMAIL_RE.test(dest) || dest.endsWith("@" + domain)) throw new Fail(400, "That email doesn't look right");
        askConfirm(me, dest);
        al.dest = dest;
      } else {
        delete al.dest;
      }
    }
    if (typeof body.private === "boolean") {
      if (parent?.kind !== "forward") throw new Fail(400, "Only forwarding aliases forward");
      al.private = body.private;
      // Off: the senders kept for it go at once.
      if (!body.private) dropReverse(me, name);
    }
    changed();
    flush();
    return mine(me);
  }

  function setForwardDest(me: string, body: any) {
    acct(me);
    const f = forwardingOf(me);
    if (!f) throw new Fail(404, "No forwarding address");
    const dest = str(body.dest, 254).toLowerCase().trim();
    if (!EMAIL_RE.test(dest) || dest.endsWith("@" + domain)) throw new Fail(400, "That email doesn't look right");
    askConfirm(me, dest);
    f[1].dest = dest;
    changed();
    flush();
    return mine(me);
  }

  function deleteAlias(me: string, body: any) {
    acct(me);
    const name = str(body.name, 64).toLowerCase();
    const al = has(state.aliases, name);
    if (!al || al.owner !== me) throw new Fail(404, "No such alias");
    dropReverse(me, name);
    delete state.aliases[name];
    if (body.release !== true) retire(name);
    changed();
    flush();
    return mine(me);
  }

  function dropReverse(me: string, alias: string): void {
    for (const [rid, r] of Object.entries(state.reverse)) {
      if (r.owner === me && r.alias === alias) delete state.reverse[rid];
    }
    for (const [h, rid] of Object.entries(state.revIndex)) if (!has(state.reverse, rid)) delete state.revIndex[h];
    changed();
  }

  function forgetSenders(me: string, body: any) {
    acct(me);
    const name = str(body.name, 64).toLowerCase();
    const al = has(state.aliases, name);
    if (!al || al.owner !== me) throw new Fail(404, "No such alias");
    dropReverse(me, name);
    flush();
    return mine(me);
  }

  // ── Destinations ─────────────────────────────────────────────────────────

  function askConfirm(me: string, email: string): void {
    const mineD = (state.dests[me] ??= {});
    const d = has(mineD, email);
    if (d?.confirmed) return;
    if (!d && Object.keys(mineD).length >= MAX_DESTS) throw new Fail(403, "Too many destinations");
    const token = randomBytes(18).toString("base64url");
    mineD[email] = { confirmed: false, token, at: now() };
    changed();
    const link = `${opts.confirmBase ?? "https://cloud." + domain}/mail/confirm/${token}`;
    const raw = buildSimple(`PeerX Mail <noreply@${domain}>`, email, "Confirm forwarding", `Someone wants to forward email from a PeerX Mail address to ${email}.\r\n\r\nTo allow it, open:\r\n${link}\r\n\r\nIf this wasn't you, ignore this email and nothing will be forwarded.\r\n`);
    queueOut(me, `bounces@${domain}`, [email], raw, false);
  }

  function addDest(me: string, body: any) {
    acct(me);
    const email = str(body.email, 254).toLowerCase().trim();
    if (!EMAIL_RE.test(email) || email.endsWith("@" + domain)) throw new Fail(400, "That email doesn't look right");
    const d = state.dests[me]?.[email];
    if (d && !d.confirmed && body.resend !== true) return mine(me);
    if (d && !d.confirmed) delete state.dests[me][email];
    askConfirm(me, email);
    flush();
    return mine(me);
  }

  function deleteDest(me: string, body: any) {
    acct(me);
    const email = str(body.email, 254).toLowerCase();
    if (state.dests[me]) delete state.dests[me][email];
    changed();
    flush();
    return mine(me);
  }

  function confirmPage(token: string): string {
    for (const ds of Object.values(state.dests)) {
      for (const d of Object.values(ds)) {
        if (d.token && d.token.length === token.length && timingSafeEqual(Buffer.from(d.token), Buffer.from(token))) {
          d.confirmed = true;
          delete d.token;
          changed();
          flush();
          return page("Confirmed", "Forwarding to this address is on.");
        }
      }
    }
    return page("Link not valid", "This link has already been used or doesn't exist.");
  }

  const isConfirmed = (me: string, email: string) => !!state.dests[me]?.[email.toLowerCase()]?.confirmed;

  // ── Devices ──────────────────────────────────────────────────────────────

  function session(me: string, body: any) {
    const a = acct(me);
    const sid = str(body.sid, 40);
    if (!SID_RE.test(sid)) throw new Fail(400, "Bad request");
    if (!a.sessions.includes(sid)) a.sessions = [...a.sessions.slice(-19), sid];
    const previous = a.active && a.active !== sid ? a.active : "";
    if (a.mode === "device") {
      if (a.active !== sid) {
        a.active = sid;
        if (previous) {
          const take = body.take === "move" ? "move" : "fresh";
          if (take === "move") {
            const have = Array.isArray(body.have) ? body.have.filter((x: unknown) => typeof x === "string" && x.length <= 64).slice(0, 200_000) : [];
            a.move = { from: previous, to: sid, at: now(), have };
          } else {
            delete a.move;
          }
          // The old device hears it moved (and, if asked, sends its mail).
          opts.push?.(a.topic, { pxmail: take === "move" ? "move" : "moved", sid: previous }, false);
        }
      }
    } else {
      a.active = sid;
    }
    changed();
    flush();
    return { ...mine(me), previous };
  }

  function sessionState(me: string, sid: string) {
    const a = acct(me);
    const active = a.mode === "cloud" ? a.sessions.includes(sid) : a.active === sid;
    const move = a.move && a.move.from === sid ? { to: a.move.to, have: a.move.have } : null;
    return { active, mode: a.mode, move, current: a.active ?? "" };
  }

  function setMode(me: string, body: any) {
    const a = acct(me);
    const sid = str(body.sid, 40);
    if (!SID_RE.test(sid)) throw new Fail(400, "Bad request");
    a.mode = body.mode === "cloud" ? "cloud" : "device";
    a.active = sid;
    if (!a.sessions.includes(sid)) a.sessions.push(sid);
    if (a.mode === "device") a.sessions = [sid];
    changed();
    flush();
    return mine(me);
  }

  function canFetch(me: string, sid: string): MailAccount {
    const a = acct(me);
    const ok = a.mode === "cloud" ? a.sessions.includes(sid) : a.active === sid;
    if (!ok) throw new Fail(409, "Mail is active on another device");
    return a;
  }

  function moveDone(me: string, body: any) {
    const a = acct(me);
    const sid = str(body.sid, 40);
    if (a.move && a.move.from === sid) delete a.move;
    changed();
    return { ok: true };
  }

  // ── The waiting queue ────────────────────────────────────────────────────

  const blobPath = (me: string, id: string) => path.join(BLOBS, createHash("sha256").update(me).digest("hex").slice(0, 32), id);

  function hold(me: string, sealed: Buffer): string {
    const id = randomBytes(16).toString("base64url");
    const p = blobPath(me, id);
    fs.mkdirSync(path.dirname(p), { recursive: true, mode: 0o700 });
    fs.writeFileSync(p, sealed, { mode: 0o600 });
    (state.waiting[me] ??= []).push({ id, at: now(), size: sealed.length });
    changed();
    return id;
  }

  function listWaiting(me: string, sid: string) {
    canFetch(me, sid);
    return { items: (state.waiting[me] ?? []).map((w) => ({ id: w.id, size: w.size, at: w.at })) };
  }

  function readWaiting(me: string, sid: string, id: string): Buffer {
    canFetch(me, sid);
    if (!ID_RE.test(id) || !(state.waiting[me] ?? []).some((w) => w.id === id)) throw new Fail(404, "Gone");
    return fs.readFileSync(blobPath(me, id));
  }

  function ack(me: string, body: any) {
    canFetch(me, str(body.sid, 40));
    const ids = new Set<string>(Array.isArray(body.ids) ? body.ids.filter((x: unknown) => typeof x === "string") : []);
    const list = state.waiting[me] ?? [];
    state.waiting[me] = list.filter((w) => {
      if (!ids.has(w.id)) return true;
      try { fs.rmSync(blobPath(me, w.id), { force: true }); } catch {}
      return false;
    });
    changed();
    flush();
    return { ok: true, left: state.waiting[me].length };
  }

  /** The old device sends one of its emails, sealed to the account itself. */
  function movePut(me: string, sid: string, blob: Buffer) {
    const a = acct(me);
    if (!a.move || a.move.from !== sid) throw new Fail(409, "Nothing to move");
    if (blob.length < 60) throw new Fail(400, "Bad request");
    hold(me, blob);
    return { ok: true };
  }

  // ── Receiving ────────────────────────────────────────────────────────────

  /** A new email for a mail address: sealed at once, then held. */
  function deliverLocal(owner: string, raw: Buffer, rcpt: string, envFrom: string, kind = "in"): void {
    const a = has(state.accounts, owner);
    if (!a) return;
    const { headers } = splitMail(raw);
    hold(owner, sealTo(a.pub, packMail({ k: kind, to: rcpt, from: envFrom, at: now() }, raw)));
    const fromV = header(headers, "from");
    const preview = `${nameOf(fromV) || addrOf(fromV)}\n${decodeWords(header(headers, "subject")).slice(0, 200)}\n${rcpt}`;
    opts.push?.(a.topic, { pxmail: "new", p: sealTo(a.pub, Buffer.from(preview, "utf8")).toString("base64") }, true);
    flush();
  }

  /** From the Cloudflare Worker. Returns a reason to turn it away, or null. */
  function inbound(envFrom: string, rcptRaw: string, raw: Buffer): string | null {
    const rcpt = rcptRaw.toLowerCase().trim();
    const at = rcpt.lastIndexOf("@");
    if (at < 0 || rcpt.slice(at + 1) !== domain) return "Not handled here";
    let local = rcpt.slice(0, at);
    const plus = local.indexOf("+");
    if (plus > 0) local = local.slice(0, plus);
    if (local === "bounces" || local === "noreply") return null; // delivery reports for things we sent
    const { headers } = splitMail(raw);
    const hops = headers.filter((h) => h.name.toLowerCase() === "x-peerx-forwarded").length;
    if (hops >= 3) return null; // a loop: dropped
    if (local.startsWith("r-")) return privateReply(local.slice(2), headers, raw);
    const hit = lookup(local);
    if (!hit || (hit.alias && !hit.alias.on) || !opts.accountOk(hit.owner) || !has(state.accounts, hit.owner)) return "No such address";
    if (hit.kind === "mail") {
      deliverLocal(hit.owner, raw, rcpt, envFrom);
      return null;
    }
    // Forwarding: straight on, nothing kept.
    const fwd = has(state.addresses, hit.address);
    const dest = hit.alias?.dest || fwd?.dest || "";
    if (!dest || !isConfirmed(hit.owner, dest)) return "This address isn't set up yet";
    const marked = Buffer.concat([Buffer.from(`X-PeerX-Forwarded: 1\r\n`, "latin1"), raw]);
    if (hit.alias?.private) {
      queueOut(hit.owner, `bounces@${domain}`, [dest], privateForward(hit.owner, hit.name, headers, raw), false);
    } else {
      queueOut(hit.owner, `bounces@${domain}`, [dest], marked, false);
    }
    return null;
  }

  /** Forwarded with its sender hidden behind a one-off reply address. */
  function privateForward(owner: string, alias: string, headers: { name: string; value: string; raw: string }[], raw: Buffer): Buffer {
    const fromV = header(headers, "reply-to") || header(headers, "from");
    const sender = addrOf(fromV);
    const shown = nameOf(header(headers, "from")) || sender;
    const h = createHmac("sha256", serverKey).update(`${owner}|${alias}|${sender}`).digest("base64url");
    let rid = has(state.revIndex, h);
    if (!rid || !has(state.reverse, rid)) {
      rid = randomBytes(9).toString("base64url").toLowerCase().replace(/[^a-z0-9]/g, "x");
      state.reverse[rid] = { owner, alias, s: lock(Buffer.from(sender, "utf8")).toString("base64"), at: now() };
      state.revIndex[h] = rid;
      changed();
    }
    const { body, eol } = splitMail(raw);
    const kept = headers.filter((x) => !DROP_ON_REWRITE.test(x.name) && x.name.toLowerCase() !== "from");
    const label = `${shown} via ${alias}@${domain}`.replace(/["\\\r\n]/g, "");
    const head = [`From: "${label}" <r-${rid}@${domain}>`, "X-PeerX-Forwarded: 1", ...kept.map((x) => x.raw)].join(eol);
    return Buffer.concat([Buffer.from(head + eol + eol, "latin1"), body]);
  }

  /** A reply from the owner's own inbox to a private forward: sent on from the alias. */
  function privateReply(rid: string, headers: { name: string; value: string; raw: string }[], raw: Buffer): string | null {
    const r = has(state.reverse, rid);
    if (!r) return "No such address";
    const al = has(state.aliases, r.alias);
    if (!al || !al.on || !al.private || al.owner !== r.owner || !opts.accountOk(r.owner)) return "No such address";
    const from = addrOf(header(headers, "from"));
    const fromDomain = from.slice(from.lastIndexOf("@") + 1);
    // Only the owner's own confirmed inbox, and only if it really sent it.
    if (!isConfirmed(r.owner, from) || !authenticFor(headers, fromDomain)) return "Not allowed";
    let sender: string;
    try { sender = unlock(Buffer.from(r.s, "base64")).toString("utf8"); } catch { return "No such address"; }
    const aliasAddr = `${r.alias}@${domain}`;
    const { body, eol } = splitMail(raw);
    const kept = headers.filter((x) => !DROP_ON_REWRITE.test(x.name) && !/^(from|to)$/i.test(x.name));
    const head = [`From: ${aliasAddr}`, `To: ${sender}`, ...kept.map((x) => x.raw)].join(eol);
    queueOut(r.owner, aliasAddr, [sender], Buffer.concat([Buffer.from(head + eol + eol, "latin1"), body]), true);
    return null;
  }

  // ── Sending ──────────────────────────────────────────────────────────────

  /** What a phone sends: [u32 header length][header JSON][parts...]. */
  function send(me: string, sid: string, frame: Buffer) {
    const a = canFetch(me, sid);
    if (frame.length < 4) throw new Fail(400, "Bad request");
    const hl = frame.readUInt32BE(0);
    if (hl > 64 * 1024 || 4 + hl > frame.length) throw new Fail(400, "Bad request");
    let head: any;
    try { head = JSON.parse(frame.subarray(4, 4 + hl).toString("utf8")); } catch { throw new Fail(400, "Bad request"); }
    const from = str(head.from, 128).toLowerCase();
    const local = from.endsWith("@" + domain) ? from.slice(0, -1 - domain.length) : "";
    const hit = lookup(local);
    if (!hit || hit.owner !== me || hit.kind !== "mail" || (hit.alias && !hit.alias.on)) throw new Fail(403, "You can't send from that address");
    let off = 4 + hl;
    const parts: any[] = Array.isArray(head.parts) ? head.parts.slice(0, 200) : [];
    const take = (len: number) => {
      if (!Number.isSafeInteger(len) || len < 0 || off + len > frame.length) throw new Fail(400, "Bad request");
      const b = frame.subarray(off, off + len);
      off += len;
      return b;
    };
    let sentTo = 0;
    for (const p of parts) {
      if (p.kind === "e2e") {
        // Sealed by the phone for a @peerx.win mail address: never opened here.
        const to = str(p.to, 128).toLowerCase();
        const blob = take(p.len);
        const pv = typeof p.preview === "string" ? p.preview.slice(0, 4096) : "";
        const tl = to.endsWith("@" + domain) ? lookup(to.slice(0, -1 - domain.length)) : null;
        if (!tl || tl.kind !== "mail" || (tl.alias && !tl.alias.on) || !opts.accountOk(tl.owner)) continue;
        const ta = has(state.accounts, tl.owner);
        if (!ta) continue;
        hold(tl.owner, blob);
        opts.push?.(ta.topic, { pxmail: "new", ...(pv ? { p: pv } : {}) }, true);
        sentTo++;
      } else if (p.kind === "raw") {
        const raw = Buffer.from(take(p.len));
        if (raw.length > MAX_RAW) throw new Fail(413, "Up to 25 MB");
        const { headers } = splitMail(raw);
        if (addrOf(header(headers, "from")) !== from) throw new Fail(400, "Bad request");
        const rcpts: string[] = (Array.isArray(p.to) ? p.to : []).map((x: unknown) => str(x, 254).toLowerCase().trim()).filter((x: string) => EMAIL_RE.test(x));
        if (!rcpts.length || rcpts.length > 100) throw new Fail(400, "Add someone to send to");
        const outside = rcpts.filter((x) => !x.endsWith("@" + domain));
        for (const x of rcpts.filter((y) => y.endsWith("@" + domain))) {
          // To a PeerX address the phone couldn't seal for (forwarding): handled here.
          const why = inbound(from, x, raw);
          if (!why) sentTo++;
        }
        if (outside.length) {
          queueOut(me, from, outside, raw, true);
          sentTo += outside.length;
        }
      }
    }
    flush();
    if (!sentTo) throw new Fail(400, "Nobody to send to");
    void a;
    return { ok: true };
  }

  function queueOut(owner: string, from: string, to: string[], raw: Buffer, notify: boolean): void {
    const byDomain = new Map<string, string[]>();
    for (const t of to) {
      const d = t.slice(t.lastIndexOf("@") + 1);
      byDomain.set(d, [...(byDomain.get(d) ?? []), t]);
    }
    const sealed = lock(raw);
    for (const list of byDomain.values()) {
      const id = randomBytes(12).toString("base64url");
      fs.writeFileSync(path.join(OUT, id), sealed, { mode: 0o600 });
      state.outbox.push({ id, owner, from, to: list, tries: 0, next: now(), until: now() + RETRY_MS, notify });
    }
    changed();
    setTimeout(() => void pump(), 0);
  }

  let pumping = false;
  async function pump(): Promise<void> {
    if (pumping || !loaded) return;
    pumping = true;
    try {
      const due = state.outbox.filter((o) => o.next <= now());
      for (const o of due) {
        let raw: Buffer;
        try { raw = unlock(fs.readFileSync(path.join(OUT, o.id))); } catch { finishOut(o); continue; }
        const r = await (opts.deliver ?? deliverSmtp)(o.from, o.to, raw);
        // Only whether it worked and the other server's answer: never who or what.
        if (r.ok) { finishOut(o); continue; }
        o.tries++;
        if (r.permanent || now() + backoff(o.tries) > o.until) {
          if (o.notify) bounceNotice(o.owner, o.to, r.error);
          finishOut(o);
        } else {
          o.next = now() + backoff(o.tries);
          changed();
        }
      }
    } finally {
      pumping = false;
      flush();
    }
  }
  const backoff = (n: number) => [5, 15, 60, 180, 360, 720, 1440][Math.min(n - 1, 6)] * 60_000;

  function finishOut(o: Outgoing): void {
    state.outbox = state.outbox.filter((x) => x.id !== o.id);
    try { fs.rmSync(path.join(OUT, o.id), { force: true }); } catch {}
    changed();
  }

  function bounceNotice(owner: string, to: string[], why: string): void {
    const raw = buildSimple(`PeerX Mail <noreply@${domain}>`, "you", "Couldn't deliver", `Your email couldn't be delivered to ${to.join(", ")}.\r\n\r\n${why.slice(0, 500)}\r\n`);
    deliverLocal(owner, raw, `noreply@${domain}`, `noreply@${domain}`, "bounce");
  }

  function buildSimple(from: string, to: string, subject: string, text: string): Buffer {
    const id = `${randomBytes(12).toString("hex")}@${domain}`;
    return Buffer.from([
      `From: ${from}`, `To: ${to}`, `Subject: ${subject}`, `Date: ${new Date(now()).toUTCString().replace("GMT", "+0000")}`,
      `Message-ID: <${id}>`, "MIME-Version: 1.0", "Content-Type: text/plain; charset=utf-8", "Content-Transfer-Encoding: 8bit", "", text,
    ].join("\r\n"), "utf8");
  }

  /** Straight to the recipient's mail server, over IPv4, signed. */
  async function deliverSmtp(from: string, to: string[], raw: Buffer): Promise<DeliverResult> {
    const d = to[0].slice(to[0].lastIndexOf("@") + 1);
    if (opts.mxFor) {
      let last = "Couldn't reach their mail server";
      for (const m of await opts.mxFor(d)) {
        const r = await smtpTo(m.host, m.ip, m.port, from, to, raw);
        if (r.ok || r.permanent) return r;
        last = r.error;
      }
      return { ok: false, permanent: false, error: last };
    }
    let hosts: string[];
    try {
      hosts = (await dnsp.resolveMx(d)).sort((x, y) => x.priority - y.priority).map((m) => m.exchange);
      if (!hosts.length) hosts = [d];
    } catch (e: any) {
      if (e?.code === "ENOTFOUND" || e?.code === "ENODATA") hosts = [d];
      else return { ok: false, permanent: false, error: "Couldn't look up their mail server" };
    }
    let last = "Couldn't reach their mail server";
    for (const host of hosts.slice(0, 4)) {
      let ips: string[];
      try { ips = await dnsp.resolve4(host); } catch { continue; }
      for (const ip of ips.slice(0, 2)) {
        const r = await smtpTo(host, ip, 25, from, to, raw);
        if (r.ok || r.permanent) return r;
        last = r.error;
      }
    }
    return { ok: false, permanent: false, error: last };
  }

  async function smtpTo(host: string, ip: string, port: number, from: string, to: string[], raw: Buffer): Promise<DeliverResult> {
    try {
      const t = nodemailer.createTransport({
        host: ip, port, secure: false, name: `relay.${domain}`, connectionTimeout: 30_000, greetingTimeout: 30_000, socketTimeout: 120_000,
        tls: { servername: host, rejectUnauthorized: false },
        ...(opts.dkimKey ? { dkim: { domainName: domain, keySelector: opts.dkimSelector ?? "px1", privateKey: opts.dkimKey } } : {}),
      } as any);
      const info = await t.sendMail({ envelope: { from, to }, raw });
      t.close();
      if ((info.rejected ?? []).length >= to.length) return { ok: false, permanent: true, error: String(info.response ?? "Refused") };
      return { ok: true };
    } catch (e: any) {
      const code = Number(e?.responseCode ?? 0);
      const error = String(e?.response ?? e?.message ?? "Couldn't reach their mail server");
      return { ok: false, permanent: code >= 500 && code < 600, error };
    }
  }

  // ── Keys for sealing to someone ──────────────────────────────────────────

  function keyOf(addr: string) {
    const a = addr.toLowerCase().trim();
    if (!a.endsWith("@" + domain)) return { pub: null, kind: "outside" };
    const hit = lookup(a.slice(0, -1 - domain.length));
    if (!hit || (hit.alias && !hit.alias.on) || !opts.accountOk(hit.owner)) return { pub: null, kind: "none" };
    if (hit.kind !== "mail") return { pub: null, kind: "forward" };
    return { pub: has(state.accounts, hit.owner)?.pub ?? null, kind: "mail" };
  }

  // ── Housekeeping ─────────────────────────────────────────────────────────

  function purge(): void {
    if (!loaded) return;
    const t = now();
    for (const [me, list] of Object.entries(state.waiting)) {
      const keep = list.filter((w) => {
        if (t - w.at <= WAIT_MS) return true;
        try { fs.rmSync(blobPath(me, w.id), { force: true }); } catch {}
        return false;
      });
      if (keep.length !== list.length) { state.waiting[me] = keep; changed(); }
    }
    for (const ds of Object.values(state.dests)) {
      for (const [e, d] of Object.entries(ds)) if (!d.confirmed && t - d.at > 14 * DAY) { delete ds[e]; changed(); }
    }
    for (const a of Object.values(state.accounts)) if (a.move && t - a.move.at > WAIT_MS) { delete a.move; changed(); }
    flush();
  }

  /** A Cloud account was deleted: its Mail goes, and its names stay retired. */
  function accountGone(id: string): void {
    if (!load()) return;
    for (const [n, x] of Object.entries(state.addresses)) if (x.owner === id) { delete state.addresses[n]; retire(n); }
    for (const [n, x] of Object.entries(state.aliases)) if (x.owner === id) { delete state.aliases[n]; retire(n); }
    for (const [rid, r] of Object.entries(state.reverse)) if (r.owner === id) delete state.reverse[rid];
    for (const w of state.waiting[id] ?? []) { try { fs.rmSync(blobPath(id, w.id), { force: true }); } catch {} }
    delete state.waiting[id];
    delete state.dests[id];
    delete state.accounts[id];
    for (const o of state.outbox.filter((x) => x.owner === id)) finishOut(o);
    changed();
    flush();
  }

  /** Counts for the admin's list. Never contents. */
  function stats(id: string): Record<string, unknown> {
    if (!load()) return {};
    return {
      mailAddresses: Object.values(state.addresses).filter((x) => x.owner === id).length,
      mailAliases: Object.values(state.aliases).filter((x) => x.owner === id).length,
      mailWaiting: (state.waiting[id] ?? []).reduce((n, w) => n + w.size, 0),
    };
  }

  // ── Keeping SPF on the current home IP ───────────────────────────────────

  let ip: { ip: string; spf: boolean; at: number } = { ip: "", spf: false, at: 0 };

  function getJson(url: string, method = "GET", body?: object): Promise<any> {
    return new Promise((resolve, reject) => {
      const req = https.request(url, { method, family: 4, timeout: 15_000, headers: { authorization: `Bearer ${opts.dnsToken}`, "content-type": "application/json" } }, (res) => {
        let d = "";
        res.on("data", (c) => (d += c));
        res.on("end", () => { try { resolve(JSON.parse(d)); } catch { reject(new Error("bad reply")); } });
      });
      req.on("error", reject);
      req.on("timeout", () => req.destroy(new Error("timeout")));
      if (body) req.write(JSON.stringify(body));
      req.end();
    });
  }

  async function myIp(): Promise<string | null> {
    if (opts.publicIp) return opts.publicIp();
    return new Promise((resolve) => {
      const req = https.get("https://1.1.1.1/cdn-cgi/trace", { family: 4, timeout: 10_000 }, (res) => {
        let d = "";
        res.on("data", (c) => (d += c));
        res.on("end", () => resolve(d.match(/^ip=(\d+\.\d+\.\d+\.\d+)$/m)?.[1] ?? null));
      });
      req.on("error", () => resolve(null));
      req.on("timeout", () => { req.destroy(); resolve(null); });
    });
  }

  async function keepSpf(): Promise<void> {
    const cur = await myIp();
    if (!cur) return;
    let spf = "";
    try { spf = (await dnsp.resolveTxt(domain)).map((x) => x.join("")).find((x) => x.startsWith("v=spf1")) ?? ""; } catch {}
    let ok = spf.includes(`ip4:${cur}`);
    if (!ok && opts.dnsToken) {
      try {
        const zone = (await getJson(`https://api.cloudflare.com/client/v4/zones?name=${domain}`)).result?.[0]?.id;
        const recs = (await getJson(`https://api.cloudflare.com/client/v4/zones/${zone}/dns_records?type=TXT&name=${domain}`)).result ?? [];
        const rec = recs.find((r: any) => String(r.content).replace(/^"|"$/g, "").startsWith("v=spf1"));
        if (zone && rec) {
          const old = String(rec.content).replace(/^"|"$/g, "");
          const next = /ip4:[\d.]+/.test(old) ? old.replace(/ip4:[\d.]+/, `ip4:${cur}`) : old.replace("v=spf1", `v=spf1 ip4:${cur}`);
          const r = await getJson(`https://api.cloudflare.com/client/v4/zones/${zone}/dns_records/${rec.id}`, "PATCH", { content: next });
          ok = r.success === true;
        }
      } catch {}
    }
    ip = { ip: cur, spf: ok, at: now() };
  }

  // ── HTTP ─────────────────────────────────────────────────────────────────

  function page(title: string, text: string): string {
    const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
    return `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(title)}</title><style>body{font:17px -apple-system,system-ui,sans-serif;display:grid;place-items:center;min-height:90vh;margin:0;background:#fafafa;color:#111}div{text-align:center;padding:24px}h1{font-size:24px;margin:0 0 8px}p{color:#666;margin:0}@media(prefers-color-scheme:dark){body{background:#000;color:#eee}p{color:#999}}</style><div><h1>${esc(title)}</h1><p>${esc(text)}</p></div>`;
  }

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
    const b = await readBody(req, 512 * 1024);
    try { return b.length ? JSON.parse(b.toString("utf8")) : {}; } catch { throw new Fail(400, "Bad request"); }
  }

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const raw = req.url ?? "/";
    if (!raw.startsWith("/mail/")) return false;
    const url = new URL(raw, "http://x");
    const parts = url.pathname.split("/").filter(Boolean); // ["mail", ...]
    const reply = (status: number, body: object) => {
      if (res.headersSent) return;
      res.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
      res.end(JSON.stringify(body));
    };
    if (!load()) { req.resume(); reply(503, { error: "PeerX Mail is offline right now" }); return true; }

    const run = async () => {
      // ── From Cloudflare ──
      if (parts[1] === "in" && req.method === "POST") {
        const given = Buffer.from(String(req.headers["x-mail-secret"] ?? ""));
        const want = Buffer.from(opts.inSecret ?? "");
        if (!opts.inSecret || given.length !== want.length || !timingSafeEqual(given, want)) throw new Fail(403, "No");
        const body = await readBody(req, MAX_RAW + 1024);
        const why = inbound(String(req.headers["x-mail-from"] ?? "").slice(0, 254), String(req.headers["x-mail-to"] ?? "").slice(0, 254), body);
        return reply(200, why ? { reject: why } : { ok: true });
      }
      if (parts[1] === "confirm" && parts.length === 3 && req.method === "GET") {
        res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" });
        res.end(confirmPage(parts[2].slice(0, 64)));
        return;
      }
      const me = opts.who(req);
      if (!me) throw new Fail(401, "Log in again");
      const p = parts.slice(1).join("/");
      const sid = url.searchParams.get("sid") ?? "";
      if (req.method === "GET") {
        if (p === "me") return reply(200, mine(me));
        if (p === "session") return reply(200, sessionState(me, sid));
        if (p === "waiting") return reply(200, listWaiting(me, sid));
        if (parts[1] === "waiting" && parts.length === 3) {
          const b = readWaiting(me, sid, parts[2]);
          res.writeHead(200, { "Content-Type": "application/octet-stream", "Content-Length": b.length, "Cache-Control": "no-store" });
          res.end(b);
          return;
        }
        if (p === "key") { acct(me); return reply(200, keyOf(url.searchParams.get("addr") ?? "")); }
        if (p === "picture") { acct(me); return reply(200, pictureOf(url.searchParams.get("addr") ?? "")); }
        if (p === "admin/reserved") { if (!opts.isAdmin(me)) throw new Fail(403, "Only the admin can do that"); return reply(200, { reserved: state.reserved, builtIn: BUILT_IN_RESERVED }); }
        throw new Fail(404, "Not found");
      }
      if (req.method !== "POST") throw new Fail(405, "Not allowed");
      if (p === "send") return reply(200, send(me, sid, await readBody(req, MAX_RAW * 3)));
      if (p === "move/put") return reply(200, movePut(me, sid, await readBody(req, MAX_RAW * 2)));
      const body = await json(req);
      switch (p) {
        case "setup": return reply(200, setup(me, body));
        case "check":
          // Before setting up, too (choosing the first name).
          if (!opts.accountOk(me)) throw new Fail(403, "Mail is off for this account");
          return reply(200, check(body));
        case "address": return reply(200, newAddress(me, body));
        case "address/rename": return reply(200, renameAddress(me, body));
        case "picture": return reply(200, setPicture(me, body));
        case "address/delete": return reply(200, deleteAddress(me, body));
        case "forward/dest": return reply(200, setForwardDest(me, body));
        case "alias": return reply(200, newAlias(me, body));
        case "alias/update": return reply(200, updateAlias(me, body));
        case "alias/delete": return reply(200, deleteAlias(me, body));
        case "alias/forget": return reply(200, forgetSenders(me, body));
        case "dest": return reply(200, addDest(me, body));
        case "dest/delete": return reply(200, deleteDest(me, body));
        case "session": return reply(200, session(me, body));
        case "mode": return reply(200, setMode(me, body));
        case "ack": return reply(200, ack(me, body));
        case "move/done": return reply(200, moveDone(me, body));
        case "admin/reserved": {
          if (!opts.isAdmin(me)) throw new Fail(403, "Only the admin can do that");
          const list = Array.isArray(body.reserved) ? body.reserved : [];
          state.reserved = [...new Set(list.map((x: unknown) => str(x, 64).toLowerCase().trim()).filter((x: string) => NAME_RE.test(x)))].slice(0, 2000) as string[];
          changed();
          flush();
          return reply(200, { reserved: state.reserved, builtIn: BUILT_IN_RESERVED });
        }
      }
      throw new Fail(404, "Not found");
    };
    run().catch((e) => {
      if (e instanceof Fail) {
        reply(e.status, { error: e.message });
      } else {
        reply(500, { error: "The server had a problem" });
      }
    });
    return true;
  }

  const pumpTimer = setInterval(() => void pump(), 30_000);
  const purgeTimer = setInterval(purge, 3600_000);
  const spfTimer = opts.now ? null : setInterval(() => void keepSpf().catch(() => {}), 10 * 60_000);
  if (!opts.now) setTimeout(() => void keepSpf().catch(() => {}), 20_000);

  return {
    handle,
    flush,
    purge,
    pump,
    accountGone,
    stats,
    keepSpf,
    ipStatus: () => ({ mailIp: ip.ip, mailSpfOk: ip.spf, mailDnsToken: !!opts.dnsToken }),
    /** Tests: the state, read-only. */
    peek: () => (load(), JSON.parse(JSON.stringify(state)) as State),
    close() { clearInterval(pumpTimer); clearInterval(purgeTimer); if (spfTimer) clearInterval(spfTimer); flush(); },
  };
}
