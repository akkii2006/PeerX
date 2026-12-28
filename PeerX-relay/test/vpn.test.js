// Build 103: the VPN (tickets from the Pi, checked by the gatekeeper on each
// VPN server), limits, and the Pi keeping no counts or logs.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const http = require("node:http");
const crypto = require("node:crypto");
const { createVpn, parseServerCode } = require("../dist/vpn.js");
const { createGate, openTicket, makeBlocker, question, blockedAnswer } = require("../deploy/vpn/gate.js");

const pair = crypto.generateKeyPairSync("ed25519");
const rawPub = pair.publicKey.export({ format: "der", type: "spki" }).subarray(12).toString("base64");
const signText = (t) => crypto.sign(null, Buffer.from(t, "utf8"), pair.privateKey).toString("base64");
const wgKey = () => crypto.randomBytes(32).toString("base64");

function code(o) {
  return "PXVPN1:" + Buffer.from(JSON.stringify({ n: "Zurich", cc: "CH", h: "1.2.3.4", p: 51820, k: wgKey(), g: 443, f: "ab".repeat(32), ...o })).toString("base64url");
}

async function piServer(clock = { t: Date.UTC(2027, 0, 10) }) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "vpn-"));
  const accounts = new Set(["admin", "amy", "bob"]);
  const shieldOff = new Set();
  const v = createVpn({
    root,
    who: (req) => { const h = req.headers.authorization ?? ""; return h.startsWith("Bearer ") ? h.slice(7) : null; },
    isAdmin: (id) => id === "admin",
    exists: (id) => accounts.has(id),
    shieldOk: (id) => !shieldOff.has(id),
    shieldAllow: () => ["ok.example"],
    signText,
    serverKey: rawPub,
    now: () => clock.t,
  });
  const server = http.createServer((req, res) => { if (!v.handle(req, res)) { res.writeHead(404); res.end(); } });
  await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (who, method, p, body, headers = {}) => {
    const res = await fetch(base + p, { method, headers: { ...(who ? { authorization: `Bearer ${who}` } : {}), "content-type": "application/json", ...headers }, body: body ? JSON.stringify(body) : undefined });
    return { status: res.status, body: await res.json() };
  };
  return { v, root, clock, accounts, shieldOff, call, done: () => { v.close(); server.close(); fs.rmSync(root, { recursive: true, force: true }); } };
}

function fakeSys(clock) {
  const sys = { peers: {}, rates: [], transfer: {}, now: () => clock.t };
  sys.wgAdd = async (pub, a4, a6) => { sys.peers[pub] = [a4, a6]; };
  sys.wgRemove = async (pub) => { delete sys.peers[pub]; };
  sys.wgTransfer = async () => ({ ...sys.transfer });
  sys.tcApply = async (list) => { sys.rates = list; };
  return sys;
}

test("Pi: tickets, the device limit, renewing, and turning someone off", async () => {
  const s = await piServer();
  try {
    // Admin adds Zurich from the setup script's code; a bad code is refused.
    assert.equal((await s.call("admin", "POST", "/vpn/admin/server/add", { code: "PXVPN1:nonsense" })).status, 400);
    assert.equal((await s.call("amy", "POST", "/vpn/admin/server/add", { code: code() })).status, 403, "only the admin");
    const added = await s.call("admin", "POST", "/vpn/admin/server/add", { code: code() });
    assert.equal(added.body.servers.length, 1);

    const list = await s.call("amy", "GET", "/vpn/list");
    assert.equal(list.body.servers[0].name, "Zurich");
    assert.equal(list.body.pi, rawPub);
    assert.equal(list.body.mbps, 50, "50 Mbit/s by default");
    assert.equal(list.body.gb, 150);
    assert.deepEqual(list.body.allow, ["ok.example"]);

    // A ticket for a key made on the phone; the gatekeeper's check accepts it.
    const k1 = wgKey();
    const t1 = await s.call("amy", "POST", "/vpn/ticket", { pub: k1, label: "iPhone" });
    assert.equal(t1.status, 200);
    assert.ok(t1.body.pass);
    const opened = openTicket(crypto.createPublicKey({ key: Buffer.concat([Buffer.from("302a300506032b6570032100", "hex"), Buffer.from(rawPub, "base64")]), format: "der", type: "spki" }), t1.body.ticket, t1.body.sig, s.clock.t);
    assert.equal(opened.k, k1);
    assert.equal(opened.mbps, 50);
    assert.equal(opened.sh, true);
    assert.ok(!JSON.stringify(opened).includes("amy"), "no account in the ticket");

    // Same account, same tag on every device; another account, another tag; a new month, a new tag.
    const k2 = wgKey();
    const t2 = await s.call("amy", "POST", "/vpn/ticket", { pub: k2, label: "iPad" });
    const tagOf = (t) => JSON.parse(Buffer.from(t, "base64url").toString()).t;
    assert.equal(tagOf(t2.body.ticket), tagOf(t1.body.ticket));
    const tb = await s.call("bob", "POST", "/vpn/ticket", { pub: wgKey() });
    assert.notEqual(tagOf(tb.body.ticket), tagOf(t1.body.ticket));
    const may = s.v.tagOf("amy");
    s.clock.t = Date.UTC(2027, 1, 2);
    assert.notEqual(s.v.tagOf("amy"), may, "tags change every month");
    s.clock.t = Date.UTC(2027, 0, 10);

    // Three devices at most; removing one frees a slot.
    await s.call("amy", "POST", "/vpn/ticket", { pub: wgKey() });
    const fourth = await s.call("amy", "POST", "/vpn/ticket", { pub: wgKey() });
    assert.equal(fourth.status, 409);
    assert.equal(fourth.body.devices, true);
    const devs = await s.call("amy", "GET", "/vpn/devices", undefined, { "x-vpn-pub": k1 });
    assert.equal(devs.body.devices.length, 3);
    assert.equal(devs.body.devices.filter((d) => d.me).length, 1);
    await s.call("amy", "POST", "/vpn/devices/remove", { id: devs.body.devices.find((d) => d.label === "iPad").id });
    assert.equal((await s.call("amy", "POST", "/vpn/ticket", { pub: wgKey() })).status, 200);

    // The VPN renews by itself with its pass (no sign-in); the new limits ride along.
    const r1 = await s.call(null, "POST", "/vpn/renew", { pass: t1.body.pass });
    assert.equal(r1.status, 200);
    await s.call("admin", "POST", "/vpn/admin/account", { id: "amy", mbps: 20, gb: 0 });
    const r2 = await s.call(null, "POST", "/vpn/renew", { pass: t1.body.pass });
    assert.equal(r2.body.mbps, 20);
    assert.equal(r2.body.gb, 0, "unlimited");
    s.shieldOff.add("amy");
    assert.equal(JSON.parse(Buffer.from((await s.call(null, "POST", "/vpn/renew", { pass: t1.body.pass })).body.ticket, "base64url").toString()).sh, false, "Shield off rides in the ticket");

    // Turned off: renewing says so; a removed device's pass stops working.
    await s.call("admin", "POST", "/vpn/admin/account", { id: "amy", off: true });
    const off = await s.call(null, "POST", "/vpn/renew", { pass: t1.body.pass });
    assert.equal(off.status, 403);
    assert.equal(off.body.off, true);
    assert.equal(off.body.error, "VPN is off for your account");
    assert.equal((await s.call("amy", "GET", "/vpn/list")).body.off, true);
    await s.call("admin", "POST", "/vpn/admin/account", { id: "amy", off: false, mbps: null, gb: null });
    assert.equal((await s.call(null, "POST", "/vpn/renew", { pass: t1.body.pass })).body.mbps, 50, "back to the default");
    assert.equal((await s.call(null, "POST", "/vpn/renew", { pass: "made-up" })).status, 403);

    // Everyone off.
    await s.call("admin", "POST", "/vpn/admin", { on: false });
    assert.equal((await s.call("bob", "POST", "/vpn/ticket", { pub: wgKey() })).status, 403);
    await s.call("admin", "POST", "/vpn/admin", { on: true, defaults: { mbps: 75 } });
    assert.equal((await s.call("bob", "GET", "/vpn/list")).body.mbps, 75);

    // Never through Cloudflare.
    assert.equal((await s.call("amy", "GET", "/vpn/list", undefined, { "cf-ray": "x" })).status, 404);

    // What's kept: no times of use, no amounts, nothing about sites.
    s.v.close();
    const kept = JSON.parse(fs.readFileSync(path.join(s.root, "vpn.json"), "utf8"));
    for (const d of Object.values(kept.devices)) {
      assert.deepEqual(Object.keys(d).sort(), ["exp", "label", "owner", "pub"]);
      assert.equal(d.exp % 86400000, 0, "only to the day");
    }
  } finally { s.done(); }
});

test("Server codes from the setup script", () => {
  assert.equal(parseServerCode(code()).name, "Zurich");
  assert.equal(parseServerCode(code({ cc: "ch" })), null);
  assert.equal(parseServerCode(code({ k: "short" })), null);
  assert.equal(parseServerCode("hello"), null);
});

test("Gatekeeper: lets ticket holders in, until their time; limits; speed", async () => {
  const clock = { t: Date.UTC(2027, 0, 10) };
  const sys = fakeSys(clock);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "gate-"));
  const gate = createGate({ pi: rawPub, dir }, sys);
  const ticket = (o) => {
    const t = Buffer.from(JSON.stringify({ v: 1, k: wgKey(), t: "tagAAAAAAAA", gb: 1, mbps: 50, sh: true, exp: clock.t + 3600_000, ...o })).toString("base64url");
    return { ticket: t, sig: signText(`peerx-vpn-ticket|${t}`) };
  };
  try {
    // Forged or expired tickets: no.
    const good = ticket();
    assert.equal((await gate.join({ ...good, sig: signText("something else") }))[0], 403);
    const other = crypto.generateKeyPairSync("ed25519");
    assert.equal((await gate.join({ ticket: good.ticket, sig: crypto.sign(null, Buffer.from(`peerx-vpn-ticket|${good.ticket}`), other.privateKey).toString("base64") }))[0], 403);
    assert.equal((await gate.join(ticket({ exp: clock.t - 1 })))[0], 403);

    const [s, info] = await gate.join(good);
    assert.equal(s, 200);
    assert.equal(info.ip4, "10.77.1.0");
    const pub = JSON.parse(Buffer.from(good.ticket, "base64url").toString()).k;
    assert.ok(sys.peers[pub]);
    assert.deepEqual(sys.rates.map((r) => r.mbps), [50], "speed cap applied");

    // Renewing keeps the same address.
    const again = { ...good };
    assert.equal((await gate.join(again))[1].ip4, "10.77.1.0");

    // Data adds up per tag; past the month's amount, slowed.
    sys.transfer[pub] = 600e6;
    await gate.tick();
    assert.equal(gate.usage(good)[1].used, 600e6);
    assert.equal(gate.usage(good)[1].slowed, false);
    sys.transfer[pub] = 1.2e9;
    await gate.tick();
    assert.equal(gate.usage(good)[1].slowed, true);
    assert.deepEqual(sys.rates.map((r) => r.mbps), [1], "slowed to 1 Mbit/s");

    // New month: back to normal.
    clock.t = Date.UTC(2027, 1, 1, 0, 0, 30);
    const fresh = ticket({ k: pub });
    await gate.join(fresh);
    await gate.tick();
    assert.equal(gate.usage(fresh)[1].slowed, false);

    // Past its time (and a little grace): taken out.
    clock.t += 3 * 3600_000;
    await gate.tick();
    assert.equal(sys.peers[pub], undefined);

    // Shield off in the ticket: no blocking for that address.
    const noShield = ticket({ sh: false });
    const [, i2] = await gate.join(noShield);
    assert.equal(gate.shieldFor(i2.ip4), false);
    assert.equal(gate.shieldFor("10.77.9.9"), false);

    // What it keeps: keys, addresses, totals per tag. No sites, no times of use.
    const kept = JSON.stringify(gate.state());
    assert.ok(!/example|\.com/.test(kept));
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test("Gatekeeper DNS: levels block what they should", () => {
  const b = makeBlocker();
  b.use([["ads.example\n*.track.example\n", 1], ["2:pop.example\n", 2], ["tv.example\n", 3]]);
  assert.equal(b.isBlocked("ads.example", 1), true);
  assert.equal(b.isBlocked("x.track.example", 1), true);
  assert.equal(b.isBlocked("pop.example", 1), false);
  assert.equal(b.isBlocked("pop.example", 2), true);
  assert.equal(b.isBlocked("tv.example", 2), false);
  assert.equal(b.isBlocked("tv.example", 3), true);
  assert.equal(b.isBlocked("ads.example", 0), false, "the plain resolver blocks nothing");
  // A blocked answer: 0.0.0.0 for A.
  const q = Buffer.from("1234010000010000000000000361647307657861 6d706c650000010001".replace(/ /g, ""), "hex");
  const qq = question(q);
  assert.equal(qq.name, "ads.example");
  const a = blockedAnswer(q, qq);
  assert.equal(a.readUInt16BE(6), 1);
  assert.deepEqual([...a.subarray(a.length - 4)], [0, 0, 0, 0]);
});

test("The relay writes nothing to its logs", () => {
  for (const f of fs.readdirSync(path.join(__dirname, "../src"))) {
    if (!f.endsWith(".ts") || /^(web[A-Z]|chatWeb|cloudWeb|migrate)/.test(f)) continue;
    const src = fs.readFileSync(path.join(__dirname, "../src", f), "utf8");
    assert.ok(!/console\.(log|error|warn|info)\(/.test(src), `${f} writes to the log`);
  }
  const gate = fs.readFileSync(path.join(__dirname, "../deploy/vpn/gate.js"), "utf8");
  assert.ok(!/console\./.test(gate), "the gatekeeper writes to the log");
});
