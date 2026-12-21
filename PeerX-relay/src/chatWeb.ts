// The page a chat link opens: chat.peerx.win/c/<id>#k=<key>. Messages and
// files are sealed with the link's key in the browser (AES-256-GCM, a piece as
// in cloudWeb.ts, base64). Nothing is kept: closing the tab ends the chat.
//
// Sealed messages (must match lib/core/chatlinks/chat_link_service.dart):
//   {k:"hey", name}                      the browser says hello
//   {k:"hi", name, temp}                 the PeerX person answers
//   {k:"text", id, text, at}
//   {k:"file", id, n, m, s, i, of, b}    piece i of "of", b = base64 bytes
//   {k:"end"}                            the PeerX person ended it

import { cloudCore, baseStyle, foot } from "./cloudWeb";

const chatScript = String.raw`
const $ = (id) => document.getElementById(id);
const linkId = location.pathname.split('/').filter(Boolean).pop() || '';
const PIECE = 192 * 1024;
let key = null, ws = null, expires = 0, skew = 0, them = 'PeerX', alive = true, tries = 0;
const files = {};
function vid() {
  let v = sessionStorage.getItem('pxv:' + linkId);
  if (!v) {
    const r = crypto.getRandomValues(new Uint8Array(12));
    let s = ''; for (const b of r) s += String.fromCharCode(b);
    v = btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    sessionStorage.setItem('pxv:' + linkId, v);
  }
  return v;
}
function say(text, bad) { $('msg').textContent = text; $('msg').className = bad ? 'bad' : ''; }
function std(u) { let s = ''; for (let i = 0; i < u.length; i += 8192) s += String.fromCharCode.apply(null, u.subarray(i, i + 8192)); return btoa(s); }
async function seal(obj) {
  const k = await crypto.subtle.importKey('raw', key, 'AES-GCM', false, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv }, k, new TextEncoder().encode(JSON.stringify(obj))));
  const out = new Uint8Array(12 + ct.length); out.set(iv, 0); out.set(ct, 12);
  return std(out);
}
async function unseal(d) {
  return JSON.parse(new TextDecoder().decode(await pxOpen(await pxAes(key), pxB64(d))));
}
function bubble(mine, text, node) {
  const b = document.createElement('div');
  const log = $('log');
  const prev = log.lastElementChild;
  b.className = 'b ' + (mine ? 'me' : 'them') + (prev && prev.classList.contains(mine ? 'me' : 'them') ? ' join' : '');
  if (node) { b.appendChild(node); b.classList.add('media'); } else b.textContent = text;
  const t = document.createElement('span');
  t.className = 'when';
  const d = new Date();
  t.textContent = d.getHours() + ':' + String(d.getMinutes()).padStart(2, '0');
  b.appendChild(t);
  log.appendChild(b);
  $('log').scrollTop = $('log').scrollHeight;
}
function fileNode(name, mime, url) {
  if (/^image\//.test(mime)) { const i = document.createElement('img'); i.src = url; return i; }
  const a = document.createElement('a'); a.href = url; a.download = name; a.textContent = name; return a;
}
async function put(obj) {
  if (!ws || ws.readyState !== 1) throw new Error('Not connected');
  ws.send(JSON.stringify({ t: 'm', d: await seal(obj) }));
}
function tick() {
  if (!expires) { $('timer').textContent = ''; return; }
  const left = Math.max(0, expires - (Date.now() + skew));
  if (!left) { finish('This chat has ended.'); return; }
  const s = Math.floor(left / 1000), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = s % 60;
  $('timer').textContent = 'Ends in ' + (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(x).padStart(2, '0');
}
function finish(text) {
  alive = false;
  try { ws && ws.close(); } catch (e) {}
  $('bar').style.display = 'none';
  say(text, true);
}
function connect() {
  const proto = location.protocol === 'https:' ? 'wss://' : 'ws://';
  ws = new WebSocket(proto + location.host + '/pub/c/ws?l=' + encodeURIComponent(linkId) + '&v=' + vid());
  ws.onopen = () => { tries = 0; };
  ws.onmessage = async (e) => {
    let m; try { m = JSON.parse(e.data); } catch (x) { return; }
    if (m.t === 'gone') return finish('This chat has ended.');
    if (m.t === 'info') {
      expires = m.expires || 0; skew = (m.now || Date.now()) - Date.now();
      $('chat').style.display = 'flex';
      say('');
      put({ k: 'hey', name: ($('who').value || '').trim().slice(0, 40) || 'Guest' }).catch(() => {});
      return;
    }
    if (m.t !== 'm') return;
    let o; try { o = await unseal(m.d); } catch (x) { return; }
    if (o.k === 'hi') {
      them = String(o.name || 'PeerX').slice(0, 40);
      $('them').textContent = them;
      const av = $('av');
      av.textContent = them.charAt(0).toUpperCase();
      if (o.pic && /^[A-Za-z0-9+/=]+$/.test(o.pic)) { av.textContent = ''; const i = document.createElement('img'); i.src = 'data:image/jpeg;base64,' + o.pic; av.appendChild(i); }
      return;
    }
    if (o.k === 'end') return finish('This chat has ended.');
    if (o.k === 'text') return bubble(false, String(o.text || ''));
    if (o.k === 'file') {
      const f = files[o.id] || (files[o.id] = { parts: [], got: 0 });
      if (f.parts[o.i]) return;
      f.parts[o.i] = pxB64(o.b); f.got++;
      if (f.got === o.of) {
        const url = URL.createObjectURL(new Blob(f.parts, { type: o.m || 'application/octet-stream' }));
        bubble(false, '', fileNode(o.n || 'file', o.m || '', url));
        delete files[o.id];
      }
    }
  };
  ws.onclose = () => {
    if (!alive) return;
    say('Reconnecting…');
    setTimeout(connect, Math.min(10000, 1000 * Math.pow(2, tries++)));
  };
}
async function sendText() {
  const t = $('text').value.trim();
  if (!t) return;
  try {
    await put({ k: 'text', id: crypto.getRandomValues(new Uint32Array(2)).join(''), text: t.slice(0, 4000), at: Date.now() });
    bubble(true, t);
    $('text').value = '';
    $('text').style.height = 'auto';
    $('text').focus();
  } catch (e) { say(e.message, true); }
}
async function sendFile(file) {
  if (file.size > 25 * 1048576) return say('Up to 25 MB.', true);
  const id = crypto.getRandomValues(new Uint32Array(2)).join('');
  const of = Math.max(1, Math.ceil(file.size / PIECE));
  try {
    say('Sending…');
    for (let i = 0; i < of; i++) {
      const b = new Uint8Array(await file.slice(i * PIECE, (i + 1) * PIECE).arrayBuffer());
      await put({ k: 'file', id: id, n: file.name, m: file.type || 'application/octet-stream', s: file.size, i: i, of: of, b: std(b) });
      while (ws.bufferedAmount > 1048576) await new Promise((r) => setTimeout(r, 50));
    }
    bubble(true, '', fileNode(file.name, file.type || '', URL.createObjectURL(file)));
    say('');
  } catch (e) { say(e.message, true); }
}
function start() {
  const q = new URLSearchParams(location.hash.replace(/^#/, ''));
  try { key = pxB64(q.get('k') || ''); } catch (e) { key = null; }
  if (!key || key.length !== 32) return say('This link is incomplete. Ask for it again.', true);
  $('join').style.display = 'block';
  say('');
}
document.addEventListener('DOMContentLoaded', () => {
  $('go').onclick = () => { $('join').style.display = 'none'; say('Connecting…'); connect(); setInterval(tick, 1000); };
  $('send').onclick = sendText;
  $('text').onkeydown = (e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); sendText(); } };
  $('text').oninput = () => { const t = $('text'); t.style.height = 'auto'; t.style.height = Math.min(140, t.scrollHeight) + 'px'; };
  $('who').onkeydown = (e) => { if (e.key === 'Enter') $('go').click(); };
  $('attach').onclick = () => $('pick').click();
  $('pick').onchange = (e) => { const f = e.target.files && e.target.files[0]; if (f) sendFile(f); e.target.value = ''; };
  start();
});
`;

export const chatPage = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,interactive-widget=resizes-content">
<meta name="robots" content="noindex,nofollow">
<meta name="theme-color" content="#000000">
<title>PeerX</title>
<style>${baseStyle}
body{display:block;background:#000;height:100vh;height:100dvh;overflow:hidden}
main{max-width:820px;height:100%;margin:0 auto;padding:0;display:flex;flex-direction:column}
.logo{padding:18px 20px 0;margin:0}
.card{flex:1;display:flex;flex-direction:column;min-height:0;background:none;border:0;border-radius:0;padding:0}
#join{display:none;margin:auto;width:100%;max-width:380px;padding:24px}
#join .hello{font-size:28px;font-weight:700;letter-spacing:-.4px;margin-bottom:6px}
#join button{width:100%;background:#3D7BFF;color:#fff}
#join input{background:#1c1c1e;border-color:#1c1c1e}
#chat{display:none;flex:1;flex-direction:column;min-height:0}
.top{display:flex;align-items:center;gap:12px;padding:12px 16px;background:rgba(28,28,30,.92);border-bottom:1px solid #2c2c2e;backdrop-filter:blur(20px)}
#av{width:40px;height:40px;border-radius:50%;background:linear-gradient(135deg,#3D7BFF,#7a5cff);display:flex;align-items:center;justify-content:center;font-weight:700;font-size:17px;overflow:hidden;flex:none}
#av img{width:100%;height:100%;object-fit:cover}
#them{font-weight:600;font-size:17px}
#timer{color:#8e8e93;font-size:13px;font-variant-numeric:tabular-nums}
#log{flex:1;overflow-y:auto;padding:16px 14px;display:flex;flex-direction:column;gap:2px}
.b{position:relative;max-width:min(72%,520px);padding:8px 12px 18px;border-radius:20px;word-wrap:break-word;white-space:pre-wrap;line-height:1.35;font-size:16px;margin-top:8px}
.b.join{margin-top:0}
.b.me{align-self:flex-end;background:#3D7BFF;color:#fff;border-bottom-right-radius:6px}
.b.them{align-self:flex-start;background:#262628;color:#f2f2f7;border-bottom-left-radius:6px}
.b.media{padding:4px 4px 18px}
.b img{max-width:100%;max-height:360px;border-radius:16px;display:block}
.b a{color:inherit;font-weight:600}
.when{position:absolute;right:10px;bottom:4px;font-size:11px;opacity:.6}
#bar{display:flex;gap:8px;align-items:flex-end;padding:10px 12px calc(10px + env(safe-area-inset-bottom));background:rgba(28,28,30,.92);border-top:1px solid #2c2c2e}
#text{flex:1;resize:none;margin:0;padding:10px 14px;border-radius:20px;border:1px solid #3a3a3c;background:#000;color:#fff;font:16px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;max-height:140px;outline:none}
#text:focus{border-color:#3D7BFF}
#attach,#send{width:40px;height:40px;padding:0;border-radius:50%;font-size:22px;line-height:40px;flex:none}
#attach{background:#2c2c2e;color:#f2f2f7}
#send{background:#3D7BFF;color:#fff;font-size:19px}
#msg{text-align:center;padding:0 16px 10px;margin:0}
.foot{margin:0;padding:6px 0 10px}
@media (min-width:900px){
  body{background:#0b0b0f}
  main{height:calc(100vh - 48px);margin:24px auto;border:1px solid #2c2c2e;border-radius:22px;overflow:hidden;background:#000}
}
</style></head>
<body><main>
<div class="logo">Peer<span>X</span></div>
<div class="card">
  <div id="join"><div class="hello">Chat on PeerX</div><input id="who" placeholder="Your name" maxlength="40" autocomplete="off"><button id="go">Start chat</button></div>
  <div id="chat">
    <div class="top"><div id="av">P</div><div><div id="them">PeerX</div><div id="timer"></div></div></div>
    <div id="log"></div>
    <div id="bar"><button id="attach" aria-label="Attach">+</button><textarea id="text" rows="1" placeholder="Message" autocomplete="off"></textarea><button id="send" aria-label="Send">&#8593;</button></div>
  </div>
  <input id="pick" type="file" style="display:none">
  <div id="msg">Opening…</div>
</div>
${foot}
</main>
<script>${cloudCore}${chatScript}</script>
</body></html>`;
