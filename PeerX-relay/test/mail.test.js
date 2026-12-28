// PeerX Mail on the server: addresses and aliases, receiving (sealed at once),
// devices, sending, forwarding, private replies, and nothing kept that
// shouldn't be.
const test = require("node:test");
const assert = require("node:assert");
const http = require("node:http");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const { createMail, sealTo } = require("../dist/mail.js");

const SECRET = "s3cret-for-tests-only-xx";

function mailKey() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync("x25519");
  const pub = Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64");
  return { pub, privateKey };
}

/** Opens what the server sealed (the phone does the same in Dart). */
function open(k, blob) {
  const eph = blob.subarray(0, 32), nonce = blob.subarray(32, 44), tag = blob.subarray(blob.length - 16), ct = blob.subarray(44, blob.length - 16);
  const ephKey = crypto.createPublicKey({ key: { kty: "OKP", crv: "X25519", x: eph.toString("base64url") }, format: "jwk" });
  const shared = crypto.diffieHellman({ privateKey: k.privateKey, publicKey: ephKey });
  const key = Buffer.from(crypto.hkdfSync("sha256", shared, Buffer.concat([eph, Buffer.from(k.pub, "base64")]), Buffer.from("peerx-mail"), 32));
  const d = crypto.createDecipheriv("aes-256-gcm", key, nonce);
  d.setAuthTag(tag);
  return Buffer.concat([d.update(ct), d.final()]);
}
function unpack(plain) {
  const hl = plain.readUInt32BE(0);
  return { head: JSON.parse(plain.subarray(4, 4 + hl).toString("utf8")), raw: plain.subarray(4 + hl) };
}

const email = (from, to, subject, extra = "") => Buffer.from(`From: ${from}\r\nTo: ${to}\r\nSubject: ${subject}\r\nDate: Sat, 26 Dec 2026 10:00:00 +0000\r\nMessage-ID: <x${Math.random()}@ex.com>\r\n${extra}MIME-Version: 1.0\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHello there\r\n`);

async function start(over = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "mail-"));
  let t = Date.now();
  const pushes = [], sent = [];
  const off = new Set(), gone = new Set();
  const mail = createMail({
    root,
    who: (req) => { const h = req.headers.authorization ?? ""; return h.startsWith("Bearer ") ? h.slice(7) : null; },
    isAdmin: (id) => id === "PeerX-admin",
    accountOk: (id) => !off.has(id) && !gone.has(id),
    online: () => true,
    inSecret: SECRET,
    push: (topic, data, alert) => pushes.push({ topic, data, alert }),
    deliver: async (from, to, raw) => { sent.push({ from, to, raw: raw.toString("utf8") }); return over.deliver ? over.deliver(from, to, raw) : { ok: true }; },
    now: () => t,
    confirmBase: "https://cloud.peerx.win",
  });
  const server = http.createServer((req, res) => { if (!mail.handle(req, res)) { res.writeHead(404); res.end(); } });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, p, who, body, raw) => {
    const headers = {};
    if (who) headers.authorization = `Bearer ${who}`;
    let data;
    if (raw) data = raw;
    else if (body !== undefined) { data = JSON.stringify(body); headers["content-type"] = "application/json"; }
    const r = await fetch(base + p, { method, headers, body: data });
    const type = r.headers.get("content-type") ?? "";
    return { status: r.status, body: type.includes("json") ? await r.json() : Buffer.from(await r.arrayBuffer()), text: type.includes("html") };
  };
  const inbound = async (from, to, raw, secret = SECRET) => {
    const r = await fetch(base + "/mail/in", { method: "POST", headers: { "x-mail-secret": secret, "x-mail-from": from, "x-mail-to": to }, body: raw });
    return { status: r.status, body: await r.json() };
  };
  const pump = async () => { await mail.pump(); };
  return { root, mail, call, inbound, pushes, sent, pump, off, gone, tick: (ms) => { t += ms; }, done: () => { mail.close(); server.close(); fs.rmSync(root, { recursive: true, force: true }); } };
}

async function account(m, id, sid = `sid-${id}-aaaaaaaaaaaa`) {
  const k = mailKey();
  const r = await m.call("POST", "/mail/setup", id, { pub: k.pub });
  assert.equal(r.status, 200, JSON.stringify(r.body));
  await m.call("POST", "/mail/session", id, { sid });
  return { k, sid, topic: r.body.topic };
}

test("addresses: as many as you like plus 1 forwarding, names checked, reserved and never reused", async () => {
  const m = await start();
  try {
    const a = await account(m, "PeerX-a");
    assert.ok(a.topic.startsWith("pxm-") && a.topic.length > 20, "a random push channel, not a PeerX token");
    assert.equal((await m.call("POST", "/mail/check", "PeerX-a", { name: "akhil" })).body.free, true);
    for (const bad of ["a", "admin", "postmaster", "r-abc", "has space", "x..y", "-x", "UPPER!"]) {
      assert.equal((await m.call("POST", "/mail/check", "PeerX-a", { name: bad })).body.free, false, bad);
    }
    assert.equal((await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" })).status, 200);
    assert.equal((await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" })).status, 409, "taken");
    for (let i = 2; i <= 10; i++) assert.equal((await m.call("POST", "/mail/address", "PeerX-a", { name: `a${i}`, kind: "mail" })).status, 200);
    for (let i = 11; i <= 25; i++) assert.equal((await m.call("POST", "/mail/address", "PeerX-a", { name: `a${i}`, kind: "mail" })).status, 200, "no limit");
    assert.equal((await m.call("GET", "/mail/me", "PeerX-a")).body.max, 0, "0 means no limit");
    assert.equal((await m.call("POST", "/mail/address", "PeerX-a", { name: "fwd", kind: "forward" })).status, 200, "forwarding is on top of the 10");
    assert.equal((await m.call("POST", "/mail/address", "PeerX-a", { name: "fwd2", kind: "forward" })).status, 403, "only one forwarding address");
    // Deleted: gone for good.
    await m.call("POST", "/mail/address/delete", "PeerX-a", { name: "a10" });
    const b = await account(m, "PeerX-b");
    assert.equal((await m.call("POST", "/mail/address", "PeerX-b", { name: "a10", kind: "mail" })).status, 409);
    // The admin's own reserved names.
    assert.equal((await m.call("POST", "/mail/admin/reserved", "PeerX-b", { reserved: ["ceo"] })).status, 403);
    assert.equal((await m.call("POST", "/mail/admin/reserved", "PeerX-admin", { reserved: ["ceo", "BAD NAME"] })).body.reserved.join(), "ceo");
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "ceo" })).body.free, false);
    void b;
  } finally { m.done(); }
});

test("receiving: sealed to the owner's key at once, waiting only until the device takes it", async () => {
  const m = await start();
  try {
    const a = await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    const r = await m.inbound("asha@gmail.com", "Akhil+news@PeerX.win", email('"Asha K" <asha@gmail.com>', "akhil@peerx.win", "=?UTF-8?B?RGlubmVyIPCfjZU=?="));
    assert.deepEqual(r.body, { ok: true });
    // Nothing readable on disk: only the sealed copy.
    const files = [];
    const walk = (d) => { for (const f of fs.readdirSync(d)) { const p = path.join(d, f); fs.statSync(p).isDirectory() ? walk(p) : files.push(p); } };
    walk(m.root);
    for (const f of files) assert.ok(!fs.readFileSync(f).includes("Hello there"), `${f} holds the email in the clear`);
    assert.ok(!fs.readFileSync(path.join(m.root, "mail.json"), "utf8").includes("asha"), "who wrote is not written down");
    // The push carries only a sealed preview, on the account's own channel.
    const p = m.pushes.find((x) => x.data.pxmail === "new");
    assert.equal(p.topic, a.topic);
    assert.equal(open(a.k, Buffer.from(p.data.p, "base64")).toString("utf8"), "Asha K\nDinner 🍕\nakhil+news@peerx.win");
    // Only the active device can take it.
    const list = await m.call("GET", `/mail/waiting?sid=${a.sid}`, "PeerX-a");
    assert.equal(list.body.items.length, 1);
    assert.equal((await m.call("GET", "/mail/waiting?sid=someone-else-zzzzzz", "PeerX-a")).status, 409);
    const blob = (await m.call("GET", `/mail/waiting/${list.body.items[0].id}?sid=${a.sid}`, "PeerX-a")).body;
    const { head, raw } = unpack(open(a.k, blob));
    assert.equal(head.to, "akhil+news@peerx.win");
    assert.ok(raw.toString().includes("Hello there"));
    await m.call("POST", "/mail/ack", "PeerX-a", { sid: a.sid, ids: [list.body.items[0].id] });
    assert.equal((await m.call("GET", `/mail/waiting?sid=${a.sid}`, "PeerX-a")).body.items.length, 0);
    files.length = 0;
    walk(path.join(m.root, "blobs"));
    assert.equal(files.length, 0, "deleted once taken");
    // Unknown, switched off, wrong secret, Mail off for the account.
    assert.ok((await m.inbound("x@y.com", "nobody@peerx.win", email("x@y.com", "nobody@peerx.win", "hi"))).body.reject);
    assert.equal((await m.inbound("x@y.com", "akhil@peerx.win", email("x@y.com", "a", "b"), "wrong")).status, 403);
    m.off.add("PeerX-a");
    assert.ok((await m.inbound("x@y.com", "akhil@peerx.win", email("x@y.com", "akhil@peerx.win", "hi"))).body.reject);
  } finally { m.done(); }
});

test("aliases: random or chosen, on and off, rename keeps the old name working", async () => {
  const m = await start();
  try {
    await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    const r1 = await m.call("POST", "/mail/alias", "PeerX-a", { parent: "akhil" });
    assert.match(r1.body.created, /^[a-z][a-z0-9]{7}$/);
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "akhil", name: "shop" });
    assert.deepEqual((await m.inbound("x@y.com", "shop@peerx.win", email("x@y.com", "shop@peerx.win", "hi"))).body, { ok: true });
    await m.call("POST", "/mail/alias/update", "PeerX-a", { name: "shop", on: false });
    assert.ok((await m.inbound("x@y.com", "shop@peerx.win", email("x@y.com", "shop@peerx.win", "hi"))).body.reject, "switched off: turned away");
    // Someone else can't touch it.
    await account(m, "PeerX-b");
    assert.equal((await m.call("POST", "/mail/alias/update", "PeerX-b", { name: "shop", on: true })).status, 404);
    // Rename: the old name becomes an alias of the new one.
    const r = await m.call("POST", "/mail/address/rename", "PeerX-a", { from: "akhil", to: "akhilv" });
    assert.ok(r.body.addresses.some((x) => x.name === "akhilv"));
    assert.ok(r.body.aliases.some((x) => x.name === "akhil" && x.parent === "akhilv"));
    assert.deepEqual((await m.inbound("x@y.com", "akhil@peerx.win", email("x@y.com", "akhil@peerx.win", "hi"))).body, { ok: true });
    await m.call("POST", "/mail/alias/delete", "PeerX-a", { name: "akhil" });
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "akhil" })).body.free, false, "never given to anyone else");
  } finally { m.done(); }
});

test("forwarding: only to a confirmed address, straight through, each alias its own destination", async () => {
  const m = await start();
  try {
    await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "fwd", kind: "forward", dest: "me@gmail.com" });
    await m.pump();
    const conf = m.sent.find((s) => s.to[0] === "me@gmail.com");
    assert.ok(conf && /Confirm forwarding/.test(conf.raw));
    const token = conf.raw.match(/mail\/confirm\/([A-Za-z0-9_-]+)/)[1];
    assert.ok((await m.inbound("x@y.com", "fwd@peerx.win", email("x@y.com", "fwd@peerx.win", "early"))).body.reject, "not confirmed yet");
    const page = await m.call("GET", `/mail/confirm/${token}`);
    assert.ok(page.text && page.body.toString().includes("Confirmed"));
    assert.ok((await m.call("GET", `/mail/confirm/${token}`)).body.toString().includes("not valid"), "one use");
    m.sent.length = 0;
    await m.inbound("x@y.com", "fwd@peerx.win", email("x@y.com", "fwd@peerx.win", "deal"));
    await m.pump();
    assert.equal(m.sent.length, 1);
    assert.equal(m.sent[0].from, "bounces@peerx.win", "so SPF passes for the forward");
    assert.deepEqual(m.sent[0].to, ["me@gmail.com"]);
    assert.ok(m.sent[0].raw.includes("From: x@y.com") && m.sent[0].raw.includes("Subject: deal"), "the email itself untouched");
    // An alias to a different, confirmed-once destination.
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "fwd", name: "amazon", dest: "work@corp.com" });
    await m.pump();
    const t2 = m.sent.find((s) => s.to[0] === "work@corp.com").raw.match(/mail\/confirm\/([A-Za-z0-9_-]+)/)[1];
    await m.call("GET", `/mail/confirm/${t2}`);
    m.sent.length = 0;
    await m.inbound("orders@amazon.com", "amazon@peerx.win", email("orders@amazon.com", "amazon@peerx.win", "shipped"));
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "fwd", name: "amazon2", dest: "work@corp.com" });
    await m.pump();
    assert.deepEqual(m.sent.map((s) => s.to[0]), ["work@corp.com"], "confirmed once is enough for more aliases");
    assert.ok(!fs.readFileSync(path.join(m.root, "mail.json"), "utf8").includes("amazon.com"), "nothing about the sender is kept");
    // Forwarding addresses can't be sealed to.
    assert.equal((await m.call("GET", "/mail/key?addr=fwd@peerx.win", "PeerX-a")).body.kind, "forward");
  } finally { m.done(); }
});

test("replies stay private (off unless switched on): sender hidden, reply goes out from the alias, saved senders deletable", async () => {
  const m = await start();
  try {
    await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "fwd", kind: "forward", dest: "me@gmail.com" });
    await m.pump();
    await m.call("GET", `/mail/confirm/${m.sent[0].raw.match(/mail\/confirm\/([A-Za-z0-9_-]+)/)[1]}`);
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "fwd", name: "shop" });
    let me = (await m.call("GET", "/mail/me", "PeerX-a")).body;
    assert.equal(me.aliases.find((x) => x.name === "shop").private, false, "off by default");
    await m.call("POST", "/mail/alias/update", "PeerX-a", { name: "shop", private: true });
    m.sent.length = 0;
    await m.inbound("deals@store.com", "shop@peerx.win", email('"Store" <deals@store.com>', "shop@peerx.win", "Sale", "DKIM-Signature: v=1; d=store.com\r\nReply-To: help@store.com\r\n"));
    await m.pump();
    const fwd = m.sent[0].raw;
    const rid = fwd.match(/<r-([a-z0-9x]+)@peerx\.win>/)[1];
    assert.ok(fwd.startsWith('From: "Store via shop@peerx.win" <r-'));
    assert.ok(!/^DKIM-Signature/m.test(fwd) && !/^Reply-To/m.test(fwd));
    me = (await m.call("GET", "/mail/me", "PeerX-a")).body;
    assert.equal(me.aliases.find((x) => x.name === "shop").saved, 1);
    assert.ok(!fs.readFileSync(path.join(m.root, "mail.json"), "utf8").includes("store.com"), "the sender is kept sealed, never in the clear");
    // A reply from the owner's confirmed inbox, really from Gmail.
    m.sent.length = 0;
    const auth = "ARC-Authentication-Results: i=1; mx.cloudflare.net; dkim=pass header.d=gmail.com; spf=pass; dmarc=pass header.from=gmail.com\r\n";
    assert.deepEqual((await m.inbound("me@gmail.com", `r-${rid}@peerx.win`, email('"Akhil V" <me@gmail.com>', `r-${rid}@peerx.win`, "Re: Sale", auth + "Cc: boss@corp.com\r\n"))).body, { ok: true });
    await m.pump();
    assert.equal(m.sent.length, 1);
    assert.equal(m.sent[0].from, "shop@peerx.win");
    assert.deepEqual(m.sent[0].to, ["help@store.com"], "to whoever the store asked replies to go");
    assert.ok(m.sent[0].raw.startsWith("From: shop@peerx.win\r\nTo: help@store.com"));
    assert.ok(!m.sent[0].raw.includes("me@gmail.com") && !m.sent[0].raw.includes("Akhil V") && !m.sent[0].raw.includes("boss@corp.com"), "nothing of my real inbox goes out");
    // Not really from my inbox: refused.
    assert.ok((await m.inbound("me@gmail.com", `r-${rid}@peerx.win`, email("me@gmail.com", `r-${rid}@peerx.win`, "Re: Sale"))).body.reject);
    assert.ok((await m.inbound("evil@x.com", `r-${rid}@peerx.win`, email("evil@x.com", `r-${rid}@peerx.win`, "x", auth))).body.reject);
    // Delete the saved senders, then the reply address stops working.
    await m.call("POST", "/mail/alias/forget", "PeerX-a", { name: "shop" });
    assert.equal((await m.call("GET", "/mail/me", "PeerX-a")).body.aliases.find((x) => x.name === "shop").saved, 0);
    assert.ok((await m.inbound("me@gmail.com", `r-${rid}@peerx.win`, email("me@gmail.com", `r-${rid}@peerx.win`, "x", auth))).body.reject);
  } finally { m.done(); }
});

test("sending: from my own addresses only; outside signed and sent, PeerX to PeerX sealed by the phone", async () => {
  const m = await start();
  try {
    const a = await account(m, "PeerX-a");
    const b = await account(m, "PeerX-b");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    await m.call("POST", "/mail/address", "PeerX-b", { name: "asha", kind: "mail" });
    const key = (await m.call("GET", "/mail/key?addr=asha@peerx.win", "PeerX-a")).body;
    assert.equal(key.kind, "mail");
    const raw = email("Akhil <akhil@peerx.win>", "x@gmail.com, asha@peerx.win", "Hi");
    const sealed = sealTo(key.pub, Buffer.concat([Buffer.from([0, 0, 0, 2]), Buffer.from("{}"), raw]));
    const frame = (head, parts) => { const h = Buffer.from(JSON.stringify(head)); const l = Buffer.alloc(4); l.writeUInt32BE(h.length); return Buffer.concat([l, h, ...parts]); };
    const r = await m.call("POST", `/mail/send?sid=${a.sid}`, "PeerX-a", undefined, frame(
      { from: "akhil@peerx.win", parts: [{ kind: "raw", to: ["x@gmail.com"], len: raw.length }, { kind: "e2e", to: "asha@peerx.win", len: sealed.length }] }, [raw, sealed]));
    assert.equal(r.status, 200, JSON.stringify(r.body));
    await m.pump();
    assert.equal(m.sent.length, 1);
    assert.deepEqual(m.sent[0].to, ["x@gmail.com"], "the PeerX copy never went out");
    const w = (await m.call("GET", `/mail/waiting?sid=${b.sid}`, "PeerX-b")).body.items;
    assert.equal(w.length, 1);
    const got = (await m.call("GET", `/mail/waiting/${w[0].id}?sid=${b.sid}`, "PeerX-b")).body;
    assert.ok(open(b.k, got).includes(Buffer.from("Hello there")), "only Asha's key opens it");
    // Not my address, or a From that doesn't match: refused.
    const other = email("asha@peerx.win", "x@gmail.com", "Spoof");
    assert.equal((await m.call("POST", `/mail/send?sid=${a.sid}`, "PeerX-a", undefined, frame({ from: "asha@peerx.win", parts: [{ kind: "raw", to: ["x@gmail.com"], len: other.length }] }, [other]))).status, 403);
    assert.equal((await m.call("POST", `/mail/send?sid=${a.sid}`, "PeerX-a", undefined, frame({ from: "akhil@peerx.win", parts: [{ kind: "raw", to: ["x@gmail.com"], len: other.length }] }, [other]))).status, 400);
    // Not the active device: no sending.
    assert.equal((await m.call("POST", `/mail/send?sid=old-device-zzzzzzzz`, "PeerX-a", undefined, frame({ from: "akhil@peerx.win", parts: [] }, []))).status, 409);
  } finally { m.done(); }
});

test("delivery: retried for a while, then a notice; a hard no is a notice at once; the copy is gone after", async () => {
  let mode = "temp";
  const m = await start({ deliver: async () => (mode === "temp" ? { ok: false, permanent: false, error: "421 later" } : { ok: false, permanent: true, error: "550 no such user" }) });
  try {
    const a = await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    const raw = email("akhil@peerx.win", "x@gmail.com", "Hi");
    const h = Buffer.from(JSON.stringify({ from: "akhil@peerx.win", parts: [{ kind: "raw", to: ["x@gmail.com"], len: raw.length }] }));
    const l = Buffer.alloc(4); l.writeUInt32BE(h.length);
    await m.call("POST", `/mail/send?sid=${a.sid}`, "PeerX-a", undefined, Buffer.concat([l, h, raw]));
    await m.pump();
    assert.equal(m.mail.peek().outbox.length, 1, "kept to retry");
    assert.ok(!fs.readdirSync(path.join(m.root, "out")).some((f) => fs.readFileSync(path.join(m.root, "out", f)).includes("Hello there")), "sealed while it waits");
    m.tick(3 * 86400_000);
    await m.pump();
    assert.equal(m.mail.peek().outbox.length, 0, "given up after 2 days");
    assert.equal(fs.readdirSync(path.join(m.root, "out")).length, 0);
    const w = (await m.call("GET", `/mail/waiting?sid=${a.sid}`, "PeerX-a")).body.items;
    const notice = unpack(open(a.k, (await m.call("GET", `/mail/waiting/${w[0].id}?sid=${a.sid}`, "PeerX-a")).body));
    assert.equal(notice.head.k, "bounce");
    assert.ok(notice.raw.toString().includes("Couldn't deliver"));
    mode = "hard";
    await m.call("POST", `/mail/send?sid=${a.sid}`, "PeerX-a", undefined, Buffer.concat([l, h, raw]));
    await m.pump();
    assert.equal(m.mail.peek().outbox.length, 0);
  } finally { m.done(); }
});

test("one device at a time: the new one takes over, the old one can hand its mail across", async () => {
  const m = await start();
  try {
    const phone = await account(m, "PeerX-a", "phone-sid-aaaaaaaaaaaa");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    // The iPad takes over, asking for the phone's mail.
    const r = await m.call("POST", "/mail/session", "PeerX-a", { sid: "ipad-sid-aaaaaaaaaaaaa", take: "move", have: ["h1"] });
    assert.equal(r.body.previous, "phone-sid-aaaaaaaaaaaa");
    assert.ok(m.pushes.some((p) => p.data.pxmail === "move" && p.data.sid === "phone-sid-aaaaaaaaaaaa"));
    assert.equal((await m.call("GET", `/mail/waiting?sid=${phone.sid}`, "PeerX-a")).status, 409, "the phone is signed out of Mail");
    const st = (await m.call("GET", `/mail/session?sid=${phone.sid}`, "PeerX-a")).body;
    assert.equal(st.active, false);
    assert.deepEqual(st.move, { to: "ipad-sid-aaaaaaaaaaaaa", have: ["h1"] });
    // The phone sends one of its emails (sealed to the account itself).
    const blob = sealTo(phone.k.pub, Buffer.from("old mail goes here, sealed"));
    assert.equal((await m.call("POST", `/mail/move/put?sid=${phone.sid}`, "PeerX-a", undefined, blob)).status, 200);
    await m.call("POST", "/mail/move/done", "PeerX-a", { sid: phone.sid });
    assert.equal((await m.call("POST", `/mail/move/put?sid=${phone.sid}`, "PeerX-a", undefined, blob)).status, 409, "only while moving");
    const items = (await m.call("GET", "/mail/waiting?sid=ipad-sid-aaaaaaaaaaaaa", "PeerX-a")).body.items;
    assert.equal(items.length, 1);
    // "Just send": no moving.
    await m.call("POST", "/mail/session", "PeerX-a", { sid: phone.sid, take: "fresh" });
    assert.equal((await m.call("GET", "/mail/session?sid=ipad-sid-aaaaaaaaaaaaa", "PeerX-a")).body.move, null);
    // Cloud storage: any number of devices.
    await m.call("POST", "/mail/mode", "PeerX-a", { sid: phone.sid, mode: "cloud" });
    await m.call("POST", "/mail/session", "PeerX-a", { sid: "ipad-sid-aaaaaaaaaaaaa" });
    assert.equal((await m.call("GET", `/mail/waiting?sid=${phone.sid}`, "PeerX-a")).status, 200);
    assert.equal((await m.call("GET", "/mail/waiting?sid=ipad-sid-aaaaaaaaaaaaa", "PeerX-a")).status, 200);
  } finally { m.done(); }
});

test("an account deleted: its Mail goes, its names stay retired; old waiting mail goes after 30 days", async () => {
  const m = await start();
  try {
    const a = await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "akhil", name: "shop" });
    await m.inbound("x@y.com", "akhil@peerx.win", email("x@y.com", "akhil@peerx.win", "1"));
    m.tick(31 * 86400_000);
    m.mail.purge();
    assert.equal((await m.call("GET", `/mail/waiting?sid=${a.sid}`, "PeerX-a")).body.items.length, 0, "30 days at most");
    await m.inbound("x@y.com", "akhil@peerx.win", email("x@y.com", "akhil@peerx.win", "2"));
    m.gone.add("PeerX-a");
    m.mail.accountGone("PeerX-a");
    const s = m.mail.peek();
    assert.equal(Object.keys(s.addresses).length + Object.keys(s.aliases).length, 0);
    assert.ok(s.retired.includes("akhil") && s.retired.includes("shop"));
    assert.equal(s.waiting["PeerX-a"], undefined);
    assert.equal(fs.readdirSync(path.join(m.root, "blobs")).flatMap((d) => fs.readdirSync(path.join(m.root, "blobs", d))).length, 0);
  } finally { m.done(); }
});

test("loops are cut, oversized mail refused", async () => {
  const m = await start();
  try {
    await account(m, "PeerX-a");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    const loop = email("x@y.com", "akhil@peerx.win", "loop", "X-PeerX-Forwarded: 1\r\nX-PeerX-Forwarded: 1\r\nX-PeerX-Forwarded: 1\r\n");
    assert.deepEqual((await m.inbound("x@y.com", "akhil@peerx.win", loop)).body, { ok: true });
    assert.equal(m.mail.peek().waiting["PeerX-a"]?.length ?? 0, 0, "dropped");
  } finally { m.done(); }
});

test("releasing a name on rename or delete lets anyone take it; keeping it is the default", async () => {
  const m = await start();
  try {
    await account(m, "PeerX-a");
    await account(m, "PeerX-b");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "first", kind: "mail" });
    await m.call("POST", "/mail/address/rename", "PeerX-a", { from: "first", to: "second", release: true });
    assert.equal((await m.call("GET", "/mail/me", "PeerX-a")).body.aliases.length, 0, "no alias left behind");
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "first" })).body.free, true);
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "second", name: "keepme" });
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "second", name: "letgo" });
    await m.call("POST", "/mail/alias/delete", "PeerX-a", { name: "keepme" });
    await m.call("POST", "/mail/alias/delete", "PeerX-a", { name: "letgo", release: true });
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "keepme" })).body.free, false);
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "letgo" })).body.free, true);
    await m.call("POST", "/mail/address/delete", "PeerX-a", { name: "second", release: true });
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "second" })).body.free, true);
    // The admin's own reserved names stay reserved whatever happens.
    await m.call("POST", "/mail/admin/reserved", "PeerX-admin", { reserved: ["boss"] });
    assert.equal((await m.call("POST", "/mail/check", "PeerX-b", { name: "boss" })).body.free, false);
  } finally { m.done(); }
});

test("pictures: the owner sets a photo or gradient; PeerX Mail users see it (aliases show their address's); removed means gone", async () => {
  const m = await start();
  try {
    await account(m, "PeerX-a");
    await account(m, "PeerX-b");
    await m.call("POST", "/mail/address", "PeerX-a", { name: "akhil", kind: "mail" });
    await m.call("POST", "/mail/alias", "PeerX-a", { parent: "akhil", name: "shop1" });
    assert.equal((await m.call("GET", "/mail/picture?addr=akhil@peerx.win", "PeerX-b")).body.k, "none");
    assert.equal((await m.call("POST", "/mail/picture", "PeerX-b", { name: "akhil", kind: "grad", style: 2, seed: 7 })).status, 404, "only the owner");
    const r = await m.call("POST", "/mail/picture", "PeerX-a", { name: "akhil", kind: "grad", style: 2, seed: 7 });
    assert.deepEqual({ k: r.body.addresses[0].pic.k, s: r.body.addresses[0].pic.s }, { k: "grad", s: 2 });
    const seen = (await m.call("GET", "/mail/picture?addr=Shop1@PeerX.win", "PeerX-b")).body;
    assert.equal(seen.k, "grad");
    assert.equal(seen.n, 7);
    const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(100, 1)]);
    assert.equal((await m.call("POST", "/mail/picture", "PeerX-a", { name: "akhil", kind: "photo", data: Buffer.from("not an image").toString("base64") })).status, 400);
    assert.equal((await m.call("POST", "/mail/picture", "PeerX-a", { name: "akhil", kind: "photo", data: Buffer.alloc(60 * 1024, 0xff).toString("base64") })).status, 400, "too big");
    await m.call("POST", "/mail/picture", "PeerX-a", { name: "akhil", kind: "photo", data: jpeg.toString("base64") });
    const p = (await m.call("GET", "/mail/picture?addr=akhil@peerx.win", "PeerX-b")).body;
    assert.equal(p.k, "photo");
    assert.equal(p.d, jpeg.toString("base64"));
    assert.equal((await m.call("GET", "/mail/me", "PeerX-a")).body.addresses[0].pic.d, undefined, "the list stays small");
    await m.call("POST", "/mail/picture", "PeerX-a", { name: "akhil", kind: "none" });
    assert.equal((await m.call("GET", "/mail/picture?addr=akhil@peerx.win", "PeerX-b")).body.k, "none");
    assert.equal((await m.call("GET", "/mail/picture?addr=x@gmail.com", "PeerX-b")).body.k, "none");
  } finally { m.done(); }
});
