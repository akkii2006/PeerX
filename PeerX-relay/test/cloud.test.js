// Run: npm test   (builds first)
const test = require("node:test");
const assert = require("node:assert");
const http = require("node:http");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const { createCloud } = require("../dist/cloud.js");
const { cloudCore } = require("../dist/cloudWeb.js");

const MB = 1024 * 1024;

function keyPair() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync("ed25519");
  const pub = Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64");
  const hex = crypto.createHash("sha256").update(Buffer.from(pub, "base64")).digest("hex").slice(0, 20);
  const id = "PeerX-" + hex;
  const sign = (text) => crypto.sign(null, Buffer.from(text, "utf8"), privateKey).toString("base64");
  return { pub, id, legacyId: "c-" + hex, sign };
}

function seal(key, plain) {
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv("aes-256-gcm", key, iv);
  const ct = Buffer.concat([c.update(plain), c.final()]);
  return Buffer.concat([iv, ct, c.getAuthTag()]);
}

async function start(opts = {}, root = fs.mkdtempSync(path.join(os.tmpdir(), "cloud-"))) {
  const cloud = createCloud({ root, requireMount: false, capacity: 1024 * MB, reserve: 0, ...opts });
  const server = http.createServer((req, res) => {
    if (!cloud.handle(req, res)) { res.writeHead(404); res.end(); }
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, p, body, token, raw) => {
    const headers = {};
    if (token) headers.authorization = `Bearer ${token}`;
    let data;
    if (raw) { data = raw; headers["content-type"] = "application/octet-stream"; }
    else if (body !== undefined) { data = JSON.stringify(body); headers["content-type"] = "application/json"; }
    const r = await fetch(base + p, { method, headers, body: data });
    const type = r.headers.get("content-type") ?? "";
    const out = type.includes("json") ? await r.json() : Buffer.from(await r.arrayBuffer());
    return { status: r.status, body: out };
  };
  const register = async (k, code = "") => {
    const at = Date.now();
    return call("POST", "/cloud/register", { pub: k.pub, code, at, sig: k.sign(`peerx-cloud-register|${k.pub}|${code.toUpperCase().replace(/[^0-9A-Z]/g, "")}|${at}`) });
  };
  const login = async (k) => {
    const { body } = await call("POST", "/cloud/challenge", { id: k.id });
    return call("POST", "/cloud/login", { id: k.id, nonce: body.nonce, sig: k.sign(`peerx-cloud-login|${k.id}|${body.nonce}`) });
  };
  const done = () => { cloud.close(); server.close(); fs.rmSync(root, { recursive: true, force: true }); };
  return { root, call, register, login, done, cloud };
}

test("first account needs no code and is the admin; everyone after needs one", async () => {
  const c = await start();
  try {
    assert.equal((await c.call("GET", "/cloud/setup")).body.open, true);
    const me = keyPair();
    const r = await c.register(me);
    assert.equal(r.status, 200);
    assert.equal(r.body.id, me.id);
    assert.equal(r.body.admin, true);
    assert.equal((await c.call("GET", "/cloud/setup")).body.open, false);
    const stranger = keyPair();
    assert.equal((await c.register(stranger)).status, 403, "no code, no account");
    assert.equal((await c.register(stranger, "AAAA-BBBB")).status, 403, "made-up code");
  } finally { c.done(); }
});

test("invites: amounts can't go past the drive, and each works once", async () => {
  const c = await start();
  try {
    const me = keyPair();
    const t = (await c.register(me)).body.token;
    // 1024 MB drive, admin got min(5 GB, 1024 MB) = everything.
    let ov = (await c.call("GET", "/cloud/admin", undefined, t)).body;
    assert.equal(ov.left, 0);
    assert.equal((await c.call("POST", "/cloud/admin/invite", { quota: 200 * MB }, t)).status, 403);
    // Give myself less, so there is room to give.
    assert.equal((await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 300 * MB }, t)).status, 200);
    ov = (await c.call("GET", "/cloud/admin", undefined, t)).body;
    assert.equal(ov.left, 724 * MB);
    assert.equal((await c.call("POST", "/cloud/admin/invite", { quota: 800 * MB }, t)).status, 403, "more than left");
    const inv = (await c.call("POST", "/cloud/admin/invite", { quota: 500 * MB }, t)).body;
    assert.match(inv.code, /^[0-9A-Z]{4}-[0-9A-Z]{4}$/);
    ov = (await c.call("GET", "/cloud/admin", undefined, t)).body;
    assert.equal(ov.left, 224 * MB, "an unused code holds its space");
    assert.deepEqual((await c.call("POST", "/cloud/invite/check", { code: inv.code.toLowerCase() })).body, { ok: true, quota: 500 * MB, expires: inv.expires });
    const friend = keyPair();
    const r = await c.register(friend, inv.code);
    assert.equal(r.status, 200);
    assert.equal(r.body.quota, 500 * MB);
    assert.equal(r.body.admin, false);
    const again = keyPair();
    assert.equal((await c.register(again, inv.code)).status, 403, "used once");
    assert.equal((await c.call("POST", "/cloud/invite/check", { code: inv.code })).body.ok, false);
    // Only the admin sees and does admin things.
    const ft = r.body.token;
    assert.equal((await c.call("GET", "/cloud/admin", undefined, ft)).status, 403);
    assert.equal((await c.call("POST", "/cloud/admin/invite", { quota: 100 * MB }, ft)).status, 403);
    // A cancelled code gives its space back.
    const inv2 = (await c.call("POST", "/cloud/admin/invite", { quota: 200 * MB }, t)).body;
    assert.equal((await c.call("GET", "/cloud/admin", undefined, t)).body.left, 24 * MB);
    await c.call("POST", "/cloud/admin/invite/cancel", { code: inv2.code }, t);
    assert.equal((await c.call("GET", "/cloud/admin", undefined, t)).body.left, 224 * MB);
    assert.equal((await c.register(keyPair(), inv2.code)).status, 403);
  } finally { c.done(); }
});

test("logging in needs the right key", async () => {
  const c = await start();
  try {
    const me = keyPair();
    await c.register(me);
    const ok = await c.login(me);
    assert.equal(ok.status, 200);
    assert.ok(ok.body.token);
    const thief = keyPair();
    const { body } = await c.call("POST", "/cloud/challenge", { id: me.id });
    const bad = await c.call("POST", "/cloud/login", { id: me.id, nonce: body.nonce, sig: thief.sign(`peerx-cloud-login|${me.id}|${body.nonce}`) });
    assert.equal(bad.status, 403);
    // A challenge works once.
    const again = await c.call("POST", "/cloud/login", { id: me.id, nonce: body.nonce, sig: me.sign(`peerx-cloud-login|${me.id}|${body.nonce}`) });
    assert.equal(again.status, 403);
    assert.equal((await c.call("GET", "/cloud/files", undefined, "nope.1.x")).status, 401);
  } finally { c.done(); }
});

test("upload in pieces, download the same bytes, and the limit holds", async () => {
  const c = await start();
  try {
    const me = keyPair();
    const t = (await c.register(me)).body.token;
    await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 200 * MB }, t);
    const pieces = [crypto.randomBytes(1000), crypto.randomBytes(1000), crypto.randomBytes(77)];
    const size = pieces.reduce((a, p) => a + p.length, 0);
    const f = (await c.call("POST", "/cloud/files", { size, chunks: 3, meta: "M" }, t)).body;
    assert.ok(f.id);
    assert.equal((await c.call("POST", `/cloud/files/${f.id}/done`, {}, t)).status, 409, "nothing uploaded yet");
    assert.equal((await c.call("PUT", `/cloud/files/${f.id}/c/0`, undefined, t, pieces[0])).status, 200);
    let list = (await c.call("GET", "/cloud/files", undefined, t)).body;
    assert.equal(list.files[0].have, "100", "it knows which pieces are in");
    assert.equal(list.used, size, "the space is held as soon as it starts");
    assert.equal((await c.call("PUT", `/cloud/files/${f.id}/c/1`, undefined, t, pieces[1])).status, 200);
    // A piece that would go past the declared size is refused.
    assert.equal((await c.call("PUT", `/cloud/files/${f.id}/c/2`, undefined, t, crypto.randomBytes(500))).status, 413);
    // Re-sending a piece (a retry) is fine.
    assert.equal((await c.call("PUT", `/cloud/files/${f.id}/c/1`, undefined, t, pieces[1])).status, 200);
    assert.equal((await c.call("PUT", `/cloud/files/${f.id}/c/2`, undefined, t, pieces[2])).status, 200);
    assert.equal((await c.call("POST", `/cloud/files/${f.id}/done`, {}, t)).status, 200);
    for (let i = 0; i < 3; i++) {
      const got = (await c.call("GET", `/cloud/files/${f.id}/c/${i}`, undefined, t)).body;
      assert.ok(Buffer.compare(got, pieces[i]) === 0, `piece ${i} comes back the same`);
    }
    // Someone else can't read it.
    const other = await c.call("POST", "/cloud/admin/invite", { quota: 100 * MB }, t);
    const o = await c.register(keyPair(), other.body.code);
    assert.equal((await c.call("GET", `/cloud/files/${f.id}/c/0`, undefined, o.body.token)).status, 404);
    // Over the limit is refused up front.
    assert.equal((await c.call("POST", "/cloud/files", { size: 300 * MB, chunks: 80, meta: "M" }, t)).status, 403);
    // Deleting gives the space back.
    await c.call("POST", `/cloud/files/${f.id}/delete`, {}, t);
    list = (await c.call("GET", "/cloud/files", undefined, t)).body;
    assert.equal(list.files.length, 0);
    assert.equal(list.used, 0);
    assert.equal(fs.existsSync(path.join(c.root, "files", me.id, f.id)), false, "gone from the drive");
  } finally { c.done(); }
});

test("lowering someone's storage below what they use is refused", async () => {
  const c = await start();
  try {
    const me = keyPair();
    const t = (await c.register(me)).body.token;
    await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 300 * MB }, t);
    await c.call("POST", "/cloud/files", { size: 250 * MB, chunks: 63, meta: "M" }, t);
    assert.equal((await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 200 * MB }, t)).status, 403);
    assert.equal((await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 260 * MB }, t)).status, 200);
  } finally { c.done(); }
});

test("shared links: open, count, expire, run out, turn off", async () => {
  let now = Date.now();
  const c = await start({ now: () => now });
  try {
    const me = keyPair();
    const t = (await c.register(me)).body.token;
    const piece = crypto.randomBytes(100);
    const f = (await c.call("POST", "/cloud/files", { size: 100, chunks: 1, meta: "M" }, t)).body;
    assert.equal((await c.call("POST", "/cloud/links", { file: f.id, expires: 0, max: 0, lmeta: "L" }, t)).status, 400, "not uploaded yet");
    await c.call("PUT", `/cloud/files/${f.id}/c/0`, undefined, t, piece);
    await c.call("POST", `/cloud/files/${f.id}/done`, {}, t);
    const l = (await c.call("POST", "/cloud/links", { file: f.id, expires: now + 3600_000, max: 2, lmeta: "L" }, t)).body;
    assert.match(l.id, /^[A-Za-z0-9_-]{16}$/);
    const info = await c.call("GET", `/cloud/l/${l.id}`);
    assert.deepEqual(info.body, { size: 100, chunks: 1, lmeta: "L" });
    assert.ok(Buffer.compare((await c.call("GET", `/cloud/l/${l.id}/c/0`)).body, piece) === 0);
    await c.call("GET", `/cloud/l/${l.id}/c/0`);
    assert.equal((await c.call("GET", `/cloud/l/${l.id}`)).status, 410, "two downloads, used up");
    assert.equal((await c.call("GET", "/cloud/links", undefined, t)).body.links[0].downloads, 2);
    const l2 = (await c.call("POST", "/cloud/links", { file: f.id, expires: now + 1000, max: 0, lmeta: "L" }, t)).body;
    now += 2000;
    assert.equal((await c.call("GET", `/cloud/l/${l2.id}`)).status, 410, "expired");
    const l3 = (await c.call("POST", "/cloud/links", { file: f.id, expires: 0, max: 0, lmeta: "L" }, t)).body;
    assert.equal((await c.call("GET", `/cloud/l/${l3.id}`)).status, 200);
    await c.call("POST", "/cloud/admin/links", { id: me.id, off: true }, t);
    assert.equal((await c.call("GET", `/cloud/l/${l3.id}`)).status, 404, "turned off by the admin");
    await c.call("POST", "/cloud/admin/links", { id: me.id, off: false }, t);
    await c.call("POST", `/cloud/links/${l3.id}/delete`, {}, t);
    assert.equal((await c.call("GET", `/cloud/l/${l3.id}`)).status, 404, "turned off by the owner");
    const l4 = (await c.call("POST", "/cloud/links", { file: f.id, expires: 0, max: 0, lmeta: "L" }, t)).body;
    await c.call("POST", `/cloud/files/${f.id}/delete`, {}, t);
    assert.equal((await c.call("GET", `/cloud/l/${l4.id}`)).status, 404, "file deleted, link gone");
    const page = await c.call("GET", `/s/${l4.id}`);
    assert.equal(page.status, 200);
    assert.ok(page.body.toString().includes("Decrypted in your browser"));
  } finally { c.done(); }
});

test("no tracking: unused accounts stay, nothing says when they were used or which invite brought them", async () => {
  let now = Date.now();
  const c = await start({ now: () => now });
  try {
    const me = keyPair();
    const t = (await c.register(me)).body.token;
    await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 100 * MB }, t);
    const inv = (await c.call("POST", "/cloud/admin/invite", { quota: 100 * MB }, t)).body;
    const friend = keyPair();
    const r = await c.register(friend, inv.code);
    assert.equal(r.body.deleteAt, undefined);
    assert.equal(r.body.lastActive, undefined);
    now += 400 * 86400_000;
    c.cloud.purge();
    const ov = (await c.call("GET", "/cloud/admin", undefined, (await c.login(me)).body.token)).body;
    assert.deepEqual(ov.people.map((p) => p.id).sort(), [me.id, friend.id].sort(), "nobody is removed for not using it");
    for (const p of ov.people) {
      assert.equal(p.lastActive, undefined);
      assert.equal(p.code, undefined);
    }
    const used = ov.invites.find((i) => i.code === inv.code);
    assert.equal(used.used, true);
    assert.equal(used.usedBy, undefined, "only that it was used, not by whom");
    c.cloud.flush();
    const saved = fs.readFileSync(path.join(c.root, "cloud.json"), "utf8");
    assert.ok(!saved.includes("lastActive") && !saved.includes("usedBy") && !saved.includes(friend.id + '"}'), "nothing on disk either");
  } finally { c.done(); }
});

test("old tracking left by an earlier server is wiped when it starts", async () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "cloudold-"));
  const k = keyPair();
  fs.writeFileSync(path.join(root, "cloud.json"), JSON.stringify({
    admin: k.id,
    accounts: { [k.id]: { pub: k.pub, quota: 5 * MB, used: 0, at: 1, lastActive: 123, code: "ABCD" } },
    files: {}, links: {}, shorts: {},
    invites: { WXYZ: { quota: MB, at: 1, expires: 2, usedBy: k.id } },
    shares: { s: { owner: k.id, at: 1, meta: "", members: { "m-x": { secret: "s", at: 1, lastActive: 5, web: false } }, invites: {} } },
  }));
  const c = await start({}, root);
  try {
    await c.login(k);
    c.cloud.flush();
    const saved = JSON.parse(fs.readFileSync(path.join(root, "cloud.json"), "utf8"));
    assert.equal(saved.accounts[k.id].lastActive, undefined);
    assert.equal(saved.accounts[k.id].code, undefined);
    assert.equal(saved.invites.WXYZ.usedBy, undefined);
    assert.equal(saved.invites.WXYZ.used, true);
    assert.equal(saved.shares.s.members["m-x"].lastActive, undefined);
  } finally { c.done(); }
});

test("an account deleting itself wipes its files", async () => {
  const c = await start();
  try {
    const me = keyPair();
    const t = (await c.register(me)).body.token;
    await c.call("POST", "/cloud/admin/quota", { id: me.id, quota: 100 * MB }, t);
    const inv = (await c.call("POST", "/cloud/admin/invite", { quota: 100 * MB }, t)).body;
    const friend = keyPair();
    const ft = (await c.register(friend, inv.code)).body.token;
    const f = (await c.call("POST", "/cloud/files", { size: 50, chunks: 1, meta: "M" }, ft)).body;
    await c.call("PUT", `/cloud/files/${f.id}/c/0`, undefined, ft, crypto.randomBytes(50));
    assert.equal(fs.existsSync(path.join(c.root, "files", friend.id)), true);
    assert.equal((await c.call("POST", "/cloud/account/delete", {}, ft)).status, 200);
    assert.equal(fs.existsSync(path.join(c.root, "files", friend.id)), false);
    assert.equal((await c.login(friend)).status, 403);
    // The admin can't leave others stranded.
    await c.register(keyPair(), (await c.call("POST", "/cloud/admin/invite", { quota: 100 * MB }, t)).body.code);
    assert.equal((await c.call("POST", "/cloud/account/delete", {}, t)).status, 403);
  } finally { c.done(); }
});

test("without its drive mounted, Cloud Storage refuses everything", async () => {
  const c = await start({ requireMount: true });
  try {
    const r = await c.call("GET", "/cloud/setup");
    assert.equal(r.status, 503);
    assert.equal(fs.existsSync(path.join(c.root, "files")), false, "nothing written to the wrong disk");
  } finally { c.done(); }
});

test("the link page decrypts what the phone encrypted, with and without a password", async () => {
  const core = new Function(`${cloudCore}; return { pxFileKey, pxMeta, pxPiece };`)();
  const fileKey = crypto.randomBytes(32);
  const lmeta = seal(fileKey, Buffer.from(JSON.stringify({ n: "beach.jpg", m: "image/jpeg", s: 5 }))).toString("base64");
  const piece = seal(fileKey, Buffer.from("hello"));
  const k = await core.pxFileKey(`#k=${fileKey.toString("base64url")}`);
  assert.deepEqual((await core.pxMeta(k, lmeta)), { n: "beach.jpg", m: "image/jpeg", s: 5 });
  assert.equal(Buffer.from(await core.pxPiece(k, new Uint8Array(piece))).toString(), "hello");
  // With a password.
  const salt = crypto.randomBytes(16);
  const wrapKey = crypto.pbkdf2Sync("tiger", salt, 100000, 32, "sha256");
  const frag = `#p=${salt.toString("base64url")}.${seal(wrapKey, fileKey).toString("base64url")}`;
  await assert.rejects(core.pxFileKey(frag, ""), /password/);
  await assert.rejects(core.pxFileKey(frag, "lion"), /badpassword/);
  assert.deepEqual(Buffer.from(await core.pxFileKey(frag, "tiger")), fileKey);
  // A tampered piece is refused.
  piece[20] ^= 1;
  await assert.rejects(core.pxPiece(k, new Uint8Array(piece)));
});

// The link page itself, run against a pretend browser.
async function runPage({ mime, name, body, password = "" }) {
  const { linkPage } = require("../dist/cloudWeb.js");
  const js = linkPage.split("<script>")[1].split("</script>")[0];
  const fileKey = crypto.randomBytes(32);
  const lmeta = seal(fileKey, Buffer.from(JSON.stringify({ n: name, m: mime, s: body.length }))).toString("base64");
  const piece = seal(fileKey, body);
  const els = {};
  const el = (id) => (els[id] ??= { id, style: {}, textContent: "", className: "", innerHTML: "", disabled: false, children: [], appendChild(c) { this.children.push(c); }, onclick: null, onkeydown: null, value: "" });
  let navigated = null, created = null, listeners = {};
  const document = {
    getElementById: el,
    createElement: (tag) => ({ tag, style: {}, click() {}, remove() {} }),
    body: { appendChild() {} },
    addEventListener: (ev, fn) => (listeners[ev] = fn),
  };
  const location = {
    pathname: "/s/abcdefghijklmnop",
    hash: `#k=${fileKey.toString("base64url")}`,
    set href(v) { navigated = v; },
  };
  const fetch = async (p) => {
    if (p.endsWith("/c/0")) return { ok: true, arrayBuffer: async () => piece.buffer.slice(piece.byteOffset, piece.byteOffset + piece.length) };
    return { ok: true, json: async () => ({ size: piece.length, chunks: 1, lmeta }) };
  };
  const URLx = { createObjectURL: (blob) => (created = blob, "blob:fake") };
  const run = new Function("document", "location", "fetch", "URL", "Blob", "atob", "crypto", "TextEncoder", "TextDecoder", "URLSearchParams", js);
  run(document, location, fetch, URLx, Blob, atob, globalThis.crypto, TextEncoder, TextDecoder, URLSearchParams);
  listeners.DOMContentLoaded();
  for (let i = 0; i < 100 && !navigated && !(els.view && els.view.children.length); i++) await new Promise((r) => setTimeout(r, 10));
  return { els, navigated, created };
}

test("a shared PDF opens straight in the browser's viewer", async () => {
  const r = await runPage({ mime: "application/pdf", name: "resume.pdf", body: Buffer.from("%PDF-1.4 hello") });
  assert.equal(r.navigated, "blob:fake", "the tab goes to the PDF itself");
  assert.equal(Buffer.from(await r.created.arrayBuffer()).toString(), "%PDF-1.4 hello");
  assert.equal(r.els.spin.style.display, "block", "a spinning wheel while it decrypts");
});

test("a shared photo shows on the page, other files just decrypt", async () => {
  const r = await runPage({ mime: "image/jpeg", name: "beach.jpg", body: Buffer.from("jpegbytes") });
  assert.equal(r.navigated, null);
  assert.equal(r.els.view.children[0].tag, "img");
  assert.notEqual(r.els.spin.style.display, "block", "no wheel for photos");
});

test("the page is pink, and made by Mistyoz AI", () => {
  const { linkPage } = require("../dist/cloudWeb.js");
  assert.ok(linkPage.includes("#ff5c9a"));
  assert.ok(!linkPage.includes("#30d158"));
  assert.ok(linkPage.includes('href="https://mistyoz.com" target="_blank" rel="noopener noreferrer"'));
  assert.ok(linkPage.includes("By <a"));
});
