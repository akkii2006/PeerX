// ─────────────────────────────────────────────────────────────────────────────
// PeerX VPN: the Pi keeps the list of VPN locations and hands out tickets.
//
// A phone makes its own WireGuard key (the private half never leaves it) and,
// signed in to Cloud, asks here for a ticket: "this key may use the VPN until
// <time>, with this data limit and speed, under this tag". The ticket is
// signed with this server's identity key; each VPN server knows that public
// key and lets the key in on its own. This server never talks to them.
//
// The tag is random-looking and new every month (a keyed hash of the account
// and the month), so a VPN server can add up data for an account without
// knowing which account, and can't link one month to the next.
//
// The phone also gets a renewal pass: a secret that can do one thing only,
// get a fresh ticket for that device. The VPN itself uses it every few
// minutes, even with the app closed. Kept here as a hash.
//
// Nothing about use is kept here: no times, no amounts, no logs.
// ─────────────────────────────────────────────────────────────────────────────

import { createHash, createHmac, randomBytes } from "crypto";
import fs from "fs";
import { IncomingMessage, ServerResponse } from "http";
import path from "path";

export type VpnOpts = {
  root: string;
  who(req: IncomingMessage): string | null;
  isAdmin(id: string): boolean;
  /** The Cloud account exists. */
  exists(id: string): boolean;
  /** Shield may block for this account (VPN servers then allow their blocking resolvers). */
  shieldOk(id: string): boolean;
  /** Sites never blocked, for everyone (from Shield's admin list). */
  shieldAllow?(): string[];
  signText(text: string): string;
  /** This server's public identity (raw Ed25519, base64): what VPN servers check tickets with. */
  serverKey: string;
  now?: () => number;
};

export type VpnServer = { id: string; name: string; cc: string; host: string; port: number; key: string; gate: number; fp: string; paused?: boolean };
type Limits = { off?: boolean; gb?: number; mbps?: number; devices?: number };
type Device = { owner: string; pub: string; label: string; exp: number };
type State = {
  on: boolean;
  defaults: { gb: number; mbps: number; devices: number };
  servers: VpnServer[];
  accounts: Record<string, Limits>;
  devices: Record<string, Device>; // by the hash of the renewal pass
  secret: string;
};

export const TICKET_MS = 60 * 60_000;
const PASS_DAYS = 30;
const DAY = 86400_000;
const KEY_RE = /^[A-Za-z0-9+/]{43}=$/;
const HOST_RE = /^[A-Za-z0-9.:-]{2,100}$/;

class Fail extends Error {
  constructor(public status: number, message: string, public extra: object = {}) { super(message); }
}

const sha = (s: string) => createHash("sha256").update(s).digest("base64url");
const b64u = (s: string) => Buffer.from(s, "utf8").toString("base64url");
const has = <T>(o: Record<string, T>, k: string): T | undefined => (Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined);
const numOr = (v: unknown, lo: number, hi: number): number | null => (typeof v === "number" && Number.isFinite(v) && v >= lo && v <= hi ? Math.round(v) : null);

/** A server code (from the setup script) as a server, or null. */
export function parseServerCode(code: string): Omit<VpnServer, "id"> | null {
  const m = /^PXVPN1:([A-Za-z0-9_-]+)$/.exec(code.trim());
  if (!m) return null;
  let j: any;
  try { j = JSON.parse(Buffer.from(m[1], "base64url").toString("utf8")); } catch { return null; }
  const name = typeof j.n === "string" ? j.n.trim().slice(0, 40) : "";
  const cc = typeof j.cc === "string" && /^[A-Z]{2}$/.test(j.cc) ? j.cc : "";
  const host = typeof j.h === "string" && HOST_RE.test(j.h) ? j.h : "";
  const key = typeof j.k === "string" && KEY_RE.test(j.k) ? j.k : "";
  const fp = typeof j.f === "string" && /^[0-9a-f]{64}$/.test(j.f) ? j.f : "";
  const port = numOr(j.p, 1, 65535) ?? 51820;
  const gate = numOr(j.g, 1, 65535) ?? 443;
  if (!name || !cc || !host || !key || !fp) return null;
  return { name, cc, host, port, key, gate, fp };
}

export function createVpn(opts: VpnOpts) {
  const now = opts.now ?? Date.now;
  const file = path.join(opts.root, "vpn.json");
  let state: State = { on: true, defaults: { gb: 150, mbps: 50, devices: 3 }, servers: [], accounts: {}, devices: {}, secret: "" };
  try { state = { ...state, ...JSON.parse(fs.readFileSync(file, "utf8")) }; } catch {}
  if (!state.secret) state.secret = randomBytes(32).toString("base64");
  let dirty = true;
  function save() {
    if (!dirty) return;
    dirty = false;
    try {
      fs.mkdirSync(opts.root, { recursive: true });
      fs.writeFileSync(file + ".tmp", JSON.stringify(state), { mode: 0o600 });
      fs.renameSync(file + ".tmp", file);
    } catch {}
  }
  const changed = () => { dirty = true; };
  const timer = setInterval(save, 2000);
  timer.unref();

  /** Passes not used for a month lapse (the device slot frees up). Kept to the day only. */
  const dayEnd = (t: number) => Math.ceil(t / DAY) * DAY;
  function sweep() {
    const t = now();
    for (const [h, d] of Object.entries(state.devices)) if (d.exp < t || !opts.exists(d.owner)) { delete state.devices[h]; changed(); }
  }
  sweep();
  const sweeper = setInterval(sweep, 3600_000);
  sweeper.unref();

  function limitsOf(id: string) {
    const a = has(state.accounts, id) ?? {};
    return {
      off: !!a.off,
      gb: a.gb ?? state.defaults.gb,
      mbps: a.mbps ?? state.defaults.mbps,
      devices: a.devices ?? state.defaults.devices,
    };
  }

  function tagOf(id: string): string {
    const d = new Date(now());
    const month = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
    return createHmac("sha256", Buffer.from(state.secret, "base64")).update(`${id}|${month}`).digest("base64url").slice(0, 22);
  }

  function refuseIfOff(id: string) {
    if (!opts.exists(id)) throw new Fail(403, "Sign in to Cloud again", { off: true });
    if (!state.on) throw new Fail(403, "The VPN is off for now", { off: true });
    if (limitsOf(id).off) throw new Fail(403, "VPN is off for your account", { off: true });
  }

  function ticketFor(id: string, pub: string) {
    const l = limitsOf(id);
    const payload = b64u(JSON.stringify({ v: 1, k: pub, t: tagOf(id), gb: l.gb, mbps: l.mbps, sh: opts.shieldOk(id), exp: now() + TICKET_MS }));
    return { ticket: payload, sig: opts.signText(`peerx-vpn-ticket|${payload}`), gb: l.gb, mbps: l.mbps };
  }

  /** A short ticket only for asking a VPN server how much this account used
   *  (no device slot, no pass; the servers don't let a key in for it). */
  function peek(me: string, body: any) {
    refuseIfOff(me);
    const pub = typeof body.pub === "string" && KEY_RE.test(body.pub) ? body.pub : "";
    if (!pub) throw new Fail(400, "Bad request");
    const l = limitsOf(me);
    const payload = b64u(JSON.stringify({ v: 1, k: pub, t: tagOf(me), gb: l.gb, mbps: l.mbps, sh: opts.shieldOk(me), exp: now() + 5 * 60_000, peek: true }));
    return { ticket: payload, sig: opts.signText(`peerx-vpn-ticket|${payload}`) };
  }

  const mine = (id: string) => Object.entries(state.devices).filter(([, d]) => d.owner === id);

  // ── For phones ───────────────────────────────────────────────────────────

  function list(me: string) {
    const l = limitsOf(me);
    return {
      on: state.on && !l.off,
      off: !state.on || l.off,
      pi: opts.serverKey,
      gb: l.gb,
      mbps: l.mbps,
      devices: l.devices,
      shield: opts.shieldOk(me),
      allow: opts.shieldAllow?.() ?? [],
      servers: state.servers.filter((s) => !s.paused).map(({ id, name, cc, host, port, key, gate, fp }) => ({ id, name, cc, host, port, key, gate, fp })),
    };
  }

  /** A new device (or the same key again): a ticket and a renewal pass. */
  function ticket(me: string, body: any) {
    refuseIfOff(me);
    const pub = typeof body.pub === "string" && KEY_RE.test(body.pub) ? body.pub : "";
    if (!pub) throw new Fail(400, "Bad request");
    const label = typeof body.label === "string" ? body.label.replace(/[^\w .()-]/g, "").slice(0, 30) : "";
    // The same key asking again replaces its old pass.
    for (const [h, d] of mine(me)) if (d.pub === pub) delete state.devices[h];
    if (mine(me).length >= limitsOf(me).devices) throw new Fail(409, "Remove a device to add this one", { devices: true });
    const pass = randomBytes(32).toString("base64url");
    state.devices[sha(pass)] = { owner: me, pub, label, exp: dayEnd(now() + PASS_DAYS * DAY) };
    changed();
    save();
    return { ...ticketFor(me, pub), pass };
  }

  /** The VPN renewing itself with its pass. */
  function renew(body: any) {
    const pass = typeof body.pass === "string" ? body.pass : "";
    const d = pass ? has(state.devices, sha(pass)) : undefined;
    if (!d) throw new Fail(403, "This device was removed from the VPN", { off: true });
    refuseIfOff(d.owner);
    const exp = dayEnd(now() + PASS_DAYS * DAY);
    if (d.exp !== exp) { d.exp = exp; changed(); }
    return ticketFor(d.owner, d.pub);
  }

  function devices(me: string, pub: string) {
    return { devices: mine(me).map(([h, d]) => ({ id: h.slice(0, 16), label: d.label, me: !!pub && d.pub === pub })), max: limitsOf(me).devices };
  }
  function removeDevice(me: string, body: any) {
    const id = typeof body.id === "string" ? body.id : "";
    let n = 0;
    for (const [h, d] of mine(me)) if (id && h.startsWith(id)) { delete state.devices[h]; n++; }
    if (n) { changed(); save(); }
    return { ok: true };
  }

  // ── Admin ────────────────────────────────────────────────────────────────

  function adminView() {
    return {
      on: state.on,
      defaults: state.defaults,
      servers: state.servers,
    };
  }
  function adminSet(body: any) {
    if (typeof body.on === "boolean") state.on = body.on;
    const d = body.defaults;
    if (d && typeof d === "object") {
      const gb = numOr(d.gb, 0, 100000), mbps = numOr(d.mbps, 0, 10000), devices = numOr(d.devices, 1, 20);
      if (gb !== null) state.defaults.gb = gb;
      if (mbps !== null) state.defaults.mbps = mbps;
      if (devices !== null) state.defaults.devices = devices;
    }
    changed();
    save();
    return adminView();
  }
  function adminAccount(body: any) {
    const id = typeof body.id === "string" ? body.id : "";
    if (!opts.exists(id)) throw new Fail(404, "No such account");
    const a: Limits = { ...(has(state.accounts, id) ?? {}) };
    if (typeof body.off === "boolean") { if (body.off) a.off = true; else delete a.off; }
    for (const [k, lo, hi] of [["gb", 0, 100000], ["mbps", 0, 10000], ["devices", 1, 20]] as const) {
      if (!(k in body)) continue;
      if (body[k] === null) { delete a[k]; continue; }
      const v = numOr(body[k], lo, hi);
      if (v === null) throw new Fail(400, "Bad request");
      a[k] = v;
    }
    if (Object.keys(a).length) state.accounts[id] = a; else delete state.accounts[id];
    changed();
    save();
    return { ok: true, ...vpnOf(id) };
  }
  function adminServer(op: string, body: any) {
    if (op === "add") {
      const s = parseServerCode(String(body.code ?? ""));
      if (!s) throw new Fail(400, "That code doesn't look right");
      const same = state.servers.find((x) => x.key === s.key);
      if (same) Object.assign(same, s);
      else state.servers.push({ id: randomBytes(6).toString("base64url"), ...s });
    } else {
      const s = state.servers.find((x) => x.id === body.id);
      if (!s) throw new Fail(404, "No such server");
      if (op === "remove") state.servers = state.servers.filter((x) => x !== s);
      else if (op === "edit") {
        if (typeof body.name === "string" && body.name.trim()) s.name = body.name.trim().slice(0, 40);
        if (typeof body.paused === "boolean") { if (body.paused) s.paused = true; else delete s.paused; }
      } else throw new Fail(404, "Not found");
    }
    changed();
    save();
    return adminView();
  }

  /** For the admin's list of people: this account's VPN settings (custom ones only). */
  function vpnOf(id: string) {
    const a = has(state.accounts, id) ?? {};
    return { vpnOff: !!a.off, vpnGb: a.gb ?? null, vpnMbps: a.mbps ?? null, vpnDevices: a.devices ?? null };
  }

  // ── HTTP ─────────────────────────────────────────────────────────────────

  function body(req: IncomingMessage): Promise<any> {
    return new Promise((ok, no) => {
      const parts: Buffer[] = [];
      let n = 0;
      req.on("data", (c: Buffer) => { n += c.length; if (n > 16 * 1024) { no(new Fail(413, "Too big")); req.destroy(); } else parts.push(c); });
      req.on("end", () => { try { const t = Buffer.concat(parts).toString("utf8"); ok(t ? JSON.parse(t) : {}); } catch { no(new Fail(400, "Bad request")); } });
      req.on("error", () => no(new Fail(400, "Bad request")));
    });
  }

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const raw = (req.url ?? "/").split("?")[0];
    if (!raw.startsWith("/vpn/")) return false;
    const p = raw.slice(5);
    const send = (s: number, b: object) => { if (res.headersSent) return; res.writeHead(s, { "Content-Type": "application/json", "Cache-Control": "no-store" }); res.end(JSON.stringify(b)); };
    const run = async () => {
      // Only on the private address, never through Cloudflare.
      if (req.headers["cf-ray"]) { req.resume(); return send(404, { error: "Not found" }); }
      if (p === "renew" && req.method === "POST") return send(200, renew(await body(req)));
      const me = opts.who(req);
      if (!me) { req.resume(); return send(401, { error: "Log in again" }); }
      if (p === "list" && req.method === "GET") return send(200, list(me));
      if (p === "ticket" && req.method === "POST") return send(200, ticket(me, await body(req)));
      if (p === "peek" && req.method === "POST") return send(200, peek(me, await body(req)));
      if (p === "devices" && req.method === "GET") return send(200, devices(me, String(req.headers["x-vpn-pub"] ?? "")));
      if (p === "devices/remove" && req.method === "POST") return send(200, removeDevice(me, await body(req)));
      if (p.startsWith("admin")) {
        if (!opts.isAdmin(me)) { req.resume(); return send(403, { error: "Only the admin can do that" }); }
        if (p === "admin" && req.method === "GET") return send(200, adminView());
        if (p === "admin" && req.method === "POST") return send(200, adminSet(await body(req)));
        if (p === "admin/account" && req.method === "POST") return send(200, adminAccount(await body(req)));
        const m = /^admin\/server\/(add|edit|remove)$/.exec(p);
        if (m && req.method === "POST") return send(200, adminServer(m[1], await body(req)));
      }
      req.resume();
      send(404, { error: "Not found" });
    };
    run().catch((e) => send(e instanceof Fail ? e.status : 500, e instanceof Fail ? { error: e.message, ...e.extra } : { error: "The server had a problem" }));
    return true;
  }

  return {
    handle,
    vpnOf,
    tagOf,
    close() { clearInterval(timer); clearInterval(sweeper); dirty = true; save(); },
  };
}
