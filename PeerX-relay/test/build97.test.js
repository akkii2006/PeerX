// Build 97 on the server: Cloud records (sealed notes, events, passwords,
// codes), what a computer may reach, and PeerX Shield.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const http = require("node:http");
const { createRecords } = require("../dist/records.js");
const { allowedFor } = require("../dist/web.js");

async function recordsServer(quota = 10_000) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "rec-"));
  const used = { a: 0, b: 0 };
  const r = createRecords({
    root,
    who: (req) => { const h = req.headers.authorization ?? ""; return h.startsWith("Bearer ") ? h.slice(7) : null; },
    online: () => true,
    charge: (id, d) => { if (d > 0 && used[id] + d > quota) throw Object.assign(new Error("Not enough Cloud Storage left"), { status: 403 }); used[id] = Math.max(0, used[id] + d); },
  });
  const server = http.createServer((req, res) => { if (!r.handle(req, res)) { res.writeHead(404); res.end(); } });
  await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (who, method, p, body) => {
    const res = await fetch(base + p, { method, headers: { authorization: `Bearer ${who}`, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
    return { status: res.status, body: await res.json() };
  };
  return { r, root, used, call, done: () => { r.close(); server.close(); fs.rmSync(root, { recursive: true, force: true }); } };
}

test("records: put, changes since a cursor, delete leaves a tombstone, storage counted, accounts apart", async () => {
  const s = await recordsServer();
  try {
    const ct = Buffer.from("sealed-note-1").toString("base64");
    assert.equal((await s.call("a", "POST", "/cloud/r/notes", { id: "note-00000001", ct })).status, 200);
    const v2 = (await s.call("a", "POST", "/cloud/r/notes", { id: "note-00000002", ct: Buffer.from("two").toString("base64") })).body.v;
    assert.equal(s.used.a, ct.length + Buffer.from("two").toString("base64").length);
    const all = (await s.call("a", "GET", "/cloud/r/notes?since=0")).body;
    assert.equal(all.items.length, 2);
    assert.equal(all.cursor, v2);
    assert.equal((await s.call("b", "GET", "/cloud/r/notes?since=0")).body.items.length, 0, "another account sees nothing");
    await s.call("a", "POST", "/cloud/r/notes/delete", { id: "note-00000001" });
    const later = (await s.call("a", "GET", `/cloud/r/notes?since=${v2}`)).body;
    assert.deepEqual(later.items.map((x) => [x.id, !!x.del]), [["note-00000001", true]]);
    assert.equal(s.used.a, Buffer.from("two").toString("base64").length, "freed");
    // Only sealed-looking data, sensible ids and kinds.
    assert.equal((await s.call("a", "POST", "/cloud/r/notes", { id: "x", ct })).status, 400);
    assert.equal((await s.call("a", "POST", "/cloud/r/notes", { id: "note-00000003", ct: "not base64!" })).status, 400);
    assert.equal((await s.call("a", "POST", "/cloud/r/movies", { id: "note-00000003", ct })).status, 404);
    // Full storage refuses.
    assert.equal((await s.call("a", "POST", "/cloud/r/cal", { id: "event-000000001", ct: "A".repeat(20_000) })).status, 403);
    // On disk: only what was sent (sealed), nothing readable added.
    s.r.flush();
    const files = fs.readdirSync(path.join(s.root, "records"));
    assert.equal(files.length, 1, "one file per account, named by a hash");
    assert.match(files[0], /^[0-9a-f]{40}\.json$/);
  } finally { s.done(); }
});

test("computers: notes and calendar for Cloud sessions; passwords and codes only if ticked; never for Mail sessions", () => {
  assert.ok(allowedFor("c", "GET", "/cloud/r/notes?since=4"));
  assert.ok(allowedFor("c", "POST", "/cloud/r/cal/delete"));
  assert.ok(!allowedFor("c", "GET", "/cloud/r/pw"));
  assert.ok(allowedFor("c", "GET", "/cloud/r/pw", { pw: true }));
  assert.ok(!allowedFor("c", "GET", "/cloud/r/auth", { pw: true }));
  assert.ok(allowedFor("c", "POST", "/cloud/r/auth", { auth: true }));
  assert.ok(!allowedFor("m", "GET", "/cloud/r/notes"));
  assert.ok(!allowedFor("c", "DELETE", "/cloud/r/notes"));
});

// ── Shield ──
const crypto = require("node:crypto");
const { createShield, passHash, bigOf, bufOf, question } = require("../dist/shield.js");

function dnsQuery(name, type = 1) {
  const head = Buffer.from([0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]);
  const labels = Buffer.concat([...name.split(".").map((l) => Buffer.concat([Buffer.from([l.length]), Buffer.from(l)])), Buffer.from([0])]);
  const tail = Buffer.alloc(4); tail.writeUInt16BE(type, 0); tail.writeUInt16BE(1, 2);
  return Buffer.concat([head, labels, tail]);
}
const modPow = (b, e, m) => { let r = 1n; b %= m; while (e > 0n) { if (e & 1n) r = (r * b) % m; b = (b * b) % m; e >>= 1n; } return r; };
const modInv = (a, m) => { let [t, nt, r, nr] = [0n, 1n, m, a % m]; while (nr) { const q = r / nr; [t, nt] = [nt, t - q * nt]; [r, nr] = [nr, r - q * nr]; } return ((t % m) + m) % m; };

async function shieldServer(over = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "sh-"));
  let t = Date.UTC(2026, 11, 28, 12);
  const ed = crypto.generateKeyPairSync("ed25519");
  const asked = [];
  const s = createShield({
    root,
    now: () => t,
    who: (req) => { const h = req.headers.authorization ?? ""; return h.startsWith("Bearer ") ? h.slice(7) : null; },
    isAdmin: (id) => id === "admin",
    allowed: (id) => id !== "off",
    signText: (x) => crypto.sign(null, Buffer.from(x), ed.privateKey).toString("base64"),
    lists: async () => ["ads.example.com", "*.tracker.net", "scam-shop.top", "2:strong.example", "3:strict.example"],
    upstream: async (q) => { asked.push(question(q).name); const r = Buffer.from(q); r[2] |= 0x80; r[3] = 0x80; return r; },
    ...over,
  });
  await s.updateLists();
  const server = http.createServer((req, res) => { if (!s.handle(req, res)) { res.writeHead(404); res.end(); } });
  await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, p, body, headers = {}) => {
    const r = await fetch(base + p, { method, headers: { "content-type": "application/json", ...headers }, body: body ? JSON.stringify(body) : undefined });
    const type = r.headers.get("content-type") ?? "";
    return { status: r.status, body: type.includes("json") ? await r.json() : Buffer.from(await r.arrayBuffer()) };
  };
  return { s, base, call, asked, ed, tick: (ms) => { t += ms; }, done: () => { s.close(); server.close(); fs.rmSync(root, { recursive: true, force: true }); } };
}

/** The phone's side of a blind pass. */
async function getPass(x, who, day) {
  const keys = (await x.call("GET", "/shield/keys")).body.keys;
  const k = keys.find((y) => y.day === day);
  if (!k) { const r = await x.call("POST", "/shield/issue", { day, blinded: "AA==" }, { authorization: `Bearer ${who}` }); return { status: r.status }; }
  assert.ok(crypto.verify(null, Buffer.from(`peerx-shield-key|${k.day}|${k.n}|${k.e}`), x.ed.publicKey, Buffer.from(k.sig, "base64")), "the day's key is signed by the server");
  const n = bigOf(Buffer.from(k.n, "base64url")), e = bigOf(Buffer.from(k.e, "base64url"));
  const len = Buffer.from(k.n, "base64url").length;
  const pass = crypto.randomBytes(32);
  const h = bigOf(passHash(day, pass, len));
  const r = bigOf(crypto.randomBytes(len)) % n;
  const blinded = (h * modPow(r, e, n)) % n;
  const res = await x.call("POST", "/shield/issue", { day, blinded: bufOf(blinded, len).toString("base64") }, { authorization: `Bearer ${who}` });
  if (res.status !== 200) return { status: res.status, body: res.body };
  const s = (bigOf(Buffer.from(res.body.sig, "base64")) * modInv(r, n)) % n;
  return { status: 200, day, pass, sig: bufOf(s, len), blinded };
}

test("Shield: blind passes (the Pi never sees the pass it signs), blocking, Light and Private, limits, the grace period", async () => {
  const x = await shieldServer();
  try {
    const day = "20261228";
    const p = await getPass(x, "akhil", day);
    assert.equal(p.status, 200);
    // The Pi only ever saw the blinded value, which looks nothing like the pass or its hash.
    assert.notDeepEqual(bufOf(p.blinded, 256), passHash(day, p.pass, 256));
    // Issuing: signed in, never through Cloudflare, Shield on for the account, a few a day.
    assert.equal((await getPass(x, "off", day)).status, 403);
    assert.equal((await x.call("POST", "/shield/issue", { day }, { authorization: "Bearer akhil", "cf-ray": "x" })).status, 403);
    for (let i = 0; i < 7; i++) assert.equal((await getPass(x, "akhil", day)).status, 200);
    assert.equal((await getPass(x, "akhil", day)).status, 429, "8 a day");
    assert.equal((await getPass(x, "akhil", "20261231")).status, 400, "only today's or tomorrow's key");

    // Light: plain DNS over HTTPS.
    const light = (await x.call("POST", "/shield/redeem", { day, pass: p.pass.toString("base64"), sig: p.sig.toString("base64"), mode: "l" })).body;
    assert.ok(light.sid);
    const ask = async (sid, name, type = 1) => Buffer.from(await (await fetch(`${x.base}/q/${sid}`, { method: "POST", headers: { "content-type": "application/dns-message" }, body: dnsQuery(name, type) })).arrayBuffer());
    let a = await ask(light.sid, "ads.example.com");
    assert.equal(a.readUInt16BE(0), 0x1234, "same id");
    assert.equal(a.readUInt16BE(6), 1, "an answer");
    assert.deepEqual([...a.subarray(a.length - 4)], [0, 0, 0, 0], "0.0.0.0");
    a = await ask(light.sid, "deep.sub.tracker.net", 28);
    assert.deepEqual([...a.subarray(a.length - 16)], new Array(16).fill(0), ":: for a blocked name's sub-name");
    a = await ask(light.sid, "SCAM-SHOP.top", 65);
    assert.equal(a.readUInt16BE(6), 0, "nothing for other kinds");
    await ask(light.sid, "example.com");
    assert.deepEqual(x.asked, ["example.com"], "only clean names go out");
    await ask(light.sid, "example.com");
    assert.deepEqual(x.asked, ["example.com"], "the second time from the cache");
    assert.equal((await fetch(`${x.base}/q/nosuchsession0000000000`, { method: "POST", body: dnsQuery("a.com") })).status, 403);

    // Levels: Standard lets the bigger lists' names through; Strong and Strict don't.
    const isBlocked = async (sid, name) => { const r = await ask(sid, name); return r.length >= 4 && r.readUInt16BE(6) === 1 && r.subarray(r.length - 4).every((v) => v === 0); };
    assert.equal(await isBlocked(light.sid, "strong.example"), false);
    assert.equal((await x.call("POST", "/shield/level", { sid: light.sid, level: 2 })).body.level, 2);
    assert.equal(await isBlocked(light.sid, "strong.example"), true);
    assert.equal(await isBlocked(light.sid, "strict.example"), false);
    await x.call("POST", "/shield/level", { sid: light.sid, level: 3 });
    assert.equal(await isBlocked(light.sid, "strict.example"), true);
    assert.equal(await isBlocked(light.sid, "ads.example.com"), true);
    assert.equal((await x.call("POST", "/shield/level", { sid: "nope", level: 3 })).status, 403);
    await x.call("POST", "/shield/level", { sid: light.sid, level: 1 });

    // Private: an encrypted channel.
    const me = crypto.generateKeyPairSync("x25519");
    const myPub = Buffer.from(me.publicKey.export({ format: "jwk" }).x, "base64url");
    const priv = (await x.call("POST", "/shield/redeem", { day, pass: p.pass.toString("base64"), sig: p.sig.toString("base64"), mode: "p", pub: myPub.toString("base64") })).body;
    assert.ok(crypto.verify(null, Buffer.from(`peerx-shield-session|${priv.sid}|${priv.pub}|${myPub.toString("base64")}`), x.ed.publicKey, Buffer.from(priv.sig, "base64")));
    const shared = crypto.diffieHellman({ privateKey: me.privateKey, publicKey: crypto.createPublicKey({ key: { kty: "OKP", crv: "X25519", x: Buffer.from(priv.pub, "base64").toString("base64url") }, format: "jwk" }) });
    const key = Buffer.from(crypto.hkdfSync("sha256", shared, Buffer.concat([myPub, Buffer.from(priv.pub, "base64")]), Buffer.from("peerx-shield"), 32));
    const privateAsk = async (name) => {
      const iv = crypto.randomBytes(12);
      const c = crypto.createCipheriv("aes-256-gcm", key, iv); c.setAAD(Buffer.from("px-shield-q"));
      const blob = Buffer.concat([iv, c.update(dnsQuery(name)), c.final(), c.getAuthTag()]);
      const r = Buffer.from(await (await fetch(`${x.base}/shield/q`, { method: "POST", headers: { "x-sid": priv.sid }, body: blob })).arrayBuffer());
      const d = crypto.createDecipheriv("aes-256-gcm", key, r.subarray(0, 12)); d.setAAD(Buffer.from("px-shield-a")); d.setAuthTag(r.subarray(r.length - 16));
      const plain = Buffer.concat([d.update(r.subarray(12, r.length - 16)), d.final()]);
      return { blocked: plain[0] === 1, resp: plain.subarray(1) };
    };
    assert.equal((await privateAsk("ads.example.com")).blocked, true);
    assert.equal((await privateAsk("peerx.win")).blocked, false);
    // A forged pass doesn't work.
    const bad = Buffer.from(p.sig); bad[10] ^= 1;
    assert.equal((await x.call("POST", "/shield/redeem", { day, pass: p.pass.toString("base64"), sig: bad.toString("base64"), mode: "l" })).status, 403);
    // A pass is used by a few devices at most.
    for (let i = 0; i < 3; i++) await x.call("POST", "/shield/redeem", { day, pass: p.pass.toString("base64"), sig: p.sig.toString("base64"), mode: "l" });
    assert.equal((await x.call("POST", "/shield/redeem", { day, pass: p.pass.toString("base64"), sig: p.sig.toString("base64"), mode: "l" })).status, 429);

    // Admin: the allow list and the switch. No counts at all (build 103).
    const adm = (await x.call("GET", "/shield/admin", undefined, { authorization: "Bearer admin" })).body;
    assert.equal(adm.today, undefined);
    assert.equal(adm.days, undefined);
    assert.equal(JSON.stringify(adm).includes("example.com"), false, "no names kept");
    assert.equal((await x.call("GET", "/shield/admin", undefined, { authorization: "Bearer akhil" })).status, 403);
    await x.call("POST", "/shield/admin", { allow: ["ads.example.com"] }, { authorization: "Bearer admin" });
    assert.equal((await privateAsk("ads.example.com")).blocked, false, "allowed now");

    // Past its days: still answers (the internet never breaks), just no blocking.
    x.tick(3 * 86400_000);
    await x.call("POST", "/shield/admin", { allow: [] }, { authorization: "Bearer admin" });
    assert.equal((await privateAsk("ads.example.com")).blocked, false);
    // And after the grace period, gone.
    x.tick(8 * 86400_000);
    assert.equal((await fetch(`${x.base}/q/${light.sid}`, { method: "POST", body: dnsQuery("a.com") })).status, 403);
    // A pass older than three days can't be swapped any more.
    assert.equal((await x.call("POST", "/shield/redeem", { day, pass: p.pass.toString("base64"), sig: p.sig.toString("base64"), mode: "l" })).status, 403);
  } finally { x.done(); }
});

// ── Website ──
test("site worker: status works with the Pi off; its own 'down' page instead of Cloudflare's errors; everything else passes through", async () => {
  const realFetch = globalThis.fetch;
  try {
    const { default: worker } = await import("../deploy/site-worker.js");
    const html = { accept: "text/html" };
    // Pi answering.
    globalThis.fetch = async (u) => {
      const url = String(u.url ?? u);
      if (url.endsWith("/status")) return new Response(JSON.stringify({ chat: true, cloud: true, mail: false, shield: true, notice: "Back <soon>" }), { status: 200 });
      return new Response("from the pi", { status: 200 });
    };
    let r = await worker.fetch(new Request("https://status.peerx.win/", { headers: html }));
    let t = await r.text();
    assert.match(t, /Running/);
    assert.match(t, /Mail<\/span><span class="down">Down/);
    assert.ok(!t.includes("●") && !t.includes("dot"), "words, no dots");
    assert.match(t, /Back &lt;soon&gt;/, "notice escaped");
    r = await worker.fetch(new Request("https://cloud.peerx.win/web/x", { method: "POST", body: "x" }));
    assert.equal(await r.text(), "from the pi");
    // Pi off.
    globalThis.fetch = async () => { throw new Error("unreachable"); };
    r = await worker.fetch(new Request("https://status.peerx.win/", { headers: html }));
    assert.match(await r.text(), /Chat<\/span><span class="down">Down/);
    r = await worker.fetch(new Request("https://peerx.win/", { headers: html }));
    assert.equal(r.status, 503);
    t = await r.text();
    assert.match(t, /PeerX is down/);
    assert.ok(!/cloudflare/i.test(t));
    // Tunnel down (Cloudflare's 530/1033): ours instead.
    globalThis.fetch = async () => new Response("cloudflare error 1033", { status: 530 });
    r = await worker.fetch(new Request("https://mail.peerx.win/", { headers: html }));
    assert.match(await r.text(), /PeerX is down/);
    globalThis.fetch = async () => new Response("oops", { status: 500 });
    r = await worker.fetch(new Request("https://mail.peerx.win/", { headers: html }));
    assert.match(await r.text(), /Something went wrong/);
    // Not a page (the app's own calls): passed through as they are.
    r = await worker.fetch(new Request("https://cloud.peerx.win/web/x", { method: "POST" }));
    assert.equal(r.status, 500);
  } finally { globalThis.fetch = realFetch; }
});

test("pages on the Pi: the homepage (logo and buttons only), not found, what's running", async () => {
  const { homePage, notFoundPage, TESTFLIGHT } = require("../dist/webSite.js");
  for (const b of ["Cloud", "Mail", "Notes", "Calendar", "Passwords", "Status", "Android", "iPhone"]) assert.ok(homePage.includes(`>${b}</a>`), b);
  assert.ok(homePage.includes(TESTFLIGHT));
  assert.ok(!/<p[ >]/.test(homePage), "no paragraphs of text");
  assert.ok(!homePage.includes("<script"), "no scripts");
  assert.match(notFoundPage, /Not found/);
  const { edgeAllows } = require("../dist/edge.js");
  assert.equal(edgeAllows("peerx.win", "/"), "ok");
  assert.equal(edgeAllows("peerx.win", "/app/apk"), "ok");
  assert.equal(edgeAllows("peerx.win", "/cloud/files"), "no");
  assert.equal(edgeAllows("dns.peerx.win", "/shield/issue"), "no", "passes are only given out on the private road");
  assert.equal(edgeAllows("dns.peerx.win", "/shield/redeem"), "ok");
  assert.equal(edgeAllows("dns.peerx.win", "/shield/level"), "ok");
});
