// The encrypted wire against the real server process. Run: npm test
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const net = require("node:net");
const crypto = require("node:crypto");
const { spawn } = require("node:child_process");
const WebSocket = require("ws");

const X_SPKI = Buffer.from("302a300506032b656e032100", "hex");
const ED_SPKI = Buffer.from("302a300506032b6570032100", "hex");
const rawX = (k) => k.export({ format: "der", type: "spki" }).subarray(X_SPKI.length);
const xPub = (raw) => crypto.createPublicKey({ key: Buffer.concat([X_SPKI, raw]), format: "der", type: "spki" });

function nonce(dir, n) {
  const b = Buffer.alloc(12);
  Buffer.from(dir).copy(b, 0);
  b.writeBigUInt64BE(BigInt(n), 4);
  return b;
}
function seal(key, dir, n, plain) {
  const c = crypto.createCipheriv("aes-256-gcm", key, nonce(dir, n));
  return Buffer.concat([c.update(plain), c.final(), c.getAuthTag()]);
}
function open(key, dir, n, frame) {
  const d = crypto.createDecipheriv("aes-256-gcm", key, nonce(dir, n));
  d.setAuthTag(frame.subarray(frame.length - 16));
  return Buffer.concat([d.update(frame.subarray(0, frame.length - 16)), d.final()]);
}
const C2S = [0x43, 0x32, 0x53, 0x00], S2C = [0x53, 0x32, 0x43, 0x00];

async function freePort() {
  const s = net.createServer();
  await new Promise((r) => s.listen(0, "127.0.0.1", r));
  const p = s.address().port;
  await new Promise((r) => s.close(r));
  return p;
}

let relay, port, dir;
test.before(async () => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), "wire-"));
  port = await freePort();
  relay = spawn("node", [path.join(__dirname, "../dist/server.js")], {
    env: { ...process.env, PORT: String(port), STATE_FILE: path.join(dir, "state.json"), CLOUD: "off", PZ_MIN_FREE_MB: "1" },
    stdio: "ignore",
  });
  for (let i = 0; i < 100; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${port}/health`);
      if (r.ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error("relay never came up");
});
test.after(() => {
  relay.kill();
  fs.rmSync(dir, { recursive: true, force: true });
});

/** Opens a v2 connection the way the app does. */
function connectWire({ headers = {}, tamperAt = -1 } = {}) {
  return new Promise((resolve, reject) => {
    const eC = crypto.generateKeyPairSync("x25519");
    const eCraw = rawX(eC.publicKey);
    const ws = new WebSocket(`ws://127.0.0.1:${port}/?pxw=2&e=${eCraw.toString("base64url")}`, { headers });
    const got = [];
    let keys = null, inN = 0, outN = 0, first = true;
    const api = {
      ws, got,
      send(obj) {
        let frame = seal(keys.c2s, C2S, outN++, Buffer.from(JSON.stringify(obj)));
        if (tamperAt === outN - 1) { frame = Buffer.from(frame); frame[3] ^= 1; }
        ws.send(frame);
      },
      next: () => new Promise((res) => { const t = setInterval(() => { if (got.length) { clearInterval(t); res(got.shift()); } }, 5); }),
      closed: new Promise((res) => ws.on("close", (code) => res(code))),
    };
    ws.on("message", (data, isBinary) => {
      if (first) {
        first = false;
        assert.equal(isBinary, false, "the hello comes in the clear");
        const m = JSON.parse(data.toString());
        assert.equal(m.type, "wire");
        const eS = Buffer.from(m.e, "base64");
        const pub = crypto.createPublicKey({ key: Buffer.concat([ED_SPKI, Buffer.from(m.serverId, "base64")]), format: "der", type: "spki" });
        const ok = crypto.verify(null, Buffer.from(`peerx-wire-v2|${eCraw.toString("base64")}|${m.e}`), pub, Buffer.from(m.sig, "base64"));
        if (!ok) return reject(new Error("bad server signature"));
        const shared = crypto.diffieHellman({ privateKey: eC.privateKey, publicKey: xPub(eS) });
        const k = Buffer.from(crypto.hkdfSync("sha256", shared, Buffer.concat([eCraw, eS]), "peerx-wire-v2", 64));
        keys = { c2s: k.subarray(0, 32), s2c: k.subarray(32, 64) };
        api.serverId = m.serverId;
        return resolve(api);
      }
      assert.equal(isBinary, true, "everything after the hello is encrypted");
      got.push(JSON.parse(open(keys.s2c, S2C, inN++, data).toString()));
    });
    ws.on("error", reject);
  });
}

function handshake(api, challenge, deviceId = "dev-" + crypto.randomBytes(8).toString("hex")) {
  const dk = crypto.generateKeyPairSync("x25519");
  const dh = crypto.diffieHellman({ privateKey: dk.privateKey, publicKey: xPub(Buffer.from(challenge.serverKey, "base64")) });
  const proof = crypto.createHmac("sha256", dh).update(`peerx-auth-v1|${challenge.nonce}|${deviceId}`).digest("base64");
  api.send({ type: "handshake", from: deviceId, messageId: "h1", sentAt: Date.now(), publicKey: rawX(dk.publicKey).toString("base64"), proof, contacts: [] });
  return deviceId;
}

test("an encrypted connection logs in and talks", async () => {
  const a = await connectWire();
  const ch = await a.next();
  assert.equal(ch.type, "challenge");
  handshake(a, ch);
  const ack = await a.next();
  assert.equal(ack.type, "ack");
  a.send({ type: "ping", from: "x", messageId: "p1", sentAt: Date.now() });
  const pong = await a.next();
  assert.equal(pong.type, "pong");
  a.ws.close();
});

test("a tampered frame ends the connection", async () => {
  const a = await connectWire({ tamperAt: 0 });
  const ch = await a.next();
  handshake(a, ch);
  assert.equal(await a.closed, 4400);
});

test("through Cloudflare: plain logins are refused, encrypted ones work", async () => {
  // Plain, as an old app would.
  const plain = new WebSocket(`ws://127.0.0.1:${port}/`, { headers: { "cf-ray": "test" } });
  const ch = await new Promise((r) => plain.once("message", (d) => r(JSON.parse(d.toString()))));
  assert.equal(ch.type, "challenge", "a probe still sees who the server is");
  const dk = crypto.generateKeyPairSync("x25519");
  const dh = crypto.diffieHellman({ privateKey: dk.privateKey, publicKey: xPub(Buffer.from(ch.serverKey, "base64")) });
  plain.send(JSON.stringify({ type: "handshake", from: "dev-plain-12345", messageId: "h", sentAt: Date.now(), publicKey: rawX(dk.publicKey).toString("base64"), proof: crypto.createHmac("sha256", dh).update(`peerx-auth-v1|${ch.nonce}|dev-plain-12345`).digest("base64"), contacts: [] }));
  const closed = await new Promise((r) => plain.on("close", (code) => r(code)));
  assert.notEqual(closed, 1000);
  // Encrypted through the same edge: fine.
  const a = await connectWire({ headers: { "cf-ray": "test" } });
  handshake(a, await a.next());
  assert.equal((await a.next()).type, "ack");
  a.ws.close();
});

test("through Cloudflare, private web requests are refused; shared links are not", async () => {
  const cf = { "cf-ray": "test" };
  assert.equal((await fetch(`http://127.0.0.1:${port}/pz/me`, { headers: cf })).status, 403);
  assert.equal((await fetch(`http://127.0.0.1:${port}/cloud/files`, { headers: cf })).status, 403);
  assert.notEqual((await fetch(`http://127.0.0.1:${port}/cloud/l/abcdefghijklmnop`, { headers: cf })).status, 403);
  assert.equal((await fetch(`http://127.0.0.1:${port}/health`, { headers: cf })).status, 200);
});

test("the 'also lives at' notice reaches phones, signed by the server", async () => {
  const r = spawn("node", [path.join(__dirname, "../dist/migrate.js"), "alias", "wss://relay.example.win"], { env: { ...process.env, STATE_FILE: path.join(dir, "state.json") } });
  await new Promise((res) => r.on("close", res));
  const a = await connectWire();
  handshake(a, await a.next());
  assert.equal((await a.next()).type, "ack");
  const n = await a.next();
  assert.equal(n.type, "migrate");
  const p = JSON.parse(n.payload);
  assert.equal(p.m, "alias");
  assert.equal(p.u, "wss://relay.example.win");
  assert.equal(p.k, a.serverId);
  const pub = crypto.createPublicKey({ key: Buffer.concat([ED_SPKI, Buffer.from(a.serverId, "base64")]), format: "der", type: "spki" });
  assert.ok(crypto.verify(null, Buffer.from(n.payload), pub, Buffer.from(n.sig, "base64")));
  a.ws.close();
});
