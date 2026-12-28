// PeerX VPN gatekeeper: runs on each VPN server, next to WireGuard.
//
// - Lets a WireGuard key in when it brings a ticket signed by the PeerX Pi,
//   until the ticket's time, and takes it out after.
// - Adds up data per ticket tag (random, new each month; no account, no name)
//   and slows a tag that's past its monthly amount. Speed per key as the
//   ticket says. Nothing else is counted.
// - Answers DNS for the VPN: a plain resolver, and three that block ads and
//   trackers (Standard, Strong, Strict). Lookups are never written down.
//
// Writes nothing to any log. Keeps only: keys let in (until their time), the
// address each key gets, and this month's total per tag.

"use strict";
const crypto = require("crypto");
const dgram = require("dgram");
const fs = require("fs");
const https = require("https");
const net = require("net");
const path = require("path");
const { execFile, spawn } = require("child_process");

const CONF = process.env.PEERX_VPN_CONF || "/etc/peerx-vpn/config.json";
const DAY = 86400_000;
const SLOW_MBPS = 1;
const GRACE_MS = 2 * 60_000;
const RESOLVERS = { "10.77.0.10": 0, "10.77.0.11": 1, "10.77.0.12": 2, "10.77.0.13": 3 }; // 0: no blocking
const UNBOUND = { host: "127.0.0.1", port: 5335 };

const HZ = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/";
const LISTS = [
  [HZ + "pro-onlydomains.txt", 1],
  [HZ + "tif.medium-onlydomains.txt", 1],
  [HZ + "pro.plus-onlydomains.txt", 2],
  [HZ + "tif-onlydomains.txt", 2],
  [HZ + "popupads-onlydomains.txt", 2],
  [HZ + "fake-onlydomains.txt", 2],
  [HZ + "ultimate-onlydomains.txt", 3],
  ...["apple", "amazon", "samsung", "xiaomi", "tiktok", "winoffice", "huawei", "lgwebos", "oppo-realme", "vivo", "roku"].map((n) => [HZ + `native.${n}-onlydomains.txt`, 3]),
];

// ── Tickets ────────────────────────────────────────────────────────────────

const SPKI_ED25519 = Buffer.from("302a300506032b6570032100", "hex");
function piKeyFrom(b64) {
  return crypto.createPublicKey({ key: Buffer.concat([SPKI_ED25519, Buffer.from(b64, "base64")]), format: "der", type: "spki" });
}
const KEY_RE = /^[A-Za-z0-9+/]{43}=$/;
const TAG_RE = /^[A-Za-z0-9_-]{8,64}$/;

/** A ticket's contents if the Pi signed it and it hasn't run out, else null. */
function openTicket(piKey, ticket, sig, now) {
  if (typeof ticket !== "string" || typeof sig !== "string" || ticket.length > 2000 || sig.length > 200) return null;
  let ok = false;
  try { ok = crypto.verify(null, Buffer.from(`peerx-vpn-ticket|${ticket}`, "utf8"), piKey, Buffer.from(sig, "base64")); } catch { ok = false; }
  if (!ok) return null;
  let t;
  try { t = JSON.parse(Buffer.from(ticket, "base64url").toString("utf8")); } catch { return null; }
  if (!t || t.v !== 1 || !KEY_RE.test(t.k) || !TAG_RE.test(t.t) || typeof t.exp !== "number" || t.exp < now) return null;
  const num = (x, hi) => (typeof x === "number" && Number.isFinite(x) && x >= 0 && x <= hi ? Math.round(x) : null);
  const gb = num(t.gb, 100000), mbps = num(t.mbps, 10000);
  if (gb === null || mbps === null) return null;
  return { k: t.k, t: t.t, gb, mbps, sh: t.sh === true, exp: t.exp, peek: t.peek === true };
}

/** The month a time is in, and when the next one starts. */
function monthOf(now) {
  const d = new Date(now);
  return { id: `${d.getUTCFullYear()}-${d.getUTCMonth() + 1}`, next: Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1) };
}

// ── DNS ────────────────────────────────────────────────────────────────────

function question(msg) {
  if (msg.length < 12 || msg.readUInt16BE(4) < 1) return null;
  let i = 12;
  const labels = [];
  for (let hops = 0; hops < 128; hops++) {
    if (i >= msg.length) return null;
    const len = msg[i];
    if (len === 0) { i++; break; }
    if (len & 0xc0) return null;
    if (i + 1 + len > msg.length) return null;
    labels.push(msg.subarray(i + 1, i + 1 + len).toString("latin1").toLowerCase());
    i += 1 + len;
  }
  if (i + 4 > msg.length) return null;
  return { name: labels.join("."), type: msg.readUInt16BE(i), end: i + 4 };
}

function blockedAnswer(query, q) {
  const head = Buffer.from(query.subarray(0, 12));
  head[2] = 0x80 | (query[2] & 0x01) | 0x04;
  head[3] = 0x80;
  head.writeUInt16BE(1, 4);
  head.writeUInt16BE(0, 8);
  head.writeUInt16BE(0, 10);
  let answer = Buffer.alloc(0);
  if (q.type === 1 || q.type === 28) {
    const rdata = Buffer.alloc(q.type === 1 ? 4 : 16);
    const rr = Buffer.alloc(12);
    rr.writeUInt16BE(0xc00c, 0);
    rr.writeUInt16BE(q.type, 2);
    rr.writeUInt16BE(1, 4);
    rr.writeUInt32BE(60, 6);
    rr.writeUInt16BE(rdata.length, 10);
    answer = Buffer.concat([rr, rdata]);
    head.writeUInt16BE(1, 6);
  } else head.writeUInt16BE(0, 6);
  return Buffer.concat([head, query.subarray(12, q.end), answer]);
}

function makeBlocker() {
  let blocked = new Map();
  function use(lists) {
    const m = new Map();
    for (const [text, lv] of lists) add(m, text, lv);
    blocked = m;
  }
  /** One list at a time into [m] (so all the lists' text is never held at once). */
  function add(m, text, lv) {
    {
      for (const raw of text.split("\n")) {
        let l = raw.trim().toLowerCase();
        if (!l || l.startsWith("#") || l.includes(" ")) continue;
        let level = lv;
        const c = /^([123]):(.+)$/.exec(l);
        if (c) { level = +c[1]; l = c[2]; }
        l = l.replace(/^\*\./, "");
        const had = m.get(l);
        if (had === undefined || level < had) m.set(l, level);
      }
    }
  }
  function swap(m) { blocked = m; }
  function isBlocked(name, level) {
    if (!name || level < 1) return false;
    let n = name;
    for (;;) {
      const lv = blocked.get(n);
      if (lv !== undefined && lv <= level) return true;
      const dot = n.indexOf(".");
      if (dot < 0) return false;
      n = n.slice(dot + 1);
      if (!n.includes(".")) return false; // never a bare top-level name
    }
  }
  return { use, add, swap, isBlocked, size: () => blocked.size };
}

// ── The service ────────────────────────────────────────────────────────────

function createGate(conf, sys) {
  const now = sys.now || Date.now;
  const piKey = piKeyFrom(conf.pi);
  const stateFile = path.join(conf.dir, "state.json");
  let state = { peers: {}, addr: {}, usage: { month: monthOf(now()).id, tags: {} }, last: {} };
  try { state = { ...state, ...JSON.parse(fs.readFileSync(stateFile, "utf8")) }; } catch {}
  let dirty = false;
  function save() {
    if (!dirty) return;
    dirty = false;
    try {
      fs.mkdirSync(conf.dir, { recursive: true });
      fs.writeFileSync(stateFile + ".tmp", JSON.stringify(state), { mode: 0o600 });
      fs.renameSync(stateFile + ".tmp", stateFile);
    } catch {}
  }

  // Addresses: 10.77.<n>, n from 256 (10.77.1.0) up; fd77::<n hex>.
  function addrOf(pub) {
    if (state.addr[pub]) return state.addr[pub];
    const used = new Set(Object.values(state.addr));
    for (let n = 256; n < 65279; n++) if (!used.has(n)) { state.addr[pub] = n; dirty = true; return n; }
    throw new Error("full");
  }
  const ip4 = (n) => `10.77.${n >> 8}.${n & 255}`;
  const ip6 = (n) => `fd77::${n.toString(16)}`;

  function rollMonth() {
    const m = monthOf(now()).id;
    if (state.usage.month !== m) { state.usage = { month: m, tags: {} }; dirty = true; }
  }
  const usedOf = (tag) => state.usage.tags[tag] || 0;
  const slowedTag = (tag, gb) => gb > 0 && usedOf(tag) >= gb * 1e9;
  function rateOf(p) {
    if (slowedTag(p.tag, p.gb)) return SLOW_MBPS;
    return p.mbps; // 0: no cap
  }

  function info(p, n) {
    rollMonth();
    return { ip4: ip4(n), ip6: ip6(n), gb: p.gb, mbps: p.mbps, used: usedOf(p.tag), slowed: slowedTag(p.tag, p.gb), resets: monthOf(now()).next };
  }

  async function join(body) {
    const t = openTicket(piKey, body.ticket, body.sig, now());
    if (!t || t.peek) return [403, { error: "Get a new ticket" }];
    const n = addrOf(t.k);
    const had = state.peers[t.k];
    state.peers[t.k] = { tag: t.t, gb: t.gb, mbps: t.mbps, sh: t.sh, exp: t.exp };
    dirty = true;
    if (!had) await sys.wgAdd(t.k, ip4(n), ip6(n));
    await applyRates();
    save();
    return [200, info(state.peers[t.k], n)];
  }

  function usage(body) {
    const t = openTicket(piKey, body.ticket, body.sig, now());
    if (!t) return [403, { error: "Get a new ticket" }];
    const p = state.peers[t.k] || { tag: t.t, gb: t.gb, mbps: t.mbps };
    rollMonth();
    // Just the numbers (a key that only asks gets no address).
    if (!state.addr[t.k]) return [200, { gb: p.gb, mbps: p.mbps, used: usedOf(p.tag), slowed: slowedTag(p.tag, p.gb), resets: monthOf(now()).next }];
    return [200, info(p, state.addr[t.k])];
  }

  /** Adds up data since last time, per tag; takes out keys past their time. */
  async function tick() {
    rollMonth();
    const t = now();
    const transfer = await sys.wgTransfer();
    for (const [pub, bytes] of Object.entries(transfer)) {
      const p = state.peers[pub];
      const before = state.last[pub] || 0;
      const delta = bytes >= before ? bytes - before : bytes;
      state.last[pub] = bytes;
      if (p && delta > 0) { state.usage.tags[p.tag] = usedOf(p.tag) + delta; dirty = true; }
    }
    for (const [pub, p] of Object.entries(state.peers)) {
      if (p.exp + GRACE_MS < t) {
        delete state.peers[pub];
        delete state.last[pub];
        dirty = true;
        await sys.wgRemove(pub);
      }
    }
    // A key keeps its address for a month after it was last let in, then it's given back.
    state.seen ||= {};
    const day = Math.ceil(t / DAY) * DAY;
    for (const pub of Object.keys(state.peers)) if (state.seen[pub] !== day) { state.seen[pub] = day; dirty = true; }
    for (const pub of Object.keys(state.addr)) {
      if (state.peers[pub] || (state.seen[pub] || 0) > t - 30 * DAY) continue;
      delete state.addr[pub]; delete state.seen[pub]; delete state.last[pub]; dirty = true;
    }
    await applyRates();
    save();
  }

  let applied = "";
  async function applyRates(force = false) {
    const want = Object.entries(state.peers).map(([pub, p]) => [state.addr[pub], rateOf(p)]).filter(([n, r]) => n && r > 0).sort((a, b) => a[0] - b[0]);
    const key = JSON.stringify(want);
    if (!force && key === applied) return;
    applied = key;
    await sys.tcApply(want.map(([n, r]) => ({ n, ip4: ip4(n), ip6: ip6(n), mbps: r })));
  }

  async function restore() {
    for (const [pub, p] of Object.entries(state.peers)) {
      if (p.exp + GRACE_MS < now()) { delete state.peers[pub]; dirty = true; continue; }
      await sys.wgAdd(pub, ip4(state.addr[pub]), ip6(state.addr[pub]));
    }
    await applyRates(true);
    save();
  }

  /** Whether blocking is allowed for whoever is at this VPN address. */
  function shieldFor(addr) {
    for (const [pub, p] of Object.entries(state.peers)) if (ip4(state.addr[pub]) === addr) return p.sh;
    return false;
  }

  return { join, usage, tick, restore, applyRates, shieldFor, state: () => state };
}

// ── Running for real ───────────────────────────────────────────────────────

function run(cmd, args, input) {
  return new Promise((ok) => {
    const c = spawn(cmd, args, { stdio: ["pipe", "pipe", "ignore"] });
    let out = "";
    c.stdout.on("data", (d) => (out += d));
    c.on("close", () => ok(out));
    c.on("error", () => ok(""));
    if (input) c.stdin.end(input); else c.stdin.end();
  });
}

function realSys(conf) {
  const dev = conf.wg || "wg0";
  return {
    now: Date.now,
    async wgAdd(pub, a4, a6) { await run("wg", ["set", dev, "peer", pub, "allowed-ips", `${a4}/32,${a6}/128`]); },
    async wgRemove(pub) { await run("wg", ["set", dev, "peer", pub, "remove"]); },
    async wgTransfer() {
      const out = await run("wg", ["show", dev, "transfer"]);
      const r = {};
      for (const line of out.split("\n")) {
        const [pub, rx, tx] = line.split("\t");
        if (pub && rx) r[pub] = Number(rx) + Number(tx);
      }
      return r;
    },
    async tcApply(list) {
      // Speed per key, both ways: going to it on wg0, coming from it on ifb0.
      await run("modprobe", ["ifb"]);
      await run("ip", ["link", "add", "ifb0", "type", "ifb"]);
      await run("ip", ["link", "set", "ifb0", "up"]);
      const lines = [];
      for (const [d, dir] of [[dev, "dst"], ["ifb0", "src"]]) {
        lines.push(`qdisc del dev ${d} root`);
        lines.push(`qdisc add dev ${d} root handle 1: htb default 1`);
        lines.push(`class add dev ${d} parent 1: classid 1:1 htb rate 10gbit`);
        for (const p of list) {
          const id = p.n.toString(16);
          lines.push(`class add dev ${d} parent 1: classid 1:${id} htb rate ${p.mbps}mbit ceil ${p.mbps}mbit`);
          lines.push(`filter add dev ${d} parent 1: protocol ip prio 1 u32 match ip ${dir} ${p.ip4}/32 flowid 1:${id}`);
          lines.push(`filter add dev ${d} parent 1: protocol ipv6 prio 2 u32 match ip6 ${dir} ${p.ip6}/128 flowid 1:${id}`);
        }
      }
      lines.push(`qdisc del dev ${dev} ingress`);
      lines.push(`qdisc add dev ${dev} handle ffff: ingress`);
      lines.push(`filter add dev ${dev} parent ffff: protocol all prio 1 matchall action mirred egress redirect dev ifb0`);
      await run("tc", ["-force", "-batch", "-"], lines.join("\n") + "\n");
    },
  };
}

function startDns(gate, blocker) {
  // One socket to the local resolver (unbound), ids swapped so answers find their way back.
  const up = dgram.createSocket("udp4");
  const waiting = new Map();
  let seq = 1;
  up.on("message", (msg) => {
    if (msg.length < 12) return;
    const w = waiting.get(msg.readUInt16BE(0));
    if (!w) return;
    waiting.delete(msg.readUInt16BE(0));
    clearTimeout(w.timer);
    msg.writeUInt16BE(w.id, 0);
    w.reply(msg);
  });
  up.bind(0, "127.0.0.1");

  function answer(msg, level, from, reply) {
    const q = question(msg);
    if (!q) return;
    if (level > 0 && gate.shieldFor(from) && blocker.isBlocked(q.name, level)) { reply(blockedAnswer(msg, q)); return; }
    let id;
    for (let i = 0; i < 65536; i++) { seq = (seq + 1) & 0xffff; if (!waiting.has(seq)) { id = seq; break; } }
    if (id === undefined) return;
    const copy = Buffer.from(msg);
    const orig = copy.readUInt16BE(0);
    copy.writeUInt16BE(id, 0);
    waiting.set(id, { id: orig, reply, timer: setTimeout(() => waiting.delete(id), 5000) });
    up.send(copy, UNBOUND.port, UNBOUND.host);
  }

  for (const [addr, level] of Object.entries(RESOLVERS)) {
    const s = dgram.createSocket("udp4");
    s.on("message", (msg, r) => answer(msg, level, r.address, (out) => s.send(out, r.port, r.address)));
    s.on("error", () => {});
    s.bind(53, addr);
    // DNS over TCP (long answers): two-byte length, then the message.
    const t = net.createServer((c) => {
      let buf = Buffer.alloc(0);
      c.setTimeout(10_000, () => c.destroy());
      c.on("error", () => {});
      c.on("data", (d) => {
        buf = Buffer.concat([buf, d]);
        if (buf.length > 70_000) return c.destroy();
        while (buf.length >= 2 && buf.length >= 2 + buf.readUInt16BE(0)) {
          const len = buf.readUInt16BE(0);
          const msg = buf.subarray(2, 2 + len);
          buf = buf.subarray(2 + len);
          answer(msg, level, c.remoteAddress.replace(/^::ffff:/, ""), (out) => {
            if (c.destroyed) return;
            const head = Buffer.alloc(2);
            head.writeUInt16BE(out.length);
            c.write(Buffer.concat([head, out]));
          });
        }
      });
    });
    t.on("error", () => {});
    t.listen(53, addr);
  }
}

async function updateLists(conf, blocker) {
  const dir = path.join(conf.dir, "lists");
  fs.mkdirSync(dir, { recursive: true });
  try {
    // Downloaded to files first, one by one; only then read in, one by one.
    for (let i = 0; i < LISTS.length; i++) {
      const r = await fetch(LISTS[i][0], { signal: AbortSignal.timeout(90_000) });
      if (!r.ok) throw new Error("list");
      const t = await r.text();
      if (t.split("\n").length < 40) throw new Error("short");
      fs.writeFileSync(path.join(dir, `l${i}.new`), t);
    }
    for (let i = 0; i < LISTS.length; i++) fs.renameSync(path.join(dir, `l${i}.new`), path.join(dir, `l${i}.txt`));
    blocker.swap(new Map()); // the old one goes before the new one is built: half the memory
    loadLists(conf, blocker);
    fs.writeFileSync(path.join(dir, "at"), String(Date.now()));
  } catch {}
}
function loadLists(conf, blocker) {
  const dir = path.join(conf.dir, "lists");
  const m = new Map();
  let any = false;
  LISTS.forEach(([, lv], i) => { try { blocker.add(m, fs.readFileSync(path.join(dir, `l${i}.txt`), "utf8"), lv); any = true; } catch {} });
  if (any) blocker.swap(m);
  try { return Number(fs.readFileSync(path.join(dir, "at"), "utf8")) || 0; } catch { return 0; }
}

async function main() {
  const conf = JSON.parse(fs.readFileSync(CONF, "utf8"));
  conf.dir = conf.dir || "/var/lib/peerx-vpn";
  const gate = createGate(conf, realSys(conf));
  await gate.restore();

  const blocker = makeBlocker();
  const listsAt = loadLists(conf, blocker);
  if (Date.now() - listsAt > 20 * 3600_000 || blocker.size() === 0) void updateLists(conf, blocker);
  setInterval(() => void updateLists(conf, blocker), 24 * 3600_000).unref();
  startDns(gate, blocker);

  setInterval(() => void gate.tick().catch(() => {}), 60_000);

  const hits = new Map();
  setInterval(() => hits.clear(), 60_000).unref();
  const server = https.createServer({ key: fs.readFileSync(conf.key), cert: fs.readFileSync(conf.cert) }, (req, res) => {
    const send = (s, b) => { res.writeHead(s, { "content-type": "application/json", "cache-control": "no-store" }); res.end(JSON.stringify(b)); };
    const ip = req.socket.remoteAddress || "";
    const n = (hits.get(ip) || 0) + 1;
    hits.set(ip, n);
    if (n > 120) { req.resume(); return send(429, { error: "Slow down a little" }); }
    if (req.method !== "POST" || (req.url !== "/join" && req.url !== "/usage")) { req.resume(); return send(404, { error: "Not found" }); }
    const parts = [];
    let size = 0;
    req.on("data", (c) => { size += c.length; if (size > 8192) req.destroy(); else parts.push(c); });
    req.on("end", async () => {
      let body = {};
      try { body = JSON.parse(Buffer.concat(parts).toString("utf8") || "{}"); } catch { return send(400, { error: "Bad request" }); }
      try {
        const [s, b] = req.url === "/join" ? await gate.join(body) : gate.usage(body);
        send(s, b);
      } catch { send(500, { error: "Try again" }); }
    });
    req.on("error", () => {});
  });
  server.on("clientError", (_e, sock) => sock.destroy());
  server.listen(conf.port || 443);
}

module.exports = { createGate, openTicket, makeBlocker, question, blockedAnswer, monthOf };
if (require.main === module) main();
