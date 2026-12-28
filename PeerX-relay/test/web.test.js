// PeerX Cloud and Mail on a computer: the QR sign-in (phone says yes), the
// encrypted channel (nothing readable on the way, no replays, only what a
// computer may do), files both ways, mail taken and sent from the browser,
// and signing out from the phone or by time.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const net = require("node:net");
const crypto = require("node:crypto");
const { spawn } = require("node:child_process");
const jsQR = require("jsqr");
const { webCore } = require("../dist/webCore.js");
const { sealTo } = require("../dist/mail.js");
const { edgeAllows } = require("../dist/edge.js");
const { allowedFor } = require("../dist/web.js");

/** The browser's code, run here (fetch pointed at the test server). */
function browser(base) {
  const realFetch = globalThis.fetch;
  const fetch = (u, o) => realFetch(String(u).startsWith("/") ? base + u : u, o);
  const f = new Function("fetch", webCore + "; return { pxQr, pxTakeBox, pxJson, pxBytes, pxCall, pxUpload, pxDownload, pxFiles, pxOpenBox, pxUnpack, pxB64, pxB64u, pxUnB64, pxSealTo, pxPack, pxFrame, pxBuildMail, pxParseMail, pxSummary, pxAddrs, pxWords, pxSha256Hex, pxEnc, pxDec, set: (s) => { pxSession = s; }, get: () => pxSession, onGone: (f) => { pxOnGone = f; } };");
  return f(fetch);
}

async function freePort() {
  return new Promise((ok) => { const s = net.createServer(); s.listen(0, "127.0.0.1", () => { const p = s.address().port; s.close(() => ok(p)); }); });
}

async function startServer() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "web-"));
  fs.mkdirSync(path.join(tmp, "drive"));
  const port = await freePort();
  const proc = spawn(process.execPath, [path.join(__dirname, "../dist/server.js")], {
    env: { ...process.env, PORT: String(port), STATE_FILE: path.join(tmp, "relay/state.json"), PZ_MIN_FREE_MB: "1", CLOUD_ROOT: path.join(tmp, "drive"), CLOUD_REQUIRE_MOUNT: "0", CLOUD_CAPACITY_MB: "4096", MAIL_TEST_SINK: path.join(tmp, "sink") },
    stdio: ["ignore", "pipe", "pipe"],
  });
  const log = [];
  proc.stdout.on("data", (d) => log.push(String(d)));
  proc.stderr.on("data", (d) => log.push(String(d)));
  const base = `http://127.0.0.1:${port}`;
  for (let i = 0; i < 100; i++) {
    try { if ((await fetch(base + "/health")).ok) break; } catch {}
    await new Promise((r) => setTimeout(r, 100));
  }
  const stop = async () => {
    proc.kill();
    await new Promise((r) => (proc.exitCode !== null ? r() : proc.once("exit", r)));
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
  };
  return { tmp, base, log, stop };
}

/** The phone's side: a Cloud account (Ed25519), its files key, its mail key. */
async function phone(base) {
  const seed = crypto.randomBytes(32);
  const hk = (info) => Buffer.from(crypto.hkdfSync("sha256", seed, Buffer.from("peerx-cloud"), Buffer.from(info), 32));
  const signSeed = hk("sign");
  const priv = crypto.createPrivateKey({ key: Buffer.concat([Buffer.from("302e020100300506032b657004220420", "hex"), signSeed]), format: "der", type: "pkcs8" });
  const pub = Buffer.from(crypto.createPublicKey(priv).export({ format: "jwk" }).x, "base64url");
  const sign = (t) => crypto.sign(null, Buffer.from(t), priv).toString("base64");
  const at = Date.now();
  const r = await fetch(base + "/cloud/register", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ pub: pub.toString("base64"), at, code: "", sig: sign(`peerx-cloud-register|${pub.toString("base64")}|${""}|${at}`) }) });
  const j = await r.json();
  assert.equal(r.status, 200, JSON.stringify(j));
  const mailSeed = hk("mail");
  const mailPriv = crypto.createPrivateKey({ key: Buffer.concat([Buffer.from("302e020100300506032b656e04220420", "hex"), mailSeed]), format: "der", type: "pkcs8" });
  const mailPub = Buffer.from(crypto.createPublicKey(mailPriv).export({ format: "jwk" }).x, "base64url");
  const call = async (method, p, body, extra = {}) => {
    const res = await fetch(base + p, { method, headers: { authorization: `Bearer ${j.token}`, ...(body ? { "content-type": "application/json" } : {}), ...extra }, body: body ? JSON.stringify(body) : undefined });
    const type = res.headers.get("content-type") ?? "";
    return { status: res.status, body: type.includes("json") ? await res.json() : Buffer.from(await res.arrayBuffer()) };
  };
  return { id: j.id, token: j.token, files: hk("files"), mailSeed, mailPub, call };
}

/** The browser shows a code; the phone scans it and says yes. */
async function pair(base, b, ph, kind, until, extra = {}) {
  const pair = await crypto.webcrypto.subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
  const pub = new Uint8Array(await crypto.webcrypto.subtle.exportKey("raw", pair.publicKey));
  const st = await (await fetch(base + "/web/start", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ pub: b.pxB64u(pub), kind, label: "Chrome on macOS" }) })).json();
  assert.ok(st.pid);
  const qrText = `pxweb:1:${kind}:${st.pid}:${b.pxB64u(pub)}`;
  const waiting = fetch(base + "/web/wait/" + st.pid).then((r) => r.json());
  // The phone reads the browser's key from the code, not from the server.
  const [, , k, pid, browserPub] = qrText.split(":");
  const sk = crypto.randomBytes(32);
  const payload = { sk: sk.toString("base64"), fk: ph.files.toString("base64"), id: ph.id, until, names: { akhil: "Akhil" }, from: "akhil", ...extra };
  const box = sealTo(Buffer.from(browserPub, "base64url").toString("base64"), Buffer.from(JSON.stringify(payload)));
  const ok = await ph.call("POST", "/web/approve", { pid, kind: k, until, sk: sk.toString("base64"), box: box.toString("base64") });
  assert.equal(ok.status, 200, JSON.stringify(ok.body));
  const w = await waiting;
  assert.ok(w.sid && w.box, JSON.stringify(w));
  const s = await b.pxTakeBox(kind, pair.privateKey, pub, w.sid, w.box);
  return { s, sk, sid: w.sid };
}

test("the QR codes read back right", () => {
  const b = browser("http://x");
  for (const text of ["pxweb:1:c:" + "a".repeat(22) + ":" + "B".repeat(43), "x", "y".repeat(150)]) {
    const g = b.pxQr(text);
    const sc = 4, q = 4, n = g.length, w = (n + 2 * q) * sc;
    const px = new Uint8ClampedArray(w * w * 4).fill(255);
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (g[y][x]) for (let dy = 0; dy < sc; dy++) for (let dx = 0; dx < sc; dx++) { const i = (((y + q) * sc + dy) * w + (x + q) * sc + dx) * 4; px[i] = px[i + 1] = px[i + 2] = 0; }
    assert.equal(jsQR(px, w, w)?.data, text);
  }
});

test("both pages' scripts are valid JavaScript", () => {
  const { webPageHtml } = require("../dist/webCore.js");
  const { cloudCss, cloudScript } = require("../dist/webCloud.js");
  const { mailCss, mailScript } = require("../dist/webMail.js");
  const { cloudAppsCss, cloudAppsScript } = require("../dist/webCloudApps.js");
  const { shareCss, shareScript } = require("../dist/webShare.js");
  for (const [css, js] of [[cloudCss + cloudAppsCss + shareCss, cloudAppsScript + shareScript + cloudScript], [mailCss, mailScript]]) {
    const { html } = webPageHtml("t", css, js, "n");
    const script = html.split('<script nonce="n">')[1].split("</script>")[0];
    assert.doesNotThrow(() => new Function(script), "parses");
    assert.equal(html.split("</script").length, 2, "nothing ends the script early");
    assert.ok(!script.includes("<!--"), "no comment-looking text in the script");
  }
});

test("only the web app's own pages and channel through Cloudflare", () => {
  assert.equal(edgeAllows("cloud.peerx.win", "/"), "ok");
  assert.equal(edgeAllows("mail.peerx.win", "/"), "ok");
  assert.equal(edgeAllows("mail.peerx.win", "/web/x"), "ok");
  assert.equal(edgeAllows("mail.peerx.win", "/web/approve"), "no");
  assert.equal(edgeAllows("mail.peerx.win", "/mail/me"), "no");
  assert.equal(edgeAllows("mail.peerx.win", "/cloud/files"), "no");
  assert.equal(edgeAllows("cloud.peerx.win", "/web/sessions"), "no");
  assert.equal(edgeAllows("cloud.peerx.win", "/f/abc"), "ok", "shared folders still open");
  // What each kind of computer session may ask for.
  assert.ok(allowedFor("c", "GET", "/cloud/files"));
  assert.ok(!allowedFor("c", "GET", "/mail/me"));
  assert.ok(allowedFor("m", "GET", "/mail/waiting?sid=abc"));
  for (const p of ["/cloud/account/delete", "/cloud/admin", "/mail/address", "/mail/mode", "/web/approve", "/cloud/admin/delete", "/cloud/admin/links"]) {
    assert.ok(!allowedFor("m", "POST", p), p);
    assert.ok(!allowedFor("c", "POST", p), p);
    assert.ok(!allowedFor("a", "POST", p), p);
  }
  // Sharing from a Cloud (or every-site) sign-in; never from a Mail-only one.
  for (const [m, p] of [["POST", "/cloud/links"], ["GET", "/cloud/links"], ["POST", "/cloud/short"], ["POST", "/cloud/shares"], ["GET", "/pub/f/abcdef/"], ["GET", "/pub/f/abcdefgh"], ["POST", "/cloud/shares/abcdefgh/invite"], ["PUT", "/pub/f/abcdefgh/files/abcdefghij/c/0"]]) {
    if (p.endsWith("/")) { assert.ok(!allowedFor("c", m, p), p); continue; }
    assert.ok(allowedFor("c", m, p), p);
    assert.ok(allowedFor("a", m, p), p);
    assert.ok(!allowedFor("m", m, p), p);
  }
  // Every site: Mail and Cloud together.
  assert.ok(allowedFor("a", "GET", "/mail/me"));
  assert.ok(allowedFor("a", "GET", "/cloud/files"));
  assert.ok(allowedFor("a", "GET", "/cloud/r/notes"));
  assert.ok(!allowedFor("a", "GET", "/cloud/r/pw"));
  assert.ok(allowedFor("a", "GET", "/cloud/r/pw", { pw: true }));
  // New names: only the app's page, sign-in and channel; the vault only on peerx.win.
  assert.equal(edgeAllows("notes.peerx.win", "/"), "ok");
  assert.equal(edgeAllows("calendar.peerx.win", "/web/x"), "ok");
  assert.equal(edgeAllows("passwords.peerx.win", "/cloud/files"), "no");
  // Every app on peerx.win itself (one site: one sign-in in a browser).
  for (const p of ["/cloud", "/mail", "/notes", "/calendar", "/passwords", "/web/x", "/web/start", "/pdfjs/pdf.min.mjs"]) assert.equal(edgeAllows("peerx.win", p), "ok", p);
  assert.equal(edgeAllows("peerx.win", "/web/approve"), "no");
  assert.equal(edgeAllows("peerx.win", "/cloud/files"), "no");
  assert.equal(edgeAllows("peerx.win", "/vault"), "no");
  assert.equal(edgeAllows("cloud.peerx.win", "/pdfjs/pdf.min.mjs"), "ok");
});

test("Cloud: sign in by QR, files up and down, nothing readable on the way, signed out from the phone", async () => {
  const srv = await startServer();
  try {
    const b = browser(srv.base);
    const ph = await phone(srv.base);
    // The page itself, with its own nonce and no outside scripts.
    const get = (host, p = "/") => new Promise((ok) => require("node:http").get(srv.base + p, { headers: { host } }, (res) => { let t = ""; res.on("data", (d) => (t += d)); res.on("end", () => ok({ status: res.statusCode, csp: res.headers["content-security-policy"], text: t })); }));
    const old = await get("notes.peerx.win");
    assert.equal(old.status, 301, "old names move to peerx.win");
    assert.equal(old.text, "");
    const page = await get("peerx.win", "/cloud");
    assert.equal(page.status, 200);
    assert.match((await get("peerx.win", "/notes/")).text, /<title>PeerX Cloud/);
    assert.match(page.csp, /script-src 'nonce-[^']+'/);
    assert.ok(!/script-src[^;]*unsafe-inline/.test(page.csp));
    assert.match(page.text, /<title>PeerX Cloud/);
    const mailPage = await get("peerx.win", "/mail");
    assert.match(mailPage.text, /<title>PeerX Mail/);
    assert.match(mailPage.csp, /img-src blob: data: https:/);
    assert.equal((await get("relay.peerx.win")).status, 404, "nowhere else");
    // The phone's own calls are refused through Cloudflare.
    assert.equal((await ph.call("GET", "/web/sessions", undefined, { "cf-ray": "x" })).status, 403);

    const { s, sid } = await pair(srv.base, b, ph, "c", 0);
    assert.equal(s.id, ph.id);
    assert.ok(!s.mk, "a Cloud session has no mail key");
    b.set(s);
    const me = await b.pxJson("GET", "/web/me");
    assert.equal(me.kind, "c");
    assert.equal((await b.pxJson("GET", "/cloud/me")).id, ph.id);

    // Up and down, sealed with the account's files key (the phone opens it too).
    const data = crypto.randomBytes(5 * 1024 * 1024 + 123);
    const id = await b.pxUpload(new Uint8Array(data), { n: "big.bin", m: "application/octet-stream" });
    const files = await b.pxFiles();
    const it = files.items.find((x) => x.id === id);
    assert.equal(it.meta.n, "big.bin");
    assert.equal(it.chunks, 2);
    assert.deepEqual(Buffer.from(await b.pxDownload(it)), data);
    const raw = await ph.call("GET", "/cloud/files");
    const meta = Buffer.from(raw.body.files.find((x) => x.id === id).meta, "base64");
    const d = crypto.createDecipheriv("aes-256-gcm", ph.files, meta.subarray(0, 12));
    d.setAuthTag(meta.subarray(meta.length - 16));
    assert.equal(JSON.parse(Buffer.concat([d.update(meta.subarray(12, meta.length - 16)), d.final()])).n, "big.bin", "the phone reads what the browser wrote");

    // Not allowed from a computer.
    await assert.rejects(b.pxJson("POST", "/cloud/account/delete", {}), /Not from a computer/);
    await assert.rejects(b.pxJson("GET", "/mail/me"), /Not from a computer/);

    // On the wire: only an envelope; a copy can't be sent again; a changed one fails.
    const env = await (async () => {
      let captured;
      const real = globalThis.fetch;
      const b2 = new Function("fetch", webCore + "; return { pxJson, set: (x) => { pxSession = x; } };")((u, o) => { captured = o.body; return real(srv.base + u, o); });
      b2.set(s);
      await b2.pxJson("GET", "/cloud/me");
      return captured;
    })();
    assert.ok(!Buffer.from(env).toString("latin1").includes("/cloud/me"), "the path is inside the envelope");
    const again = await fetch(srv.base + "/web/x", { method: "POST", headers: { "x-pxw": sid }, body: env });
    assert.equal(again.status, 400, "replayed");
    const bad = Buffer.from(env); bad[20] ^= 1;
    assert.equal((await fetch(srv.base + "/web/x", { method: "POST", headers: { "x-pxw": sid }, body: bad })).status, 400, "changed");

    // The phone sees it and signs it out.
    const list = await ph.call("GET", "/web/sessions");
    assert.equal(list.body.sessions.length, 1);
    assert.equal(list.body.sessions[0].label, undefined, "the browser's name stays on the phone");
    assert.equal(list.body.sessions[0].until, 0);
    let gone = "";
    b.onGone((why) => { gone = why; });
    await ph.call("POST", "/web/end", { id: sid });
    await assert.rejects(b.pxJson("GET", "/cloud/me"), (e) => e.gone === true);
    assert.equal(gone, "Signed out");
  } finally { await srv.stop(); }
});

test("a session ends by itself at its time; a code can't be used twice", async () => {
  const srv = await startServer();
  try {
    const b = browser(srv.base);
    const ph = await phone(srv.base);
    const { s, sid } = await pair(srv.base, b, ph, "c", Date.now() + 1500);
    b.set(s);
    assert.ok((await b.pxJson("GET", "/cloud/me")).id);
    await new Promise((r) => setTimeout(r, 1700));
    await assert.rejects(b.pxJson("GET", "/cloud/me"), (e) => e.gone === true);
    void sid;
    // A pairing code works once.
    const pub = crypto.randomBytes(32);
    const st = await (await fetch(srv.base + "/web/start", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ pub: pub.toString("base64url"), kind: "c" }) })).json();
    const body = { pid: st.pid, kind: "c", until: 0, sk: crypto.randomBytes(32).toString("base64"), box: "eA==" };
    assert.equal((await ph.call("POST", "/web/approve", body)).status, 200);
    assert.equal((await ph.call("POST", "/web/approve", body)).status, 410);
    assert.equal((await ph.call("POST", "/web/approve", { ...body, pid: "nope" })).status, 410);
  } finally { await srv.stop(); }
});

test("Mail: new mail taken in the browser with the mail key; sending from the browser", async () => {
  const srv = await startServer();
  try {
    const b = browser(srv.base);
    const ph = await phone(srv.base);
    const mailSid = "phone-sid-aaaaaaaaaaaa";
    assert.equal((await ph.call("POST", "/mail/setup", { pub: ph.mailPub.toString("base64") })).status, 200);
    assert.equal((await ph.call("POST", "/mail/address", { name: "akhil", kind: "mail" })).status, 200);
    await ph.call("POST", "/mail/session", { sid: mailSid, take: "fresh" });
    assert.equal((await ph.call("POST", "/mail/mode", { sid: mailSid, mode: "cloud" })).body.mode, "cloud");

    const { s } = await pair(srv.base, b, ph, "m", Date.now() + 3600_000, { mk: ph.mailSeed.toString("base64"), mp: ph.mailPub.toString("base64") });
    assert.ok(s.mk, "a Mail session has the mail key");
    b.set(s);
    const me = await b.pxJson("GET", "/mail/me");
    assert.equal(me.mode, "cloud");
    const webSid = "web-sid-bbbbbbbbbbbbbbbb";
    await b.pxJson("POST", "/mail/session", { sid: webSid, take: "fresh" });

    // Mail arrives from outside.
    const secret = fs.readFileSync(path.join(srv.tmp, "drive/mail/in.secret"), "utf8").trim();
    const raw = "From: =?UTF-8?B?w4FzaGEg8J+Zgg==?= <asha@gmail.com>\r\nTo: akhil@peerx.win\r\nSubject: =?UTF-8?Q?Caf=C3=A9_plans?=\r\nDate: Sat, 26 Dec 2026 10:00:00 +0000\r\nMessage-ID: <c1@gmail.com>\r\nMIME-Version: 1.0\r\nContent-Type: multipart/mixed; boundary=\"m\"\r\n\r\n--m\r\nContent-Type: multipart/alternative; boundary=\"a\"\r\n\r\n--a\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nSee you at the caf=C3=A9 =\r\non Friday\r\n--a\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>See you <b>Friday</b></p>\r\n--a--\r\n--m\r\nContent-Type: application/pdf; name=\"menu.pdf\"\r\nContent-Disposition: attachment; filename=\"menu.pdf\"\r\nContent-Transfer-Encoding: base64\r\n\r\nJVBERi0xLjQK\r\n--m--\r\n";
    const r = await fetch(srv.base + "/mail/in", { method: "POST", headers: { "x-mail-secret": secret, "x-mail-from": "asha@gmail.com", "x-mail-to": "akhil@peerx.win" }, body: raw });
    assert.deepEqual(await r.json(), { ok: true });

    // The browser takes it: opened only with the mail key.
    const list = await b.pxJson("GET", "/mail/waiting?sid=" + webSid);
    assert.equal(list.items.length, 1);
    const blob = await b.pxBytes("GET", "/mail/waiting/" + list.items[0].id + "?sid=" + webSid);
    const p = b.pxUnpack(await b.pxOpenBox(s.mk, b.pxUnB64(s.mp), blob, "peerx-mail"));
    assert.equal(b.pxDec.decode(p.raw), raw);
    const m = b.pxParseMail(p.raw);
    const sum = b.pxSummary(m);
    assert.equal(sum.subject, "Café plans");
    assert.equal(sum.from.name, "Ásha 🙂");
    assert.equal(sum.from.addr, "asha@gmail.com");
    assert.equal(m.text, "See you at the café on Friday");
    assert.match(m.html, /<b>Friday<\/b>/);
    assert.equal(m.files.length, 1);
    assert.equal(m.files[0].name, "menu.pdf");
    assert.equal(b.pxDec.decode(m.files[0].data), "%PDF-1.4\n");
    // Into Cloud as the phone does it, then let go on the server.
    const hsh = (await b.pxSha256Hex(p.raw)).slice(0, 32);
    await b.pxUpload(p.raw, { n: "mail-" + hsh, m: 'message/rfc822;{"kind":"in","rc":"akhil@peerx.win","e2e":false}', h: 1 });
    assert.equal((await b.pxJson("POST", "/mail/ack", { sid: webSid, ids: [list.items[0].id] })).left, 0);
    const hidden = (await b.pxFiles()).items.filter((i) => i.meta.h);
    assert.equal(hidden[0].meta.n, "mail-" + hsh);

    // Sending: to someone outside (goes out) and to another PeerX address (sealed for them).
    const raw2 = b.pxBuildMail({ from: "akhil@peerx.win", fromName: "Akhil", to: [{ name: "Asha", addr: "asha@gmail.com" }], subject: "Ré: plans ✨", text: "Sounds good", html: "<p>Sounds <b>good</b></p>", irt: "c1@gmail.com", refs: ["c1@gmail.com"], files: [{ name: "note.txt", type: "text/plain", data: b.pxEnc.encode("hello") }] });
    const back = b.pxParseMail(raw2);
    const bs = b.pxSummary(back);
    assert.equal(bs.subject, "Ré: plans ✨");
    assert.equal(bs.from.addr, "akhil@peerx.win");
    assert.equal(bs.irt, "c1@gmail.com");
    assert.equal(back.text, "Sounds good");
    assert.equal(back.files[0].name, "note.txt");
    const frame = b.pxFrame({ from: "akhil@peerx.win", parts: [{ kind: "raw", to: ["asha@gmail.com"], len: raw2.length }] }, raw2);
    assert.deepEqual(await b.pxJson("POST", "/mail/send?sid=" + webSid, frame), { ok: true });
    let sink = [];
    for (let i = 0; i < 50 && !sink.length; i++) {
      await new Promise((r) => setTimeout(r, 100));
      try { sink = fs.readdirSync(path.join(srv.tmp, "sink")); } catch {}
    }
    const out = JSON.parse(fs.readFileSync(path.join(srv.tmp, "sink", sink[0]), "utf8"));
    assert.deepEqual(out.to, ["asha@gmail.com"]);
    assert.match(out.raw, /From: "Akhil" <akhil@peerx.win>/);

    // A Cloud-only computer can't touch mail.
    const c = browser(srv.base);
    const cs = await pair(srv.base, c, ph, "c", 0);
    c.set(cs.s);
    await assert.rejects(c.pxJson("GET", "/mail/waiting?sid=" + webSid), /Not from a computer/);
  } finally { await srv.stop(); }
});

test("emails from the wild read right", () => {
  const b = browser("http://x");
  assert.equal(b.pxWords("=?iso-8859-1?Q?Gr=FC=DFe?= aus =?UTF-8?B?QmVybGlu?="), "Grüße aus Berlin");
  assert.deepEqual(b.pxAddrs('"Doe, Jane" <JANE@x.com>, bob@y.org, =?UTF-8?B?w4FzaGE=?= <a@b.co>').map((x) => x.addr), ["jane@x.com", "bob@y.org", "a@b.co"]);
  const m = b.pxParseMail(b.pxEnc.encode("Subject: hi\nContent-Type: text/html; charset=windows-1252\nContent-Transfer-Encoding: base64\n\nPHA+aGk/PC9wPg==\n"));
  assert.equal(m.html, "<p>hi?</p>");
  const fail = b.pxSummary(b.pxParseMail(b.pxEnc.encode("From: x@y.com\r\nAuthentication-Results: mx; dmarc=fail\r\nSubject: s\r\n\r\nbody")));
  assert.equal(fail.unverified, true);
});
