// The browser side shared by PeerX Cloud and PeerX Mail on a computer: the
// QR sign-in, the encrypted channel to the Pi, the formats of Cloud files and
// sealed mail, a QR code maker, and an email reader/writer. Plain JS (run in
// the page, and by the tests in Node), no libraries.
//
// Must match: lib/core/cloud/cloud_crypto.dart (pieces, meta),
// lib/core/mail/mail_crypto.dart (sealed boxes, pack), src/web.ts (envelope).

export const webCore = String.raw`
// ── bytes ───────────────────────────────────────────────────────────────────
const pxEnc = new TextEncoder();
const pxDec = new TextDecoder();
function pxB64(u) { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); }
function pxUnB64(s) { s = String(s).replace(/-/g, '+').replace(/_/g, '/').replace(/\s/g, ''); while (s.length % 4) s += '='; const b = atob(s); const u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; }
function pxB64u(u) { return pxB64(u).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); }
function pxCat() { let n = 0; for (const a of arguments) n += a.length; const out = new Uint8Array(n); let o = 0; for (const a of arguments) { out.set(a, o); o += a.length; } return out; }
function pxRand(n) { return crypto.getRandomValues(new Uint8Array(n)); }
function pxB32(u) { const A = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'; let buf = 0, bits = 0, s = ''; for (const b of u) { buf = (buf << 8) | b; bits += 8; while (bits >= 5) { bits -= 5; s += A[(buf >> bits) & 31]; } buf &= (1 << bits) - 1; } if (bits) s += A[(buf << (5 - bits)) & 31]; return s; }
function pxHex(u) { return Array.from(u, (b) => b.toString(16).padStart(2, '0')).join(''); }
async function pxSha256Hex(u) { return pxHex(new Uint8Array(await crypto.subtle.digest('SHA-256', u))); }
function pxFrame(head, body) { const h = pxEnc.encode(JSON.stringify(head)); const n = new Uint8Array(4); new DataView(n.buffer).setUint32(0, h.length); return pxCat(n, h, body || new Uint8Array(0)); }
function pxUnframe(b) { if (b.length < 4) return null; const n = new DataView(b.buffer, b.byteOffset, b.byteLength).getUint32(0); if (4 + n > b.length) return null; return { head: JSON.parse(pxDec.decode(b.subarray(4, 4 + n))), body: b.subarray(4 + n) }; }

// ── AES-GCM pieces: nonce(12) | ct | tag(16) ────────────────────────────────
async function pxAesKey(raw, extractable) { return crypto.subtle.importKey('raw', raw, 'AES-GCM', !!extractable, ['encrypt', 'decrypt']); }
async function pxSealPiece(key, plain, aad) { const iv = pxRand(12); const p = { name: 'AES-GCM', iv }; if (aad) p.additionalData = pxEnc.encode(aad); return pxCat(iv, new Uint8Array(await crypto.subtle.encrypt(p, key, plain))); }
async function pxOpenPiece(key, blob, aad) { if (blob.length < 28) throw new Error('short'); const p = { name: 'AES-GCM', iv: blob.subarray(0, 12) }; if (aad) p.additionalData = pxEnc.encode(aad); return new Uint8Array(await crypto.subtle.decrypt(p, key, blob.subarray(12))); }

// ── X25519 sealed boxes: eph(32) | nonce(12) | ct | tag(16) ──────────────────
// key = HKDF-SHA256(X25519(eph, them), salt = eph | their public, info)
async function pxX25519Private(seed) {
  const pk = pxCat(new Uint8Array([0x30,0x2e,0x02,0x01,0x00,0x30,0x05,0x06,0x03,0x2b,0x65,0x6e,0x04,0x22,0x04,0x20]), seed);
  return crypto.subtle.importKey('pkcs8', pk, { name: 'X25519' }, false, ['deriveBits']);
}
async function pxBoxKey(priv, theirPubRaw, salt, info) {
  const pub = await crypto.subtle.importKey('raw', theirPubRaw, { name: 'X25519' }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: 'X25519', public: pub }, priv, 256));
  const hk = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveKey']);
  return crypto.subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt, info: pxEnc.encode(info) }, hk, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
}
async function pxSealTo(theirPubRaw, plain, info) {
  const eph = await crypto.subtle.generateKey({ name: 'X25519' }, true, ['deriveBits']);
  const ephPub = new Uint8Array(await crypto.subtle.exportKey('raw', eph.publicKey));
  const key = await pxBoxKey(eph.privateKey, theirPubRaw, pxCat(ephPub, theirPubRaw), info || 'peerx-mail');
  const iv = pxRand(12);
  return pxCat(ephPub, iv, new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, plain)));
}
async function pxOpenBox(priv, myPubRaw, blob, info) {
  if (blob.length < 61) throw new Error('short');
  const eph = blob.subarray(0, 32);
  const key = await pxBoxKey(priv, eph, pxCat(eph, myPubRaw), info || 'peerx-mail');
  return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: blob.subarray(32, 44) }, key, blob.subarray(44)));
}
/** Mail's pack: [u32 head length][head JSON][raw email]. */
function pxPack(head, raw) { return pxFrame(head, raw); }
function pxUnpack(b) { const f = pxUnframe(b); if (!f) throw new Error('bad'); return { head: f.head, raw: f.body }; }

// ── The session (kept in this browser's own storage) ────────────────────────
const PXDB = 'peerx-web';
function pxIdb() {
  return new Promise((ok, no) => {
    const r = indexedDB.open(PXDB, 1);
    r.onupgradeneeded = () => { r.result.createObjectStore('kv'); };
    r.onsuccess = () => ok(r.result);
    r.onerror = () => no(r.error);
  });
}
async function pxGet(k) { const db = await pxIdb(); return new Promise((ok) => { const t = db.transaction('kv').objectStore('kv').get(k); t.onsuccess = () => ok(t.result); t.onerror = () => ok(undefined); }); }
async function pxPut(k, v) { const db = await pxIdb(); return new Promise((ok) => { const t = db.transaction('kv', 'readwrite'); t.objectStore('kv').put(v, k); t.oncomplete = () => ok(); t.onerror = () => ok(); }); }
async function pxDel(k) { const db = await pxIdb(); return new Promise((ok) => { const t = db.transaction('kv', 'readwrite'); t.objectStore('kv').delete(k); t.oncomplete = () => ok(); t.onerror = () => ok(); }); }

/** A session from what the phone's box held. Keys stay non-exportable here. */
async function pxSessionFrom(kind, sid, j) {
  const s = {
    kind, sid, id: j.id, until: j.until || 0,
    sk: await pxAesKey(pxUnB64(j.sk)), fk: await pxAesKey(pxUnB64(j.fk)),
    names: j.names || {}, sigs: j.sigs || {}, from: j.from || '', loadImages: j.img !== false, dn: typeof j.dn === 'string' ? j.dn.slice(0, 60) : '',
  };
  if (j.mk) { s.mk = await pxX25519Private(pxUnB64(j.mk)); s.mp = j.mp; }
  // Cloud records: a key each for notes, calendar, and (only if allowed) passwords and codes.
  s.rk = {};
  for (const k of Object.keys(j.rk || {})) s.rk[k] = await pxAesKey(pxUnB64(j.rk[k]));
  return s;
}
async function pxOpenBoxJson(priv, myPubRaw, boxB64) { return JSON.parse(pxDec.decode(await pxOpenBox(priv, myPubRaw, pxUnB64(boxB64), 'peerx-mail'))); }
/** Opens the phone's box and keeps what's in it. */
async function pxTakeBox(kind, priv, myPubRaw, sid, boxB64) { return pxSessionFrom(kind, sid, await pxOpenBoxJson(priv, myPubRaw, boxB64)); }

// ── One sign-in for every PeerX site ────────────────────────────────────────
// Cloud, Mail, Notes, Calendar and Passwords all live on peerx.win, so they
// share this browser's storage: one sign-in, kept on this computer only.
// Under a day it ends when the browser closes (a cookie that lives as long
// as the browser does). A day or more it stays until its time.
function pxAliveOk(v) { return !!v && !!v.alive && typeof document !== 'undefined' && document.cookie.split('; ').includes('pxalive=' + v.alive); }
async function pxShared(k) {
  const v = await pxGet('shared-' + k);
  if (k === 'session' && v && v.short && !pxAliveOk(v)) { await pxDel('shared-' + k); return null; }
  return v === undefined ? null : v;
}
async function pxSharedPut(k, v) {
  if (k === 'session' && v) {
    if (v.short) {
      v.alive = pxB64u(pxRand(16));
      document.cookie = 'pxalive=' + v.alive + '; Path=/; SameSite=Strict' + (location.protocol === 'https:' ? '; Secure' : '');
    } else {
      try { if (navigator.storage && navigator.storage.persist) await navigator.storage.persist(); } catch (x) {}
    }
  }
  await pxPut('shared-' + k, v);
}
async function pxSharedDel(k) { await pxDel('shared-' + k); }

// ── The encrypted channel to the Pi ─────────────────────────────────────────
let pxSession = null;
let pxOnGone = () => {};
async function pxCall(method, path, body, ct) {
  const s = pxSession;
  if (!s) throw Object.assign(new Error('Signed out'), { gone: true });
  let bytes = new Uint8Array(0);
  if (body instanceof Uint8Array) bytes = body;
  else if (body !== undefined && body !== null) { bytes = pxEnc.encode(JSON.stringify(body)); ct = ct || 'application/json'; }
  const env = await pxSealPiece(s.sk, pxFrame({ m: method, p: path, t: Date.now(), ct: ct || (bytes.length ? 'application/octet-stream' : 'application/json') }, bytes), 'px-web-req|' + s.sid);
  let r;
  for (let i = 0; ; i++) {
    try {
      r = await fetch('/web/x', { method: 'POST', headers: { 'x-pxw': s.sid, 'content-type': 'application/octet-stream' }, body: env, cache: 'no-store' });
      break;
    } catch (e) { if (i >= 2) throw new Error("Can't reach PeerX"); await new Promise((ok) => setTimeout(ok, 800 * (i + 1))); }
  }
  if (r.headers.get('content-type') !== 'application/octet-stream') {
    let j = {}; try { j = await r.json(); } catch (e) {}
    if (j.gone) { pxOnGone(j.error || 'Signed out'); throw Object.assign(new Error(j.error || 'Signed out'), { gone: true }); }
    throw new Error(j.error || 'Something went wrong');
  }
  const out = await pxOpenPiece(s.sk, new Uint8Array(await r.arrayBuffer()), 'px-web-res|' + pxB64(env.subarray(0, 12)));
  const f = pxUnframe(out);
  return { status: f.head.s, type: f.head.ct || '', body: f.body };
}
async function pxJson(method, path, body) {
  const r = await pxCall(method, path, body);
  let j = {};
  try { j = JSON.parse(pxDec.decode(r.body)); } catch (e) {}
  if (r.status >= 400) throw Object.assign(new Error(j.error || 'Something went wrong'), { status: r.status });
  return j;
}
async function pxBytes(method, path, body) {
  const r = await pxCall(method, path, body);
  if (r.status >= 400) { let j = {}; try { j = JSON.parse(pxDec.decode(r.body)); } catch (e) {} throw Object.assign(new Error(j.error || 'Something went wrong'), { status: r.status }); }
  return r.body;
}

// ── PeerX Cloud files ───────────────────────────────────────────────────────
const PX_CHUNK = 4 * 1024 * 1024;
function pxLayout(n) { const chunks = n === 0 ? 1 : Math.ceil(n / PX_CHUNK); return { chunks, size: n + chunks * 28 }; }
async function pxOpenMeta(fk, sealed) { try { return JSON.parse(pxDec.decode(await pxOpenPiece(fk, pxUnB64(sealed)))); } catch (e) { return null; } }
async function pxSealMeta(fk, m) { return pxB64(await pxSealPiece(fk, pxEnc.encode(JSON.stringify(m)))); }
/** Every finished file and folder, opened. */
async function pxFiles() {
  const j = await pxJson('GET', '/cloud/files');
  const items = [];
  for (const f of j.files || []) {
    const m = await pxOpenMeta(pxSession.fk, f.meta);
    if (!m) continue;
    items.push({ id: f.id, size: f.size, chunks: f.chunks, done: f.done, at: f.at, meta: m });
  }
  return { items, used: j.used || 0, quota: j.quota || 0 };
}
async function pxDownload(item, onProgress) {
  const key = await pxAesKey(pxUnB64(item.meta.k));
  const parts = [];
  for (let i = 0; i < item.chunks; i++) {
    parts.push(await pxOpenPiece(key, await pxBytes('GET', '/cloud/files/' + item.id + '/c/' + i)));
    if (onProgress) onProgress((i + 1) / item.chunks);
  }
  return parts.length === 1 ? parts[0] : pxCat.apply(null, parts);
}
/** Seals and uploads [bytes] as a new file. Returns its id. */
async function pxUpload(bytes, meta, onProgress) {
  const raw = pxRand(32);
  const key = await pxAesKey(raw);
  const m = Object.assign({ v: 1, kind: 'file', s: bytes.length, t: Date.now(), f: '' }, meta, { k: pxB64(raw) });
  const lay = pxLayout(bytes.length);
  const j = await pxJson('POST', '/cloud/files', { size: lay.size, chunks: lay.chunks, meta: await pxSealMeta(pxSession.fk, m) });
  for (let i = 0; i < lay.chunks; i++) {
    const piece = await pxSealPiece(key, bytes.subarray(i * PX_CHUNK, Math.min(bytes.length, (i + 1) * PX_CHUNK)));
    for (let a = 0; ; a++) {
      try { await pxJson('PUT', '/cloud/files/' + j.id + '/c/' + i, piece); break; } catch (e) { if (a >= 2 || e.gone) throw e; }
    }
    if (onProgress) onProgress((i + 1) / lay.chunks);
  }
  await pxJson('POST', '/cloud/files/' + j.id + '/done', {});
  return j.id;
}

// ── QR codes (byte mode, level M, versions 1-10) ────────────────────────────
const PXQ = [null, [16,10,[[1,16]]],[28,16,[[1,28]]],[44,26,[[1,44]]],[64,18,[[2,32]]],[86,24,[[2,43]]],[108,16,[[4,27]]],[124,18,[[4,31]]],[154,22,[[2,38],[2,39]]],[182,22,[[3,36],[2,37]]],[216,26,[[4,43],[1,44]]]];
const PXA = [null, [], [6,18], [6,22], [6,26], [6,30], [6,34], [6,22,38], [6,24,42], [6,26,46], [6,28,50]];
function pxGf() { const exp = new Array(512), log = new Array(256); let x = 1; for (let i = 0; i < 255; i++) { exp[i] = x; log[x] = i; x <<= 1; if (x & 256) x ^= 0x11d; } for (let i = 255; i < 512; i++) exp[i] = exp[i - 255]; return { exp, log }; }
const PXGF = pxGf();
function pxMul(a, b) { return a && b ? PXGF.exp[PXGF.log[a] + PXGF.log[b]] : 0; }
function pxEcc(data, n) {
  let g = [1];
  for (let i = 0; i < n; i++) { const ng = new Array(g.length + 1).fill(0); for (let j = 0; j < g.length; j++) { ng[j] ^= g[j]; ng[j + 1] ^= pxMul(g[j], PXGF.exp[i]); } g = ng; }
  const r = data.concat(new Array(n).fill(0));
  for (let i = 0; i < data.length; i++) { const c = r[i]; if (c) for (let j = 0; j < g.length; j++) r[i + j] ^= pxMul(g[j], c); }
  return r.slice(data.length);
}
function pxBch(v, poly, deg, dataBits) { let d = v << deg; for (let i = dataBits + deg - 1; i >= deg; i--) if (d & (1 << i)) d ^= poly << (i - deg); return (v << deg) | d; }
/** A QR code for [text] as rows of booleans (true = dark). */
function pxQr(text) {
  const data = Array.from(pxEnc.encode(text));
  let ver = 1;
  while (ver <= 10 && data.length + (ver < 10 ? 2 : 3) > PXQ[ver][0]) ver++;
  if (ver > 10) throw new Error('too long');
  const [cap, ecn, groups] = PXQ[ver];
  const bits = [];
  const put = (v, n) => { for (let i = n - 1; i >= 0; i--) bits.push((v >> i) & 1); };
  put(4, 4); put(data.length, ver < 10 ? 8 : 16);
  for (const b of data) put(b, 8);
  for (let i = 0; i < 4 && bits.length < cap * 8; i++) bits.push(0);
  while (bits.length % 8) bits.push(0);
  const cw = [];
  for (let i = 0; i < bits.length; i += 8) cw.push(parseInt(bits.slice(i, i + 8).join(''), 2));
  for (let p = 0; cw.length < cap; p++) cw.push(p % 2 ? 0x11 : 0xec);
  const blocks = [];
  let o = 0;
  for (const [count, len] of groups) for (let i = 0; i < count; i++) { const d = cw.slice(o, o + len); o += len; blocks.push({ d, e: pxEcc(d, ecn) }); }
  const seq = [];
  const maxD = Math.max.apply(null, blocks.map((b) => b.d.length));
  for (let i = 0; i < maxD; i++) for (const b of blocks) if (i < b.d.length) seq.push(b.d[i]);
  for (let i = 0; i < ecn; i++) for (const b of blocks) seq.push(b.e[i]);
  const size = 17 + 4 * ver;
  const m = [], fixed = [];
  for (let y = 0; y < size; y++) { m.push(new Array(size).fill(false)); fixed.push(new Array(size).fill(false)); }
  const set = (x, y, v) => { m[y][x] = v; fixed[y][x] = true; };
  const finder = (cx, cy) => { for (let dy = -4; dy <= 4; dy++) for (let dx = -4; dx <= 4; dx++) { const x = cx + dx, y = cy + dy; if (x < 0 || y < 0 || x >= size || y >= size) continue; const d = Math.max(Math.abs(dx), Math.abs(dy)); set(x, y, d !== 2 && d !== 4); } };
  finder(3, 3); finder(size - 4, 3); finder(3, size - 4);
  for (let i = 8; i < size - 8; i++) { set(i, 6, i % 2 === 0); set(6, i, i % 2 === 0); }
  const al = PXA[ver];
  for (const ay of al) for (const ax of al) {
    if ((ax === 6 && ay === 6) || (ax === 6 && ay === size - 7) || (ax === size - 7 && ay === 6)) continue;
    for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) set(ax + dx, ay + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
  }
  set(8, size - 8, true);
  for (let i = 0; i < 9; i++) { if (!fixed[8][i]) set(i, 8, false); if (!fixed[i][8]) set(8, i, false); }
  for (let i = 0; i < 8; i++) { set(size - 1 - i, 8, false); set(8, size - 1 - i, false); }
  if (ver >= 7) for (let i = 0; i < 6; i++) for (let j = 0; j < 3; j++) { set(size - 11 + j, i, false); set(i, size - 11 + j, false); }
  const stream = [];
  for (const c of seq) for (let i = 7; i >= 0; i--) stream.push((c >> i) & 1);
  let k = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert++) for (let j = 0; j < 2; j++) {
      const x = right - j;
      const up = ((right + 1) & 2) === 0;
      const y = up ? size - 1 - vert : vert;
      if (fixed[y][x]) continue;
      m[y][x] = k < stream.length ? stream[k] === 1 : false;
      k++;
    }
  }
  const masks = [(x, y) => (x + y) % 2 === 0, (x, y) => y % 2 === 0, (x) => x % 3 === 0, (x, y) => (x + y) % 3 === 0, (x, y) => (Math.floor(y / 2) + Math.floor(x / 3)) % 2 === 0, (x, y) => ((x * y) % 2) + ((x * y) % 3) === 0, (x, y) => (((x * y) % 2) + ((x * y) % 3)) % 2 === 0, (x, y) => (((x + y) % 2) + ((x * y) % 3)) % 2 === 0];
  const place = (mask) => {
    const g = m.map((r) => r.slice());
    for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) if (!fixed[y][x] && masks[mask](x, y)) g[y][x] = !g[y][x];
    const fmt = pxBch((0 << 3) | mask, 0x537, 10, 5) ^ 0x5412;
    const fb = (i) => ((fmt >> i) & 1) === 1;
    for (let i = 0; i <= 5; i++) g[i][8] = fb(i);
    g[7][8] = fb(6); g[8][8] = fb(7); g[8][7] = fb(8);
    for (let i = 9; i < 15; i++) g[8][14 - i] = fb(i);
    for (let i = 0; i < 8; i++) g[8][size - 1 - i] = fb(i);
    for (let i = 8; i < 15; i++) g[size - 15 + i][8] = fb(i);
    g[size - 8][8] = true;
    if (ver >= 7) {
      const v = pxBch(ver, 0x1f25, 12, 6);
      for (let i = 0; i < 18; i++) { const b = ((v >> i) & 1) === 1; const a = Math.floor(i / 3), c = size - 11 + (i % 3); g[a][c] = b; g[c][a] = b; }
    }
    return g;
  };
  const penalty = (g) => {
    let p = 0;
    for (let y = 0; y < size; y++) for (let t = 0; t < 2; t++) {
      let run = 1;
      for (let x = 1; x < size; x++) { const a = t ? g[x][y] : g[y][x], b = t ? g[x - 1][y] : g[y][x - 1]; if (a === b) run++; else { if (run >= 5) p += run - 2; run = 1; } }
      if (run >= 5) p += run - 2;
    }
    for (let y = 0; y < size - 1; y++) for (let x = 0; x < size - 1; x++) { const v = g[y][x]; if (v === g[y][x + 1] && v === g[y + 1][x] && v === g[y + 1][x + 1]) p += 3; }
    let dark = 0; for (const r of g) for (const v of r) if (v) dark++;
    p += Math.floor(Math.abs(dark * 20 - size * size * 10) / (size * size)) * 10;
    return p;
  };
  let best = null, bestP = Infinity;
  for (let i = 0; i < 8; i++) { const g = place(i); const p = penalty(g); if (p < bestP) { bestP = p; best = g; } }
  return best;
}
/** The QR code as an SVG (with a quiet zone). */
function pxQrSvg(text, dark, light) {
  const g = pxQr(text);
  const n = g.length, q = 4, w = n + q * 2;
  let d = '';
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (g[y][x]) d += 'M' + (x + q) + ' ' + (y + q) + 'h1v1h-1z';
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + w + ' ' + w + '" shape-rendering="crispEdges"><rect width="' + w + '" height="' + w + '" fill="' + (light || '#fff') + '"/><path d="' + d + '" fill="' + (dark || '#000') + '"/></svg>';
}

// ── Email: reading ──────────────────────────────────────────────────────────
function pxLatin1(u) { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return s; }
function pxCharset(bytes, cs) {
  cs = String(cs || 'utf-8').toLowerCase().replace(/^"|"$/g, '');
  if (cs === 'us-ascii' || cs === 'ascii') cs = 'utf-8';
  try { return new TextDecoder(cs).decode(bytes); } catch (e) { return pxDec.decode(bytes); }
}
function pxQp(s) {
  s = s.replace(/=\r?\n/g, '');
  const out = [];
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (c === '=' && /^[0-9A-Fa-f]{2}$/.test(s.substr(i + 1, 2))) { out.push(parseInt(s.substr(i + 1, 2), 16)); i += 2; }
    else out.push(s.charCodeAt(i) & 255);
  }
  return new Uint8Array(out);
}
function pxWords(s) {
  return String(s || '').replace(/(=\?[^?]+\?[BbQq]\?[^?]*\?=)\s+(?==\?)/g, '$1').replace(/=\?([^?*]+)(?:\*[^?]*)?\?([BbQq])\?([^?]*)\?=/g, (_, cs, enc, t) => {
    try {
      const bytes = enc.toUpperCase() === 'B' ? pxUnB64(t) : pxQp(t.replace(/_/g, ' '));
      return pxCharset(bytes, cs);
    } catch (e) { return t; }
  });
}
function pxHeaders(text) {
  const h = {};
  const lines = text.replace(/\r\n/g, '\n').split('\n');
  let cur = null;
  for (const l of lines) {
    if (/^[ \t]/.test(l) && cur) { h[cur][h[cur].length - 1] += ' ' + l.trim(); continue; }
    const i = l.indexOf(':');
    if (i <= 0) continue;
    cur = l.slice(0, i).trim().toLowerCase();
    (h[cur] = h[cur] || []).push(l.slice(i + 1).trim());
  }
  return h;
}
function pxParam(v, name) {
  const re = new RegExp('(?:^|;)\\s*' + name + '\\*?=\\s*("([^"]*)"|[^;]*)', 'i');
  const m = re.exec(v || '');
  if (!m) return '';
  let x = m[2] !== undefined ? m[2] : m[1].trim();
  const star = /^([^']*)'[^']*'(.*)$/.exec(x);
  if (star && new RegExp(name + '\\*=', 'i').test(v)) { try { x = decodeURIComponent(star[2]); } catch (e) {} }
  return pxWords(x);
}
/** Splits an email (bytes) into headers and parts. */
function pxParseMail(bytes) {
  const out = { headers: {}, text: '', html: '', files: [], cids: {} };
  const walk = (b, top) => {
    const s = pxLatin1(b);
    let sep = s.indexOf('\r\n\r\n'), skip = 4;
    const sep2 = s.indexOf('\n\n');
    if (sep < 0 || (sep2 >= 0 && sep2 < sep)) { sep = sep2; skip = 2; }
    const headText = sep < 0 ? s : s.slice(0, sep);
    const body = sep < 0 ? new Uint8Array(0) : b.subarray(sep + skip);
    const h = pxHeaders(headText);
    if (top) out.headers = h;
    const ctype = (h['content-type'] || ['text/plain'])[0];
    const type = ctype.split(';')[0].trim().toLowerCase();
    const enc = ((h['content-transfer-encoding'] || [''])[0]).toLowerCase().trim();
    const disp = (h['content-disposition'] || [''])[0];
    if (type.startsWith('multipart/')) {
      const bd = pxParam(ctype, 'boundary');
      if (!bd) return;
      const body1 = pxLatin1(body);
      const marker = '--' + bd;
      let at = body1.indexOf(marker);
      while (at >= 0) {
        let from = at + marker.length;
        if (body1.substr(from, 2) === '--') break;
        if (body1[from] === '\r') from++;
        if (body1[from] === '\n') from++;
        let next = body1.indexOf('\n' + marker, from);
        if (next < 0) next = body1.length;
        let end = next;
        if (body1[end - 1] === '\r') end--;
        walk(body.subarray(from, end), false);
        at = next < body1.length ? next + 1 : -1;
      }
      return;
    }
    let data = body;
    if (enc === 'base64') { try { data = pxUnB64(pxLatin1(body).replace(/[^A-Za-z0-9+/=_-]/g, '')); } catch (e) { data = new Uint8Array(0); } }
    else if (enc === 'quoted-printable') data = pxQp(pxLatin1(body));
    const name = pxParam(disp, 'filename') || pxParam(ctype, 'name');
    const cid = ((h['content-id'] || [''])[0]).replace(/[<>]/g, '').trim();
    const isFile = /^attachment/i.test(disp) || (name && !type.startsWith('text/'));
    if (!isFile && type === 'text/plain' && !out.text) { out.text = pxCharset(data, pxParam(ctype, 'charset')); return; }
    if (!isFile && type === 'text/html' && !out.html) { out.html = pxCharset(data, pxParam(ctype, 'charset')); return; }
    if (type === 'message/rfc822' && !name) { out.files.push({ name: 'message.eml', type, data }); return; }
    if (cid && type.startsWith('image/')) out.cids[cid] = { type, data };
    if (isFile || (!type.startsWith('text/') && !cid)) out.files.push({ name: name || 'file', type, data, inline: !!cid && !/^attachment/i.test(disp) });
  };
  walk(bytes, true);
  return out;
}
function pxHead(m, k) { return pxWords((m.headers[k] || [''])[0]); }
/** "Name <a@b>" list → [{name, addr}]. */
function pxAddrs(v) {
  const out = [];
  const s = pxWords(v || '');
  const re = /\s*(?:"?([^"<,]*?)"?\s*<([^>]+)>|([^\s,<>"]+@[^\s,<>"]+))\s*(?:,|$)/g;
  let m;
  while ((m = re.exec(s)) && m[0]) {
    const addr = (m[2] || m[3] || '').trim().toLowerCase();
    if (addr.includes('@')) out.push({ name: (m[1] || '').trim(), addr });
    if (re.lastIndex >= s.length) break;
  }
  return out;
}
function pxHtmlToText(h) {
  let s = String(h || '').replace(/<(script|style|head)[^>]*>[\s\S]*?<\/\1>/gi, ' ');
  s = s.replace(/<br\s*\/?>|<\/p>|<\/div>|<\/tr>|<\/li>|<\/h[1-6]>|<\/blockquote>/gi, '\n').replace(/<hr[^>]*>/gi, '\n———\n').replace(/<li[^>]*>/gi, '• ').replace(/<\/t[dh]>/gi, ' ').replace(/<[^>]+>/g, '');
  s = s.replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Math.min(+n, 0x10ffff))).replace(/&amp;/g, '&');
  return s.replace(/[ \t]+/g, ' ').replace(/\n\s*\n+/g, '\n\n').trim();
}
function pxBareId(v) { return String(v || '').trim().replace(/^<|>$/g, '').toLowerCase(); }
/** The summary a list needs, from a parsed email. */
function pxSummary(m) {
  const from = pxAddrs((m.headers.from || [''])[0])[0] || { name: '', addr: '' };
  const text = (m.text || pxHtmlToText(m.html)).replace(/\r\n/g, '\n');
  const auth = (m.headers['authentication-results'] || []).concat(m.headers['arc-authentication-results'] || []).join(' ').toLowerCase();
  const date = Date.parse((m.headers.date || [''])[0]);
  return {
    from, to: pxAddrs((m.headers.to || []).join(', ')), cc: pxAddrs((m.headers.cc || []).join(', ')),
    subject: pxHead(m, 'subject').trim(), date: isFinite(date) ? Math.min(date, Date.now() + 86400000) : 0,
    snippet: text.replace(/\s+/g, ' ').trim().slice(0, 160),
    mid: pxBareId((m.headers['message-id'] || [''])[0]), irt: pxBareId((m.headers['in-reply-to'] || [''])[0]),
    refs: ((m.headers.references || [''])[0].match(/<[^>]+>/g) || []).map(pxBareId),
    files: m.files.filter((f) => !f.inline).length,
    list: !!(m.headers['list-id'] || m.headers['list-unsubscribe']),
    unverified: /\bdmarc=fail\b/.test(auth) || (/\bspf=fail\b/.test(auth) && !/\bdkim=pass\b/.test(auth)),
  };
}
function pxSubjectKey(s) { return String(s || '').toLowerCase().replace(/^(\s*(\[\d+\]\s*)?(re|fwd?|aw|sv|antw)(\[\d+\])?\s*:\s*)+/g, '').replace(/\s+/g, ' ').trim(); }

// ── Email: writing ──────────────────────────────────────────────────────────
function pxWordEnc(s) { return /^[\x20-\x7e]*$/.test(s) ? s : '=?UTF-8?B?' + pxB64(pxEnc.encode(s)) + '?='; }
function pxAddrOut(name, addr) { if (!name) return addr; const n = /^[\x20-\x7e]*$/.test(name) ? '"' + name.replace(/["\\]/g, '') + '"' : pxWordEnc(name); return n + ' <' + addr + '>'; }
function pxWrap76(b64) { return b64.replace(/.{1,76}/g, '$&\r\n'); }
function pxRfcDate(d) {
  const days = ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'], mons = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  const off = -d.getTimezoneOffset(), sign = off >= 0 ? '+' : '-', a = Math.abs(off);
  const two = (n) => String(n).padStart(2, '0');
  return days[d.getDay()] + ', ' + d.getDate() + ' ' + mons[d.getMonth()] + ' ' + d.getFullYear() + ' ' + two(d.getHours()) + ':' + two(d.getMinutes()) + ':' + two(d.getSeconds()) + ' ' + sign + two(Math.floor(a / 60)) + two(a % 60);
}
/** Builds an email: text + HTML, and files. Returns bytes. */
function pxBuildMail(o) {
  const b = () => 'px' + pxHex(pxRand(12));
  const alt = b();
  const lines = [];
  lines.push('From: ' + pxAddrOut(o.fromName, o.from));
  lines.push('To: ' + o.to.map((x) => pxAddrOut(x.name, x.addr)).join(', '));
  if (o.cc && o.cc.length) lines.push('Cc: ' + o.cc.map((x) => pxAddrOut(x.name, x.addr)).join(', '));
  lines.push('Subject: ' + pxWordEnc(o.subject || ''));
  lines.push('Date: ' + pxRfcDate(new Date()));
  lines.push('Message-ID: <' + pxHex(pxRand(16)) + '@' + o.from.split('@')[1] + '>');
  if (o.irt) { lines.push('In-Reply-To: <' + o.irt + '>'); lines.push('References: ' + Array.from(new Set((o.refs || []).concat([o.irt]))).map((x) => '<' + x + '>').join(' ')); }
  lines.push('MIME-Version: 1.0');
  const altPart = 'Content-Type: multipart/alternative; boundary="' + alt + '"\r\n\r\n' +
    '--' + alt + '\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n' + pxWrap76(pxB64(pxEnc.encode(o.text))) +
    '--' + alt + '\r\nContent-Type: text/html; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n' + pxWrap76(pxB64(pxEnc.encode(o.html))) +
    '--' + alt + '--\r\n';
  if (!o.files || !o.files.length) return pxEnc.encode(lines.join('\r\n') + '\r\n' + altPart);
  const mix = b();
  let s = lines.join('\r\n') + '\r\nContent-Type: multipart/mixed; boundary="' + mix + '"\r\n\r\n--' + mix + '\r\n' + altPart;
  for (const f of o.files) {
    const n = pxWordEnc(f.name).replace(/"/g, '');
    s += '--' + mix + '\r\nContent-Type: ' + (f.type || 'application/octet-stream') + '; name="' + n + '"\r\nContent-Disposition: attachment; filename="' + n + '"\r\nContent-Transfer-Encoding: base64\r\n\r\n' + pxWrap76(pxB64(f.data));
  }
  s += '--' + mix + '--\r\n';
  return pxEnc.encode(s);
}
`;

/** The look both apps share (light and dark, like the phone). */
export const webStyle = String.raw`
:root{--bg:#fff;--bg2:#f2f2f7;--cell:#fff;--fill:rgba(120,120,128,.12);--fill2:rgba(120,120,128,.2);--label:#000;--label2:rgba(60,60,67,.6);--label3:rgba(60,60,67,.3);--sep:rgba(60,60,67,.18);--accent:#0a84ff;--red:#ff3b30;--green:#34c759;--orange:#ff9500;--shadow:0 8px 30px rgba(0,0,0,.12);color-scheme:light}
@media (prefers-color-scheme:dark){:root{--bg:#000;--bg2:#1c1c1e;--cell:#1c1c1e;--fill:rgba(118,118,128,.24);--fill2:rgba(118,118,128,.36);--label:#fff;--label2:rgba(235,235,245,.6);--label3:rgba(235,235,245,.3);--sep:rgba(84,84,88,.6);--accent:#0a84ff;--red:#ff453a;--green:#30d158;--orange:#ff9f0a;--shadow:0 8px 30px rgba(0,0,0,.5);color-scheme:dark}}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body,#app{margin:0;height:100%;background:var(--bg);color:var(--label);font:15px/1.4 -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif;-webkit-font-smoothing:antialiased}
button{font:inherit;color:inherit;background:none;border:0;cursor:pointer;padding:0}
input,textarea{font:inherit;color:inherit}
.hidden{display:none!important}
.btn{display:inline-flex;align-items:center;justify-content:center;gap:6px;height:34px;padding:0 14px;border-radius:10px;background:var(--fill);font-weight:600;font-size:14px;transition:background .15s,transform .1s}
.btn:hover{background:var(--fill2)}.btn:active{transform:scale(.97)}
.btn.blue{background:var(--accent);color:#fff}.btn.blue:hover{filter:brightness(1.08)}
.btn.red{color:var(--red)}
.icon{width:34px;height:34px;border-radius:9px;display:inline-flex;align-items:center;justify-content:center;color:var(--label2);transition:background .15s}
.icon:hover{background:var(--fill);color:var(--label)}
.icon svg{width:19px;height:19px}
.toast{position:fixed;left:50%;bottom:28px;transform:translateX(-50%) translateY(20px);opacity:0;background:var(--bg2);color:var(--label);padding:10px 18px;border-radius:12px;box-shadow:var(--shadow);font-weight:500;transition:all .25s;z-index:99;pointer-events:none}
.toast.on{opacity:1;transform:translateX(-50%)}
.sign{min-height:100%;display:flex;align-items:center;justify-content:center;padding:32px}
.sign .card{display:flex;gap:48px;align-items:center;max-width:820px}
.sign h1{font-size:30px;margin:0 0 10px;letter-spacing:-.4px}
.sign ol{margin:18px 0 0;padding-left:20px;color:var(--label2);line-height:2}
.sign ol b{color:var(--label)}
.qcol{display:flex;flex-direction:column;align-items:center;gap:12px}
.scode{display:flex;flex-direction:column;align-items:center;gap:8px;max-width:260px}
.scode code{font:600 13px/1.5 ui-monospace,Menlo,monospace;letter-spacing:.5px;text-align:center;word-break:break-all;color:var(--label2);user-select:all}
@media (max-width:760px){.sign{padding:calc(env(safe-area-inset-top) + 20px) 20px 30px;align-items:flex-start}.sign .card{flex-direction:column;gap:22px;text-align:left}.qr{width:200px;height:200px}.sign h1{font-size:24px}}
.qr{width:248px;height:248px;border-radius:20px;background:#fff;padding:10px;box-shadow:var(--shadow);position:relative;flex:none}
.qr svg{width:100%;height:100%;display:block}
.qr .over{position:absolute;inset:0;border-radius:20px;background:rgba(255,255,255,.92);display:flex;align-items:center;justify-content:center;color:#000;font-weight:600;text-align:center;padding:20px}
.brand{display:flex;align-items:center;gap:10px;font-weight:700;font-size:17px}
.brand i{width:30px;height:30px;border-radius:8px;background:linear-gradient(135deg,#5e5ce6,#0a84ff);display:inline-flex;align-items:center;justify-content:center;color:#fff;font-style:normal}
.muted{color:var(--label2)}
.spin{width:22px;height:22px;border:2.5px solid var(--fill2);border-top-color:var(--accent);border-radius:50%;animation:sp 0.8s linear infinite;display:inline-block}
@keyframes sp{to{transform:rotate(360deg)}}
.sheetbg{position:fixed;inset:0;background:rgba(0,0,0,.35);display:flex;align-items:center;justify-content:center;z-index:50;animation:fade .15s}
.sheet{background:var(--bg2);border-radius:16px;box-shadow:var(--shadow);min-width:320px;max-width:92vw;padding:20px;animation:pop .18s}
.sheet h3{margin:0 0 12px;font-size:17px}
.sheet input[type=text]{width:100%;height:38px;border-radius:10px;border:1px solid var(--sep);background:var(--bg);padding:0 12px;outline:none}
.sheet input[type=text]:focus{border-color:var(--accent)}
.sheet .row{display:flex;gap:8px;justify-content:flex-end;margin-top:16px}
@keyframes fade{from{opacity:0}}@keyframes pop{from{transform:scale(.96);opacity:0}}
.menu{position:fixed;background:var(--bg2);border-radius:12px;box-shadow:var(--shadow);padding:6px;min-width:190px;z-index:60;animation:pop .12s;border:.5px solid var(--sep)}
.menu button{display:flex;width:100%;padding:8px 12px;border-radius:8px;text-align:left;font-size:14px}
.menu button:hover{background:var(--accent);color:#fff}
.menu button.red{color:var(--red)}.menu button.red:hover{background:var(--red);color:#fff}
.menu hr{border:0;border-top:.5px solid var(--sep);margin:5px 4px}
.ends{font-size:12px;color:var(--label2)}
`;

/** The sign-in screen and session handling both apps use. */
export const webSignIn = String.raw`
const $ = (id) => document.getElementById(id);
function h(tag, attrs, kids) {
  const e = document.createElement(tag);
  for (const k in attrs || {}) {
    const v = attrs[k];
    if (k === 'class') e.className = v; else if (k === 'text') e.textContent = v; else if (k === 'html') e.innerHTML = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v); else if (v !== false && v !== null && v !== undefined) e.setAttribute(k, v === true ? '' : v);
  }
  for (const c of [].concat(kids || [])) if (c !== null && c !== undefined && c !== false) e.append(c.nodeType ? c : document.createTextNode(String(c)));
  return e;
}
let toastTimer;
function toast(t) { let e = $('toast'); if (!e) { e = h('div', { id: 'toast', class: 'toast' }); document.body.append(e); } e.textContent = t; e.classList.add('on'); clearTimeout(toastTimer); toastTimer = setTimeout(() => e.classList.remove('on'), 2200); }
function esc(s) { return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])); }
function browserLabel() {
  const u = navigator.userAgent;
  const b = /Edg\//.test(u) ? 'Edge' : /OPR\//.test(u) ? 'Opera' : /Firefox\//.test(u) ? 'Firefox' : /Chrome\//.test(u) ? 'Chrome' : /Safari\//.test(u) ? 'Safari' : 'Browser';
  const o = /Mac OS X/.test(u) ? 'macOS' : /Windows/.test(u) ? 'Windows' : /CrOS/.test(u) ? 'ChromeOS' : /Linux/.test(u) ? 'Linux' : /iPhone|iPad/.test(u) ? 'iOS' : /Android/.test(u) ? 'Android' : '';
  return o ? b + ' on ' + o : b;
}
function endsText(until) {
  if (!until) return 'Signed in until you sign out';
  const ms = until - Date.now();
  if (ms <= 0) return 'Ending';
  const m = Math.round(ms / 60000);
  if (m < 60) return 'Ends in ' + Math.max(1, m) + ' min';
  const hrs = Math.round(m / 60);
  if (hrs < 48) return 'Ends in ' + hrs + ' h';
  return 'Ends ' + new Date(until).toLocaleDateString(undefined, { day: 'numeric', month: 'short' });
}

/** Shows the QR until the phone says yes; then resolves with the session. */
async function signIn(kind, root, title, steps) {
  kind = 'a'; // one sign-in, every site
  root.innerHTML = '';
  const qr = h('div', { class: 'qr', id: 'qr' }, h('div', { class: 'over' }, h('span', { class: 'spin' })));
  const codeBox = h('div', { class: 'scode' });
  const phone = /iPhone|iPad|Android/i.test(navigator.userAgent) || matchMedia('(max-width: 760px)').matches;
  const open = h('a', { class: 'btn blue', style: 'height:44px;padding:0 22px;font-size:16px;text-decoration:none' + (phone ? '' : ';display:none'), text: 'Open PeerX' });
  root.append(h('div', { class: 'sign' }, h('div', { class: 'card' }, [
    h('div', { class: 'qcol' }, [qr, codeBox]),
    h('div', {}, [
      h('div', { class: 'brand' }, [h('i', { text: title === 'PeerX Mail' ? '✉' : '☁' }), title]),
      h('h1', { text: 'Sign in with your phone' }),
      h('ol', { html: steps }),
      h('div', { style: 'margin-top:18px' }, open),
    ]),
  ])));
  for (;;) {
    let pair;
    try { pair = await crypto.subtle.generateKey({ name: 'X25519' }, true, ['deriveBits']); }
    catch (e) { qr.innerHTML = '<div class="over">This browser is too old for PeerX. Update it and try again.</div>'; return new Promise(() => {}); }
    const pub = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey));
    let start;
    try {
      const r = await fetch('/web/start', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ pub: pxB64u(pub), kind, label: browserLabel() }) });
      start = await r.json();
      if (!r.ok) throw new Error(start.error || 'x');
    } catch (e) {
      qr.innerHTML = '<div class="over">Can\'t reach PeerX. Retrying…</div>';
      await new Promise((ok) => setTimeout(ok, 4000));
      continue;
    }
    const qrText = 'pxweb:1:' + kind + ':' + start.pid + ':' + pxB64u(pub);
    qr.innerHTML = pxQrSvg(qrText);
    // The same, as a code to copy into the app: the pairing id and a
    // fingerprint of this browser's key (the app checks the key against it).
    const fp = new Uint8Array(await crypto.subtle.digest('SHA-256', pub)).subarray(0, 10);
    const code = 'PX-' + (kind === 'm' ? 'M' : kind === 'a' ? 'A' : 'C') + pxB32(pxCat(pxUnB64(start.pid), fp)).match(/.{1,4}/g).join('-');
    codeBox.innerHTML = '';
    codeBox.append(h('code', { text: code }), h('button', { class: 'btn', text: 'Copy', onclick: () => { navigator.clipboard.writeText(code).then(() => toast('Copied')); } }));
    open.href = 'peerx://web?c=' + encodeURIComponent(qrText);
    const until = Date.now() + start.ttl - 5000;
    while (Date.now() < until) {
      let w;
      try { const r = await fetch('/web/wait/' + start.pid, { cache: 'no-store' }); w = await r.json(); if (r.status === 410) break; }
      catch (e) { await new Promise((ok) => setTimeout(ok, 2000)); continue; }
      if (w.sid && w.box) {
        qr.innerHTML = '<div class="over"><span class="spin"></span></div>';
        try {
          const j = await pxOpenBoxJson(pair.privateKey, pub, w.box);
          const s = await pxSessionFrom(kind, w.sid, j);
          // Under a day: ends when the browser closes. A day or more: kept.
          const short = !!j.until && j.until - Date.now() < 86400000;
          await pxSharedPut('session', { kind, sid: w.sid, j, short });
          return s;
        } catch (e) { break; }
      }
    }
  }
}
async function loadSession(kind) {
  // The sign-in shared by every site first.
  const x = await pxShared('session');
  if (x && x.sid && x.j) {
    if (x.j.until && x.j.until < Date.now()) await pxSharedDel('session');
    else { try { return await pxSessionFrom(x.kind, x.sid, x.j); } catch (e) {} }
  }
  // One from before (this site only): signed in again once, for every site.
  if (await pxGet('session-' + kind)) { await pxDel('session-' + kind); await pxDel('cache-' + kind); }
  return null;
}
async function signOut(kind, tell) {
  try { if (tell && pxSession) await pxJson('POST', '/web/bye', {}); } catch (e) {}
  const shared = pxSession && pxSession.kind === 'a';
  pxSession = null;
  if (shared) await pxSharedDel('session');
  await pxDel('session-' + kind);
  await pxDel('cache-' + kind);
  location.reload();
}
/** Ends this page's session at its time, even if left open. */
function watchEnd(kind) {
  setInterval(() => { if (pxSession && pxSession.until && pxSession.until < Date.now()) signOut(kind, false); }, 15000);
}
const ICONS = {
  link: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M10 14a4 4 0 0 0 5.66 0l3-3a4 4 0 0 0-5.66-5.66l-1 1"/><path d="M14 10a4 4 0 0 0-5.66 0l-3 3a4 4 0 0 0 5.66 5.66l1-1"/></svg>',
  people: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="9" cy="8" r="3.2"/><path d="M3.5 19a5.5 5.5 0 0 1 11 0"/><circle cx="17" cy="9" r="2.4"/><path d="M15.5 14.2A4.5 4.5 0 0 1 21 18.5"/></svg>',
  up: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 16V4M6 10l6-6 6 6M4 20h16"/></svg>',
  folderPlus: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><path d="M12 11v5M9.5 13.5h5"/></svg>',
  grid: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/></svg>',
  list: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01"/></svg>',
  out: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3M10 17l5-5-5-5M15 12H4"/></svg>',
  search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>',
  pencil: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16z"/></svg>',
  trash: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3"/></svg>',
  archive: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="4" rx="1"/><path d="M5 8v11a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V8M10 12h4"/></svg>',
  inbox: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 13l3-8h12l3 8v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><path d="M3 13h5l1 3h6l1-3h5"/></svg>',
  mail: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/></svg>',
  unread: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h9"/><path d="m3 7 9 6 4-2.6"/><circle cx="19" cy="6" r="3" fill="currentColor"/></svg>',
  reply: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 14 4 9l5-5"/><path d="M4 9h10a6 6 0 0 1 6 6v4"/></svg>',
  replyAll: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 14 2 9l5-5"/><path d="M12 14 7 9l5-5"/><path d="M7 9h8a6 6 0 0 1 6 6v4"/></svg>',
  fwd: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 14 5-5-5-5"/><path d="M20 9H10a6 6 0 0 0-6 6v4"/></svg>',
  more: '<svg viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="19" cy="12" r="1.8"/></svg>',
  clip: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m21 11-8.6 8.6a5 5 0 0 1-7-7L14 4a3.3 3.3 0 0 1 4.7 4.7L10 17.3a1.7 1.7 0 0 1-2.3-2.3L15.6 7"/></svg>',
  back: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 5-7 7 7 7"/></svg>',
  close: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>',
  down: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 4v12M6 10l6 6 6-6M4 20h16"/></svg>',
  lock: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M7 10V7a5 5 0 0 1 10 0v3h1a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2zm2 0h6V7a3 3 0 0 0-6 0z"/></svg>',
  spam: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9.5 9.5 5 5M14.5 9.5l-5 5"/></svg>',
  sent: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M22 2 11 13M22 2l-7 20-4-9-9-4z"/></svg>',
  cal: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>',
  shield: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/></svg>',
  pulse: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12h4l3-8 4 16 3-8h4"/></svg>',
  refresh: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M20 11a8 8 0 0 0-14.9-4M4 4v4h4M4 13a8 8 0 0 0 14.9 4M20 20v-4h-4"/></svg>',
};
`;

/** Sends one of these pages: scripts only with this page's nonce. */
export function webPageHtml(title: string, css: string, script: string, nonce: string, imgSrc = "blob: data:", vault = "https://peerx.win"): { html: string; csp: string } {
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="no-referrer"><title>${title}</title><style>${webStyle}${css}</style></head><body><div id="app"></div><script nonce="${nonce}">${webCore}${webSignIn}${script}</script></body></html>`;
  const csp = `default-src 'none'; script-src 'nonce-${nonce}' 'self'; style-src 'unsafe-inline'; img-src ${imgSrc}; media-src blob:; object-src blob:; font-src data:; frame-src blob: about: ${vault}; child-src blob: about:; worker-src 'self' blob:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`;
  return { html, csp };
}
