// Build 88: the admin's "download the new version now" for Android phones.
const test = require("node:test");
const assert = require("node:assert");
const http = require("node:http");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const { createCloud } = require("../dist/cloud.js");

function keyPair() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync("ed25519");
  const pub = Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64");
  const hex = crypto.createHash("sha256").update(Buffer.from(pub, "base64")).digest("hex").slice(0, 20);
  return { pub, id: "PeerX-" + hex, sign: (t) => crypto.sign(null, Buffer.from(t), privateKey).toString("base64") };
}

test("only the admin can ask Android phones to download, and not too often", async () => {
  let asked = 0;
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "pu88-"));
  const cloud = createCloud({ root, requireMount: false, capacity: 8 * (1 << 30), reserve: 0, pushUpdate: () => { asked++; return 7; } });
  const server = http.createServer((req, res) => { if (!cloud.handle(req, res)) { res.writeHead(404); res.end(); } });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (p, body, token) => {
    const r = await fetch(base + p, { method: "POST", headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) }, body: JSON.stringify(body) });
    return { status: r.status, body: await r.json() };
  };
  const reg = async (k, code = "") => {
    const at = Date.now();
    return call("/cloud/register", { pub: k.pub, code, at, sig: k.sign(`peerx-cloud-register|${k.pub}|${code}|${at}`) });
  };
  try {
    const admin = keyPair();
    const a = await reg(admin);
    assert.equal(a.status, 200);
    const inv = await call("/cloud/admin/invite", { quota: 1 << 30 }, a.body.token);
    assert.equal(inv.status, 200, JSON.stringify(inv.body));
    const other = keyPair();
    const o = await reg(other, inv.body.code.toUpperCase().replace(/[^0-9A-Z]/g, ""));
    assert.equal(o.status, 200);
    assert.equal((await call("/cloud/admin/pushupdate", {}, o.body.token)).status, 403);
    assert.equal((await call("/cloud/admin/pushupdate", {})).status, 401);
    const ok = await call("/cloud/admin/pushupdate", {}, a.body.token);
    assert.equal(ok.status, 200);
    assert.equal(ok.body.sent, 7);
    await call("/cloud/admin/pushupdate", {}, a.body.token);
    await call("/cloud/admin/pushupdate", {}, a.body.token);
    assert.equal((await call("/cloud/admin/pushupdate", {}, a.body.token)).status, 429);
    assert.equal(asked, 3);
  } finally {
    cloud.close();
    server.close();
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("a picture note kept for someone offline isn't replaced by a later quiet note", () => {
  process.env.STATE_FILE = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "q88-")), "state.json");
  const { enqueue, drainQueue } = require("../dist/presence.js");
  const to = "f".repeat(32), from = "e".repeat(32);
  const at = Date.now();
  enqueue(to, { envelope: { type: "message", from, to, messageId: "pic", quiet: true, payload: "p" }, queuedAt: at });
  enqueue(to, { envelope: { type: "message", from, to, messageId: "seen1", silent: true, payload: "s" }, queuedAt: at });
  enqueue(to, { envelope: { type: "message", from, to, messageId: "seen2", silent: true, payload: "s" }, queuedAt: at });
  const got = drainQueue(to).map((m) => m.envelope.messageId);
  assert.deepEqual(got, ["pic", "seen2"]);
});
