// The page a shared Cloud Storage link opens. It is the same for every link
// and holds nothing secret: the browser reads the file's key from the part of
// the address after "#" (never sent to any server), fetches the encrypted
// pieces, and decrypts them itself.
//
// Formats (must match lib/core/cloud/cloud_crypto.dart):
//   piece  = nonce(12) | ciphertext | tag(16), AES-256-GCM, no extra data
//   #k=<file key, base64url>                         a link without a password
//   #p=<salt, base64url>.<wrapped key, base64url>    with one: PBKDF2-SHA256,
//      100000 rounds, 32 bytes, unwraps the file key (AES-GCM, as a piece)
//   lmeta  = a piece holding {"n": name, "m": type, "s": size}

/** The decrypting part, on its own so tests can run it. */
export const cloudCore = String.raw`
function pxB64(s) {
  s = String(s).replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  const bin = atob(s);
  const u = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  return u;
}
async function pxOpen(key, blob) {
  if (blob.length < 28) throw new Error('short');
  const iv = blob.slice(0, 12);
  return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: iv }, key, blob.slice(12)));
}
function pxAes(raw) {
  return crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['decrypt']);
}
/** The file key from the address, asking for the password if there is one. */
async function pxFileKey(fragment, password) {
  const q = new URLSearchParams(String(fragment).replace(/^#/, ''));
  const k = q.get('k');
  if (k) {
    const raw = pxB64(k);
    if (raw.length !== 32) throw new Error('nokey');
    return raw;
  }
  const p = q.get('p');
  if (!p || p.indexOf('.') < 0) throw new Error('nokey');
  if (!password) throw new Error('password');
  const parts = p.split('.');
  const salt = pxB64(parts[0]);
  const wrapped = pxB64(parts[1]);
  const base = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveKey']);
  const key = await crypto.subtle.deriveKey({ name: 'PBKDF2', salt: salt, iterations: 100000, hash: 'SHA-256' }, base, { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
  try {
    const raw = await pxOpen(key, wrapped);
    if (raw.length !== 32) throw new Error('x');
    return raw;
  } catch (e) {
    throw new Error('badpassword');
  }
}
async function pxMeta(fileKey, lmeta) {
  const k = await pxAes(fileKey);
  return JSON.parse(new TextDecoder().decode(await pxOpen(k, pxB64(lmeta))));
}
async function pxPiece(fileKey, bytes) {
  return pxOpen(await pxAes(fileKey), bytes);
}
`;

const page = String.raw`
const $ = (id) => document.getElementById(id);
const linkId = location.pathname.split('/').filter(Boolean).pop() || '';
let info = null, fileKey = null, meta = null, url = null;

function say(text, bad) {
  $('msg').textContent = text;
  $('msg').className = bad ? 'bad' : '';
}
function size(n) {
  if (n < 1024) return n + ' B';
  if (n < 1048576) return (n / 1024).toFixed(0) + ' KB';
  if (n < 1073741824) return (n / 1048576).toFixed(1) + ' MB';
  return (n / 1073741824).toFixed(2) + ' GB';
}
async function json(path) {
  const r = await fetch(path, { cache: 'no-store' });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || 'This link doesn\'t work');
  return j;
}
async function start() {
  try {
    info = await json('/cloud/l/' + encodeURIComponent(linkId));
  } catch (e) {
    return say(e.message, true);
  }
  const needsPassword = /(^#|&)p=/.test(location.hash);
  if (needsPassword) {
    $('pw').style.display = 'block';
    say('This file is protected with a password.');
    return;
  }
  await unlock('');
}
async function unlock(password) {
  try {
    fileKey = await pxFileKey(location.hash, password);
    meta = await pxMeta(fileKey, info.lmeta);
  } catch (e) {
    if (e.message === 'badpassword') return say('That password is wrong.', true);
    return say('This link is incomplete. Ask for it again.', true);
  }
  $('pw').style.display = 'none';
  $('name').textContent = meta.n || 'File';
  $('size').textContent = size(meta.s || 0);
  const m = String(meta.m || '');
  if (m === 'application/pdf') {
    // A PDF opens straight in the browser's own viewer, once decrypted.
    $('spin').style.display = 'block';
    say('');
    const u = await load(false);
    if (u) {
      location.href = u;
    } else {
      $('spin').style.display = 'none';
      $('file').style.display = 'block';
    }
    return;
  }
  $('file').style.display = 'block';
  say('');
  const viewable = /^(image|video|audio)\//.test(m);
  if (viewable && (meta.s || 0) < 300 * 1048576) await load(true);
}
async function load(show) {
  if (url) return url;
  $('get').disabled = true;
  if ($('spin').style.display !== 'block') say('Decrypting…');
  const pieces = [];
  try {
    for (let i = 0; i < info.chunks; i++) {
      $('bar').style.width = Math.round((i / info.chunks) * 100) + '%';
      const r = await fetch('/cloud/l/' + encodeURIComponent(linkId) + '/c/' + i, { cache: 'no-store' });
      if (!r.ok) {
        const j = await r.json().catch(() => ({}));
        throw new Error(j.error || 'Download failed');
      }
      pieces.push(await pxPiece(fileKey, new Uint8Array(await r.arrayBuffer())));
    }
  } catch (e) {
    $('get').disabled = false;
    say(e.message === 'The operation failed for operation-specific reason' ? 'This file is damaged.' : e.message, true);
    return null;
  }
  $('bar').style.width = '100%';
  $('get').disabled = false;
  say('');
  url = URL.createObjectURL(new Blob(pieces, { type: meta.m || 'application/octet-stream' }));
  if (show) preview();
  return url;
}
function preview() {
  const m = String(meta.m || '');
  const box = $('view');
  box.innerHTML = '';
  let el = null;
  if (m.startsWith('image/')) { el = document.createElement('img'); }
  else if (m.startsWith('video/')) { el = document.createElement('video'); el.controls = true; el.playsInline = true; }
  else if (m.startsWith('audio/')) { el = document.createElement('audio'); el.controls = true; }
  else if (m === 'application/pdf') { el = document.createElement('iframe'); }
  if (!el) return;
  el.src = url;
  box.appendChild(el);
}
async function save() {
  const u = await load(false);
  if (!u) return;
  const a = document.createElement('a');
  a.href = u;
  a.download = meta.n || 'file';
  document.body.appendChild(a);
  a.click();
  a.remove();
}
document.addEventListener('DOMContentLoaded', () => {
  $('go').onclick = () => unlock($('pass').value);
  $('pass').onkeydown = (e) => { if (e.key === 'Enter') unlock($('pass').value); };
  $('get').onclick = save;
  start();
});
`;

import { ServerResponse } from "http";

/** Sends one of these pages with tight browser rules (nothing loads from elsewhere). */
export function sendPage(res: ServerResponse, html: string, connect = "'self'"): void {
  res.writeHead(200, {
    "Content-Type": "text/html; charset=utf-8",
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Content-Security-Policy": `default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src blob: data:; media-src blob:; object-src blob:; frame-src blob:; connect-src ${connect}; base-uri 'none'; form-action 'none'`,
  });
  res.end(html);
}

/** The shared look of every page: dark, pink, minimal. */
export const baseStyle = `*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#0b0b0f;color:#f2f2f7;font:16px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
main{width:100%;max-width:560px;padding:24px}
.logo{font-weight:800;font-size:22px;letter-spacing:-.3px;margin-bottom:18px}
.logo span{color:#ff5c9a}
.card{background:#17171c;border:1px solid #2a2a30;border-radius:20px;padding:20px}
button{padding:14px;border:0;border-radius:14px;background:#ff5c9a;color:#000;font-weight:700;font-size:16px;cursor:pointer}
button:disabled{opacity:.5}
button.ghost{background:#2a2a30;color:#f2f2f7}
input{width:100%;padding:13px;border-radius:12px;border:1px solid #2a2a30;background:#0b0b0f;color:#fff;font-size:16px;margin:12px 0}
#msg{color:#8e8e93;margin-top:12px;font-size:14px}
#msg.bad{color:#ff453a}
.foot{color:#636366;font-size:12px;margin-top:16px;text-align:center;line-height:1.7}
.foot a{color:#ff5c9a;text-decoration:none;font-weight:600}
.spin{margin:28px auto 8px;width:44px;height:44px;border-radius:50%;border:4px solid #2a2a30;border-top-color:#ff5c9a;animation:turn .8s linear infinite}
@keyframes turn{to{transform:rotate(360deg)}}`;

export const foot = `<div class="foot">By <a href="https://mistyoz.com" target="_blank" rel="noopener noreferrer">Mistyoz AI</a></div>`;

export const linkPage = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>PeerX</title>
<style>
*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#0b0b0f;color:#f2f2f7;font:16px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
main{width:100%;max-width:560px;padding:24px}
.logo{font-weight:800;font-size:22px;letter-spacing:-.3px;margin-bottom:18px}
.logo span{color:#ff5c9a}
.card{background:#17171c;border:1px solid #2a2a30;border-radius:20px;padding:20px}
#name{font-weight:700;font-size:18px;word-break:break-word}
#size{color:#8e8e93;margin-top:4px;font-size:14px}
.track{height:6px;background:#2a2a30;border-radius:3px;margin:16px 0;overflow:hidden}
#bar{height:100%;width:0;background:#ff5c9a;transition:width .2s}
button{width:100%;padding:14px;border:0;border-radius:14px;background:#ff5c9a;color:#000;font-weight:700;font-size:16px;cursor:pointer}
button:disabled{opacity:.5}
input{width:100%;padding:13px;border-radius:12px;border:1px solid #2a2a30;background:#0b0b0f;color:#fff;font-size:16px;margin:12px 0}
#view{margin-top:16px}
#view img,#view video{max-width:100%;border-radius:12px;display:block}
#view audio{width:100%}
#view iframe{width:100%;height:70vh;border:0;border-radius:12px;background:#fff}
#msg{color:#8e8e93;margin-top:12px;font-size:14px}
#msg.bad{color:#ff453a}
#file,#pw{display:none}
.foot{color:#636366;font-size:12px;margin-top:16px;text-align:center;line-height:1.7}
.foot a{color:#ff5c9a;text-decoration:none;font-weight:600}
#spin{display:none;margin:28px auto 8px;width:44px;height:44px;border-radius:50%;border:4px solid #2a2a30;border-top-color:#ff5c9a;animation:turn .8s linear infinite}
@keyframes turn{to{transform:rotate(360deg)}}
@media (prefers-reduced-motion: reduce){#spin{animation-duration:2.4s}}
</style></head>
<body><main>
<div class="logo">Peer<span>X</span></div>
<div class="card">
  <div id="pw"><div>Password</div><input id="pass" type="password" autocomplete="off"><button id="go">Open</button></div>
  <div id="file"><div id="name"></div><div id="size"></div><div class="track"><div id="bar"></div></div><button id="get">Download</button><div id="view"></div></div>
  <div id="spin" role="status" aria-label="Decrypting"></div>
  <div id="msg">Opening…</div>
</div>
<div class="foot">End-to-end encrypted. Decrypted in your browser.<br>By <a href="https://mistyoz.com" target="_blank" rel="noopener noreferrer">Mistyoz AI</a></div>
</main>
<script>${cloudCore}${page}</script>
</body></html>`;


// ── Short links ─────────────────────────────────────────────────────────────
//
// abcde.peerx.win: the code is the first part of the name. The browser turns
// it into a lookup tag and a key (PBKDF2-SHA256, 100000 rounds, salt
// "peerx-short-v1", 64 bytes: tag = bytes 0-15, key = bytes 32-63; with a
// password the key is PBKDF2(code|password, bytes 16-31, 100000, 32 bytes)),
// fetches the sealed address and opens it. Must match lib/core/cloud/short_link.dart.

export const shortCore = String.raw`
function pxB64u(u) { let s = ''; for (let i = 0; i < u.length; i++) s += String.fromCharCode(u[i]); return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); }
async function pxPbkdf(pass, salt, bits) {
  const base = await crypto.subtle.importKey('raw', new TextEncoder().encode(pass), 'PBKDF2', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'PBKDF2', salt: salt, iterations: 100000, hash: 'SHA-256' }, base, bits));
}
async function pxShortTag(code) {
  const d = await pxPbkdf(code, new TextEncoder().encode('peerx-short-v1'), 512);
  return { tag: pxB64u(d.slice(0, 16)), salt: d.slice(16, 32), key: d.slice(32, 64) };
}
async function pxShortOpen(code, t, password, ct) {
  const raw = password ? await pxPbkdf(code + '|' + password, t.salt, 256) : t.key;
  const k = await pxAes(raw);
  return new TextDecoder().decode(await pxOpen(k, pxB64(ct)));
}
`;

const shortScript = String.raw`
const $ = (id) => document.getElementById(id);
const code = location.hostname.split('.')[0].toLowerCase();
let t = null, info = null;
function say(text, bad) { $('msg').textContent = text; $('msg').className = bad ? 'bad' : ''; }
async function go(password) {
  try {
    const url = await pxShortOpen(code, t, password, info.ct);
    if (!/^https?:\/\//i.test(url)) throw new Error('x');
    $('pw').style.display = 'none';
    $('spin').style.display = 'block';
    say('');
    location.replace(url);
  } catch (e) {
    say(password ? 'That password is wrong.' : 'This link doesn\'t work.', true);
  }
}
async function start() {
  if (!/^[a-z0-9]{5}$/.test(code)) return say('This link doesn\'t work.', true);
  try {
    t = await pxShortTag(code);
    const r = await fetch('/pub/s/' + t.tag, { cache: 'no-store' });
    if (!r.ok) throw new Error('x');
    info = await r.json();
  } catch (e) {
    $('spin').style.display = 'none';
    return say('This link doesn\'t work.', true);
  }
  if (info.pw) {
    $('spin').style.display = 'none';
    $('pw').style.display = 'block';
    say('');
    $('pass').focus();
    return;
  }
  await go('');
}
document.addEventListener('DOMContentLoaded', () => {
  $('go').onclick = () => go($('pass').value);
  $('pass').onkeydown = (e) => { if (e.key === 'Enter') go($('pass').value); };
  start();
});
`;

export const shortPage = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>PeerX</title>
<style>${baseStyle}
#pw{display:none}#pw button{width:100%}
</style></head>
<body><main>
<div class="logo">Peer<span>X</span></div>
<div class="card">
  <div id="pw"><div>Password</div><input id="pass" type="password" autocomplete="off"><button id="go">Open</button></div>
  <div id="spin" class="spin" role="status" aria-label="Opening"></div>
  <div id="msg"></div>
</div>
${foot}
</main>
<script>${cloudCore}${shortCore}${shortScript}</script>
</body></html>`;

// ── Shared folders ──────────────────────────────────────────────────────────
//
// cloud.peerx.win/f/<invite>#k=<folder key>. The browser joins once (a random
// member ID and secret, kept in this browser only), then lists, opens, adds
// and removes its own files. Everything is sealed with the folder key here.
//   item meta = a piece sealed with the folder key: {v, kind, n, m, s, f, t, k, by}
//   folder card = a piece sealed with the folder key: {n: name, o: owner}

export const folderCore = String.raw`
function pxStd(u) { let s = ''; for (let i = 0; i < u.length; i += 8192) s += String.fromCharCode.apply(null, u.subarray(i, i + 8192)); return btoa(s); }
async function pxSeal(raw, plain) {
  const k = await crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv }, k, plain));
  const out = new Uint8Array(12 + ct.length);
  out.set(iv, 0); out.set(ct, 12);
  return out;
}
async function pxOpenJson(raw, sealedStd) {
  return JSON.parse(new TextDecoder().decode(await pxOpen(await pxAes(raw), pxB64(sealedStd))));
}
async function pxSealJson(raw, obj) {
  return pxStd(await pxSeal(raw, new TextEncoder().encode(JSON.stringify(obj))));
}
`;

const folderScript = String.raw`
const $ = (id) => document.getElementById(id);
const CHUNK = 4 * 1024 * 1024;
const invite = location.pathname.split('/').filter(Boolean).pop() || '';
let key = null, me = null, card = {}, items = [], here = '', busy = false;
function say(text, bad) { $('msg').textContent = text; $('msg').className = bad ? 'bad' : ''; }
function size(n) {
  if (n < 1024) return n + ' B';
  if (n < 1048576) return (n / 1024).toFixed(0) + ' KB';
  if (n < 1073741824) return (n / 1048576).toFixed(1) + ' MB';
  return (n / 1073741824).toFixed(2) + ' GB';
}
function auth() { return { Authorization: 'Member ' + me.member + '.' + me.secret }; }
async function api(path, opts) {
  opts = opts || {};
  opts.headers = Object.assign({}, opts.headers || {}, me ? auth() : {});
  opts.cache = 'no-store';
  const r = await fetch(path, opts);
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || 'Something went wrong');
  return j;
}
async function post(path, body) {
  return api(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) });
}
async function start() {
  const q = new URLSearchParams(location.hash.replace(/^#/, ''));
  try { key = pxB64(q.get('k') || ''); } catch (e) { key = null; }
  if (!key || key.length !== 32) return say('This invite is incomplete. Ask for it again.', true);
  try { me = JSON.parse(localStorage.getItem('pxf:' + invite) || 'null'); } catch (e) { me = null; }
  if (!me) {
    try {
      const j = await post('/pub/f/join', { invite: invite, web: true });
      me = { share: j.share, member: j.member, secret: j.secret };
      localStorage.setItem('pxf:' + invite, JSON.stringify(me));
    } catch (e) { return say(e.message, true); }
  }
  $('name').value = localStorage.getItem('pxname') || '';
  await load();
}
async function load() {
  try {
    const j = await api('/pub/f/' + me.share);
    try { card = await pxOpenJson(key, j.meta); } catch (e) { card = {}; }
    const out = [];
    for (const f of j.files) {
      if (!f.done) continue;
      try { const m = await pxOpenJson(key, f.meta); out.push({ id: f.id, chunks: f.chunks, mine: f.mine, m: m }); } catch (e) {}
    }
    items = out;
    $('box').style.display = 'block';
    say('');
    draw();
  } catch (e) {
    if (/not in this shared folder/.test(e.message)) localStorage.removeItem('pxf:' + invite);
    say(e.message, true);
  }
}
function draw() {
  $('title').textContent = card.n || 'Shared folder';
  $('owner').textContent = card.o ? 'From ' + card.o : '';
  $('up').style.display = here ? 'block' : 'none';
  const list = items.filter((i) => (i.m.f || '') === here).sort((a, b) => (a.m.kind === 'folder') !== (b.m.kind === 'folder') ? (a.m.kind === 'folder' ? -1 : 1) : String(a.m.n).localeCompare(String(b.m.n)));
  const box = $('list');
  box.innerHTML = '';
  if (!list.length) { const e = document.createElement('div'); e.className = 'empty'; e.textContent = 'Empty'; box.appendChild(e); }
  for (const i of list) {
    const row = document.createElement('div');
    row.className = 'row';
    const ic = document.createElement('div');
    ic.className = 'ic' + (i.m.kind === 'folder' ? ' dir' : '');
    const t = document.createElement('div');
    t.className = 't';
    const n = document.createElement('div');
    n.className = 'n';
    n.textContent = i.m.n || 'File';
    const s = document.createElement('div');
    s.className = 's';
    s.textContent = [i.m.kind === 'folder' ? '' : size(i.m.s || 0), i.m.by || ''].filter(Boolean).join(' · ');
    t.appendChild(n); t.appendChild(s);
    row.appendChild(ic); row.appendChild(t);
    if (i.mine) {
      const d = document.createElement('button');
      d.className = 'x';
      d.textContent = 'Delete';
      d.onclick = (e) => { e.stopPropagation(); remove(i); };
      row.appendChild(d);
    }
    row.onclick = () => (i.m.kind === 'folder' ? (here = i.id, draw()) : download(i));
    box.appendChild(row);
  }
}
function up() { const cur = items.find((i) => i.id === here); here = cur ? (cur.m.f || '') : ''; draw(); }
function who() { const v = $('name').value.trim().slice(0, 40); localStorage.setItem('pxname', v); return v || 'Guest'; }
async function download(i) {
  if (busy) return;
  busy = true;
  say('Decrypting…');
  try {
    const fk = await pxAes(pxB64(i.m.k));
    const parts = [];
    for (let c = 0; c < i.chunks; c++) {
      const r = await fetch('/pub/f/' + me.share + '/files/' + i.id + '/c/' + c, { headers: auth(), cache: 'no-store' });
      if (!r.ok) throw new Error('Download failed');
      parts.push(await pxOpen(fk, new Uint8Array(await r.arrayBuffer())));
    }
    const url = URL.createObjectURL(new Blob(parts, { type: i.m.m || 'application/octet-stream' }));
    const a = document.createElement('a');
    a.href = url; a.download = i.m.n || 'file';
    document.body.appendChild(a); a.click(); a.remove();
    say('');
  } catch (e) { say(e.message, true); }
  busy = false;
}
async function add(files) {
  if (busy) return;
  busy = true;
  try {
    for (const file of files) {
      say('Uploading ' + file.name + '…');
      const fk = crypto.getRandomValues(new Uint8Array(32));
      const chunks = file.size === 0 ? 1 : Math.ceil(file.size / CHUNK);
      const meta = await pxSealJson(key, { v: 1, kind: 'file', n: file.name, m: file.type || 'application/octet-stream', s: file.size, f: here, t: Date.now(), k: pxStd(fk), by: who() });
      const j = await post('/pub/f/' + me.share + '/files', { size: file.size + chunks * 28, chunks: chunks, meta: meta });
      for (let c = 0; c < chunks; c++) {
        const plain = new Uint8Array(await file.slice(c * CHUNK, (c + 1) * CHUNK).arrayBuffer());
        const body = await pxSeal(fk, plain);
        const r = await fetch('/pub/f/' + me.share + '/files/' + j.id + '/c/' + c, { method: 'PUT', headers: auth(), body: body });
        if (!r.ok) { const e = await r.json().catch(() => ({})); throw new Error(e.error || 'Upload failed'); }
        $('bar').style.width = Math.round(((c + 1) / chunks) * 100) + '%';
      }
      await post('/pub/f/' + me.share + '/files/' + j.id + '/done');
    }
    $('bar').style.width = '0';
    await load();
  } catch (e) { say(e.message, true); }
  busy = false;
}
async function folder() {
  const n = (prompt('Folder name') || '').trim().slice(0, 80);
  if (!n) return;
  try {
    const meta = await pxSealJson(key, { v: 1, kind: 'folder', n: n, m: '', s: 0, f: here, t: Date.now(), by: who() });
    await post('/pub/f/' + me.share + '/files', { size: 0, chunks: 0, meta: meta });
    await load();
  } catch (e) { say(e.message, true); }
}
async function remove(i) {
  if (!confirm('Delete ' + (i.m.n || 'this') + '?')) return;
  try { await post('/pub/f/' + me.share + '/files/' + i.id + '/delete'); await load(); } catch (e) { say(e.message, true); }
}
document.addEventListener('DOMContentLoaded', () => {
  $('pick').onchange = (e) => { add(Array.from(e.target.files || [])); e.target.value = ''; };
  $('add').onclick = () => $('pick').click();
  $('mk').onclick = folder;
  $('up').onclick = up;
  start();
});
`;

export const folderPage = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>PeerX Cloud</title>
<style>${baseStyle}
body{align-items:flex-start}
#box{display:none}
#title{font-weight:700;font-size:20px;word-break:break-word}
#owner{color:#8e8e93;font-size:14px;margin-top:2px}
.bar{display:flex;gap:8px;margin:14px 0}
.bar button{flex:1;padding:11px;font-size:15px}
#up{display:none;background:none;color:#ff5c9a;padding:6px 0;font-size:15px;font-weight:600}
.row{display:flex;align-items:center;gap:12px;padding:10px 0;border-top:1px solid #2a2a30;cursor:pointer}
.ic{width:36px;height:36px;border-radius:9px;background:#2a2a30;flex:none}
.ic.dir{background:#ff5c9a}
.t{flex:1;min-width:0}
.n{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.s{color:#8e8e93;font-size:13px}
.x{background:none;color:#ff453a;padding:6px;font-size:14px;font-weight:600}
.empty{color:#8e8e93;text-align:center;padding:24px 0}
.track{height:4px;background:#2a2a30;border-radius:2px;overflow:hidden}
#bar{height:100%;width:0;background:#ff5c9a}
#name{margin:0 0 4px}
</style></head>
<body><main>
<div class="logo">Peer<span>X</span></div>
<div class="card">
  <div id="box">
    <div id="title"></div><div id="owner"></div>
    <div class="bar"><button id="add">Add files</button><button id="mk" class="ghost">New folder</button></div>
    <input id="name" placeholder="Your name" maxlength="40" autocomplete="off">
    <div class="track"><div id="bar"></div></div>
    <button id="up">Back</button>
    <div id="list"></div>
  </div>
  <input id="pick" type="file" multiple style="display:none">
  <div id="msg">Opening…</div>
</div>
${foot}
</main>
<script>${cloudCore}${folderCore}${folderScript}</script>
</body></html>`;
