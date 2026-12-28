// Build 82: PeerX- IDs, the drive check, shared folders, short links, chat links.
const test = require("node:test");
const assert = require("node:assert");
const http = require("node:http");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const { WebSocketServer, WebSocket } = require("ws");
const { createCloud } = require("../dist/cloud.js");
const { createChatLinks } = require("../dist/chatlink.js");
const { cloudCore, shortCore, folderCore } = require("../dist/cloudWeb.js");

const MB = 1024 * 1024;

function keyPair() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync("ed25519");
  const pub = Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64");
  const hex = crypto.createHash("sha256").update(Buffer.from(pub, "base64")).digest("hex").slice(0, 20);
  const sign = (text) => crypto.sign(null, Buffer.from(text, "utf8"), privateKey).toString("base64");
  return { pub, id: "PeerX-" + hex, legacyId: "c-" + hex, sign };
}

function seal(key, plain) {
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv("aes-256-gcm", key, iv);
  const ct = Buffer.concat([c.update(plain), c.final()]);
  return Buffer.concat([iv, ct, c.getAuthTag()]);
}

async function start(opts = {}, root = fs.mkdtempSync(path.join(os.tmpdir(), "cloud82-"))) {
  const cloud = createCloud({ root, requireMount: false, capacity: 1024 * MB, reserve: 0, ...opts });
  const server = http.createServer((req, res) => {
    if (!cloud.handle(req, res)) { res.writeHead(404); res.end(); }
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, p, body, auth, raw) => {
    const headers = {};
    if (auth) headers.authorization = auth.includes(" ") ? auth : `Bearer ${auth}`;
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
  const login = async (k, id = k.id) => {
    const { body } = await call("POST", "/cloud/challenge", { id });
    return call("POST", "/cloud/login", { id, nonce: body.nonce, sig: k.sign(`peerx-cloud-login|${id}|${body.nonce}`) });
  };
  const done = () => { cloud.close(); server.close(); fs.rmSync(root, { recursive: true, force: true }); };
  return { root, base, call, register, login, done, cloud };
}

test("new Cloud IDs start PeerX-; old c- IDs are moved over and still log in", async () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "cloud82-"));
  const k = keyPair();
  // A drive from build 81: an account, a file and its folder under the old ID.
  fs.mkdirSync(path.join(root, "files", k.legacyId, "AAAAAAAAAAAAAAAAAAAAAA"), { recursive: true });
  fs.writeFileSync(path.join(root, "files", k.legacyId, "AAAAAAAAAAAAAAAAAAAAAA", "0"), "x");
  fs.writeFileSync(path.join(root, "cloud.json"), JSON.stringify({
    admin: k.legacyId,
    accounts: { [k.legacyId]: { pub: k.pub, quota: 5 * MB, used: 1, at: 1 } },
    files: { AAAAAAAAAAAAAAAAAAAAAA: { owner: k.legacyId, size: 1, chunks: 1, meta: "m", at: 1, done: true, got: [1] } },
    invites: {}, links: {},
  }));
  const s = await start({}, root);
  try {
    const saved = JSON.parse(fs.readFileSync(path.join(root, "cloud.json"), "utf8"));
    assert.deepEqual(Object.keys(saved.accounts), [k.id]);
    assert.equal(saved.admin, k.id);
    assert.equal(saved.files.AAAAAAAAAAAAAAAAAAAAAA.owner, k.id);
    assert.ok(fs.existsSync(path.join(root, "files", k.id, "AAAAAAAAAAAAAAAAAAAAAA", "0")));
    assert.ok(!fs.existsSync(path.join(root, "files", k.legacyId)));
    // An app that still says c- logs in.
    const old = await s.login(k, k.legacyId);
    assert.equal(old.status, 200);
    assert.equal(old.body.id, k.id);
    assert.equal(old.body.admin, true);
    const now = await s.login(k);
    assert.equal(now.status, 200);
    const files = await s.call("GET", "/cloud/files", undefined, now.body.token);
    assert.equal(files.body.files.length, 1);
    // A new account gets a PeerX- ID.
    const inv = await s.call("POST", "/cloud/admin/invite", { quota: 200 * MB }, now.body.token);
    const k2 = keyPair();
    const r2 = await s.register(k2, inv.body.code);
    assert.equal(r2.status, 200);
    assert.match(r2.body.id, /^PeerX-[0-9a-f]{20}$/);
  } finally {
    s.done();
  }
});

test("the drive is checked on every request: gone means offline, nothing written to the SD card", async () => {
  const parent = fs.mkdtempSync(path.join(os.tmpdir(), "cloud82-"));
  const root = path.join(parent, "mnt");
  fs.mkdirSync(root);
  // With requireMount, a plain folder (same device as its parent) is "not mounted".
  const s = await start({ requireMount: true }, root);
  try {
    const r = await s.call("GET", "/cloud/setup");
    assert.equal(r.status, 503);
    assert.match(r.body.error, /PeerX Cloud is offline/);
    s.cloud.flush();
    assert.ok(!fs.existsSync(path.join(root, "cloud.json")));
    assert.ok(!fs.existsSync(path.join(root, "files")));
  } finally {
    s.done();
    fs.rmSync(parent, { recursive: true, force: true });
  }
});

async function admin(s) {
  const k = keyPair();
  const r = await s.register(k);
  return { k, token: r.body.token };
}

async function upload(call, base, auth, sid, key, name, by, folder = "") {
  const plain = Buffer.from(`hello ${name}`);
  const fk = crypto.randomBytes(32);
  const meta = seal(key, Buffer.from(JSON.stringify({ v: 1, kind: "file", n: name, m: "text/plain", s: plain.length, f: folder, t: Date.now(), k: fk.toString("base64"), by }))).toString("base64");
  const piece = seal(fk, plain);
  const nf = await call("POST", `/pub/f/${sid}/files`, { size: piece.length, chunks: 1, meta }, auth);
  assert.equal(nf.status, 200, JSON.stringify(nf.body));
  const put = await call("PUT", `/pub/f/${sid}/files/${nf.body.id}/c/0`, undefined, auth, piece);
  assert.equal(put.status, 200, JSON.stringify(put.body));
  const fin = await call("POST", `/pub/f/${sid}/files/${nf.body.id}/done`, {}, auth);
  assert.equal(fin.status, 200);
  return { id: nf.body.id, fk, plain };
}

test("shared folders: invite, join without an account, add, only delete your own, owner controls", async () => {
  const s = await start();
  try {
    const { token } = await admin(s);
    const key = crypto.randomBytes(32);
    const card = seal(key, Buffer.from(JSON.stringify({ n: "Trip", o: "Akhil" }))).toString("base64");
    const sh = await s.call("POST", "/cloud/shares", { meta: card }, token);
    assert.equal(sh.status, 200);
    const sid = sh.body.id;
    const inv = await s.call("POST", `/cloud/shares/${sid}/invite`, { expires: Date.now() + 3600_000, max: 1 }, token);
    assert.equal(inv.status, 200);

    // Someone with no account joins; the invite then is full.
    const j = await s.call("POST", "/pub/f/join", { invite: inv.body.id, web: true });
    assert.equal(j.status, 200);
    assert.equal(j.body.share, sid);
    assert.equal(j.body.meta, card);
    const member = `Member ${j.body.member}.${j.body.secret}`;
    const full = await s.call("POST", "/pub/f/join", { invite: inv.body.id });
    assert.equal(full.status, 410);

    // A wrong secret gets nothing.
    const bad = await s.call("GET", `/pub/f/${sid}`, undefined, `Member ${j.body.member}.nope`);
    assert.equal(bad.status, 401);

    const theirs = await upload(s.call, s.base, member, sid, key, "a.txt", "Guest");
    const mine = await upload(s.call, s.base, token, sid, key, "b.txt", "Akhil");

    const list = await s.call("GET", `/pub/f/${sid}`, undefined, member);
    assert.equal(list.status, 200);
    assert.equal(list.body.files.length, 2);
    assert.equal(list.body.files.find((f) => f.id === theirs.id).mine, true);
    assert.equal(list.body.files.find((f) => f.id === mine.id).mine, false);

    // The member reads the owner's file, but can't delete it.
    const got = await s.call("GET", `/pub/f/${sid}/files/${mine.id}/c/0`, undefined, member);
    assert.equal(got.status, 200);
    const no = await s.call("POST", `/pub/f/${sid}/files/${mine.id}/delete`, {}, member);
    assert.equal(no.status, 403);

    // Shared files count toward the owner, and stay out of their own list.
    const own = await s.call("GET", "/cloud/files", undefined, token);
    assert.equal(own.body.files.length, 0);
    assert.ok(own.body.used >= theirs.plain.length + mine.plain.length);

    // The owner may delete anything; people and invites are listed.
    const del = await s.call("POST", `/pub/f/${sid}/files/${theirs.id}/delete`, {}, token);
    assert.equal(del.status, 200);
    const people = await s.call("GET", `/cloud/shares/${sid}/people`, undefined, token);
    assert.equal(people.body.members.length, 1);
    assert.equal(people.body.members[0].web, true);

    // Removing them ends their access.
    await s.call("POST", `/cloud/shares/${sid}/remove`, { member: j.body.member }, token);
    const gone = await s.call("GET", `/pub/f/${sid}`, undefined, member);
    assert.equal(gone.status, 401);

    // Deleting the folder frees the space.
    await s.call("POST", `/cloud/shares/${sid}/delete`, {}, token);
    const after = await s.call("GET", "/cloud/files", undefined, token);
    assert.equal(after.body.used, 0);
    const mineList = await s.call("GET", "/cloud/shares", undefined, token);
    assert.equal(mineList.body.shares.length, 0);
  } finally {
    s.done();
  }
});

test("shared folders: the admin can turn them off for someone; the admin screen counts them", async () => {
  const s = await start({ extraStats: () => ({ chatLinks: 3 }) });
  try {
    const { k, token } = await admin(s);
    const sh = await s.call("POST", "/cloud/shares", { meta: "x" }, token);
    const inv = await s.call("POST", `/cloud/shares/${sh.body.id}/invite`, { expires: Date.now() + 3600_000, max: 5 }, token);
    const j = await s.call("POST", "/pub/f/join", { invite: inv.body.id });
    const over = await s.call("GET", "/cloud/admin", undefined, token);
    // Build 103: no counts on the admin screen.
    assert.equal(over.body.sharedFolders, undefined);
    assert.equal(over.body.people[0].shares, undefined);
    assert.equal(over.body.people[0].at, undefined, "no created dates");
    // No short links on the admin screen, ever.
    assert.ok(!JSON.stringify(over.body).includes("short"));
    await s.call("POST", "/cloud/admin/shares", { id: k.id, off: true }, token);
    const r = await s.call("GET", `/pub/f/${sh.body.id}`, undefined, `Member ${j.body.member}.${j.body.secret}`);
    assert.equal(r.status, 403);
  } finally {
    s.done();
  }
});

async function runInPage(code) {
  // The page's own code, run here with Node's WebCrypto.
  const fn = new Function("crypto", "atob", "btoa", "TextEncoder", "TextDecoder", `${cloudCore}${shortCore}${folderCore}; return (async () => { ${code} })();`);
  return fn(globalThis.crypto, globalThis.atob, globalThis.btoa, TextEncoder, TextDecoder);
}

function shortSeal(code, url, password = "") {
  const d = crypto.pbkdf2Sync(code, "peerx-short-v1", 100000, 64, "sha256");
  const tag = d.subarray(0, 16).toString("base64url");
  const key = password ? crypto.pbkdf2Sync(`${code}|${password}`, d.subarray(16, 32), 100000, 32, "sha256") : d.subarray(32, 64);
  return { tag, ct: seal(key, Buffer.from(url)).toString("base64") };
}

test("short links: stored as a tag and a sealed address; the page opens them; limits; never for the admin", async () => {
  const s = await start();
  try {
    const { token } = await admin(s);
    const a = shortSeal("k3x9q", "https://example.com/a?b=1");
    const r = await s.call("POST", "/cloud/short", { tag: a.tag, ct: a.ct, expires: 0, pw: false }, token);
    assert.equal(r.status, 200);
    const dup = await s.call("POST", "/cloud/short", { tag: a.tag, ct: a.ct, expires: 0 }, token);
    assert.equal(dup.status, 409);
    // Nothing on the drive says where it goes.
    s.cloud.flush();
    const disk = fs.readFileSync(path.join(s.root, "cloud.json"), "utf8");
    assert.ok(!disk.includes("example.com"));
    assert.ok(!disk.includes("k3x9q"));

    const look = await s.call("GET", `/pub/s/${a.tag}`);
    assert.equal(look.status, 200);
    const url = await runInPage(`const t = await pxShortTag('k3x9q'); if (t.tag !== ${JSON.stringify(a.tag)}) throw new Error('tag'); return pxShortOpen('k3x9q', t, '', ${JSON.stringify(look.body.ct)});`);
    assert.equal(url, "https://example.com/a?b=1");

    const p = shortSeal("zz9zz", "https://example.org/", "pw1");
    await s.call("POST", "/cloud/short", { tag: p.tag, ct: p.ct, expires: 0, pw: true }, token);
    const lp = await s.call("GET", `/pub/s/${p.tag}`);
    assert.equal(lp.body.pw, true);
    const opened = await runInPage(`const t = await pxShortTag('zz9zz'); return pxShortOpen('zz9zz', t, 'pw1', ${JSON.stringify(lp.body.ct)});`);
    assert.equal(opened, "https://example.org/");
    await assert.rejects(runInPage(`const t = await pxShortTag('zz9zz'); return pxShortOpen('zz9zz', t, 'wrong', ${JSON.stringify(lp.body.ct)});`));

    const mine = await s.call("GET", "/cloud/short", undefined, token);
    assert.equal(mine.body.shorts.length, 2);
    await s.call("POST", `/cloud/short/${a.tag}/delete`, {}, token);
    assert.equal((await s.call("GET", `/pub/s/${a.tag}`)).status, 404);

    // A daily limit.
    let last;
    for (let i = 0; i < 40; i++) {
      const x = shortSeal(`l${String(i).padStart(4, "0")}`, "https://e.com");
      last = await s.call("POST", "/cloud/short", { tag: x.tag, ct: x.ct, expires: 0 }, token);
    }
    assert.equal(last.status, 429);
    // Only signed-in Cloud accounts make them.
    assert.equal((await s.call("POST", "/cloud/short", { tag: a.tag, ct: a.ct, expires: 0 })).status, 401);
  } finally {
    s.done();
  }
});

test("the shared folder page's sealing opens with Node, and Node's with the page", async () => {
  const key = crypto.randomBytes(32);
  const sealed = await runInPage(`return pxSealJson(pxB64(${JSON.stringify(key.toString("base64url"))}), { n: 'Trip', by: 'Guest' });`);
  const raw = Buffer.from(sealed, "base64");
  const d = crypto.createDecipheriv("aes-256-gcm", key, raw.subarray(0, 12));
  d.setAuthTag(raw.subarray(raw.length - 16));
  const out = JSON.parse(Buffer.concat([d.update(raw.subarray(12, raw.length - 16)), d.final()]).toString());
  assert.deepEqual(out, { n: "Trip", by: "Guest" });
  const back = await runInPage(`return pxOpenJson(pxB64(${JSON.stringify(key.toString("base64url"))}), ${JSON.stringify(seal(key, Buffer.from('{"a":1}')).toString("base64"))});`);
  assert.deepEqual(back, { a: 1 });
});

function chatServer(opts = {}) {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "cl-")), "chatlinks.json");
  const pushes = [];
  const links = createChatLinks({ file, push: (t, l) => pushes.push([t, l]), ...opts });
  const server = http.createServer();
  const wss = new WebSocketServer({ server });
  wss.on("connection", (ws, req) => links.connect(ws, req));
  return new Promise((r) => server.listen(0, "127.0.0.1", () => r({
    links, pushes, file,
    url: `ws://127.0.0.1:${server.address().port}/pub/c/ws`,
    done: () => { links.close(); wss.close(); server.close(); },
  })));
}

function sock(url) {
  const ws = new WebSocket(url);
  const got = [];
  const waiters = [];
  ws.on("message", (d) => {
    const m = JSON.parse(d.toString());
    got.push(m);
    for (const w of waiters.splice(0)) w();
  });
  const next = async (pred, ms = 2000) => {
    const end = Date.now() + ms;
    for (;;) {
      const i = got.findIndex(pred);
      if (i >= 0) return got.splice(i, 1)[0];
      if (Date.now() > end) throw new Error("timed out");
      await new Promise((r) => { waiters.push(r); setTimeout(r, 50); });
    }
  };
  return new Promise((r, j) => { ws.on("open", () => r({ ws, next, send: (o) => ws.send(JSON.stringify(o)) })); ws.on("error", j); });
}

test("chat links: open, a browser chats both ways, held while the phone is away, push to its topic, end", async () => {
  const c = await chatServer();
  try {
    const id = "AAAAAAAAAAAAAAAA", secret = "s".repeat(24), v = "BBBBBBBBBBBBBBBB";
    const owner = await sock(`${c.url}?role=owner`);
    owner.send({ t: "open", id, s: secret, expires: Date.now() + 60_000, topic: "cl_CCCCCCCCCCCCCCCC" });
    assert.equal((await owner.next((m) => m.t === "ok")).l, id);

    const guest = await sock(`${c.url}?l=${id}&v=${v}`);
    const info = await guest.next((m) => m.t === "info");
    assert.ok(info.expires > Date.now());
    guest.send({ t: "m", d: "sealed-1" });
    const m1 = await owner.next((m) => m.t === "m");
    assert.deepEqual([m1.l, m1.v, m1.d], [id, v, "sealed-1"]);
    owner.send({ t: "m", l: id, v, d: "sealed-2" });
    assert.equal((await guest.next((m) => m.t === "m")).d, "sealed-2");

    // Someone else's secret can't listen in.
    const thief = await sock(`${c.url}?role=owner`);
    thief.send({ t: "sub", links: [{ id, s: "x".repeat(24) }] });
    assert.equal((await thief.next((m) => m.t === "gone")).l, id);

    // The phone goes away: messages wait, one push goes to the topic.
    owner.ws.close();
    await new Promise((r) => setTimeout(r, 100));
    guest.send({ t: "m", d: "sealed-3" });
    guest.send({ t: "m", d: "sealed-4" });
    await new Promise((r) => setTimeout(r, 100));
    assert.deepEqual(c.pushes, [["cl_CCCCCCCCCCCCCCCC", id]]);
    const back = await sock(`${c.url}?role=owner`);
    back.send({ t: "sub", links: [{ id, s: secret }] });
    assert.equal((await back.next((m) => m.t === "m")).d, "sealed-3");
    assert.equal((await back.next((m) => m.t === "m")).d, "sealed-4");

    // Nothing but the link itself is saved.
    c.links.purge();
    const disk = fs.readFileSync(c.file, "utf8");
    assert.ok(!disk.includes("sealed"));
    assert.ok(!disk.includes(secret));

    back.send({ t: "end", l: id });
    await guest.next((m) => m.t === "gone");
    const late = await sock(`${c.url}?l=${id}&v=${v}`);
    await late.next((m) => m.t === "gone");
    assert.equal(c.links.stats().chatLinks, undefined);
    for (const x of [thief, back, late, guest]) x.ws.close();
  } finally {
    c.done();
  }
});

test("chat links: an ended time closes the chat; the admin switch refuses new ones", async () => {
  let t = Date.now();
  const c = await chatServer({ now: () => t });
  try {
    const owner = await sock(`${c.url}?role=owner`);
    owner.send({ t: "open", id: "DDDDDDDDDDDDDDDD", s: "s".repeat(20), expires: t + 1000 });
    await owner.next((m) => m.t === "ok");
    t += 2000;
    const guest = await sock(`${c.url}?l=DDDDDDDDDDDDDDDD&v=BBBBBBBBBBBBBBBB`);
    await guest.next((m) => m.t === "gone");
    c.links.setOff(true);
    owner.send({ t: "open", id: "EEEEEEEEEEEEEEEE", s: "s".repeat(20), expires: 0 });
    assert.equal((await owner.next((m) => m.t === "refused")).why, "off");
    owner.ws.close();
  } finally {
    c.done();
  }
});

test("each public name serves only its own pages", () => {
  const { edgeAllows } = require("../dist/edge.js");
  assert.equal(edgeAllows("public.peerx.win", "/s/abc"), "ok");
  assert.equal(edgeAllows("public.peerx.win", "/cloud/l/abc"), "ok");
  assert.equal(edgeAllows("public.peerx.win", "/f/abc"), "no");
  assert.equal(edgeAllows("cloud.peerx.win", "/f/abc"), "ok");
  assert.equal(edgeAllows("cloud.peerx.win", "/pub/f/abc"), "ok");
  assert.equal(edgeAllows("cloud.peerx.win", "/cloud/files"), "no");
  assert.equal(edgeAllows("chat.peerx.win", "/c/abc"), "ok");
  assert.equal(edgeAllows("chat.peerx.win", "/pub/c/ws?l=x", true), "ok");
  assert.equal(edgeAllows("chat.peerx.win", "/", true), "no");
  assert.equal(edgeAllows("k3x9q.peerx.win", "/"), "short");
  assert.equal(edgeAllows("k3x9q.peerx.win", "/pub/s/abc"), "ok");
  assert.equal(edgeAllows("k3x9q.peerx.win", "/cloud/files"), "no");
  assert.equal(edgeAllows("k3x9q.peerx.win", "/", true), "no");
  assert.equal(edgeAllows("relay.peerx.win", "/s/abc"), "ok");
  assert.equal(edgeAllows("cloud.peerx.win:443", "/f/x"), "ok");
});
