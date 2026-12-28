// PeerX Mail in a browser (mail.peerx.win). Works when Mail keeps its mail
// in PeerX Cloud: each email is a hidden Cloud file, read/folder marks are one
// more. New mail waiting on the server is taken here too (opened with the
// mail key from the phone) and put in Cloud like the phone does.

export const mailCss = String.raw`
.app{display:grid;grid-template-columns:220px 380px 1fr;height:100vh}
.side{background:var(--bg2);display:flex;flex-direction:column;padding:16px 12px;gap:2px;border-right:.5px solid var(--sep);min-width:0}
.side .brand{padding:4px 8px 14px}
.compose{margin:0 2px 12px;height:40px;border-radius:12px;background:var(--accent);color:#fff;font-weight:600;display:flex;align-items:center;justify-content:center;gap:8px;box-shadow:0 4px 14px rgba(10,132,255,.35)}
.compose svg{width:17px;height:17px}
.compose:hover{filter:brightness(1.08)}
.fold{display:flex;align-items:center;gap:10px;padding:7px 10px;border-radius:9px;font-weight:500}
.fold svg{width:18px;height:18px;color:var(--label2)}
.fold.on{background:var(--fill2)}.fold.on svg{color:var(--accent)}
.fold:hover:not(.on){background:var(--fill)}
.fold .n{margin-left:auto;font-size:12px;font-weight:700;color:var(--accent)}
.sideh{font-size:11.5px;font-weight:700;color:var(--label2);text-transform:uppercase;letter-spacing:.4px;padding:16px 10px 6px}
.addr{display:block;width:100%;text-align:left;padding:6px 10px;border-radius:8px;font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:var(--label2)}
.addr.on{color:var(--label);background:var(--fill)}
.addr:hover:not(.on){background:var(--fill)}
.who{margin-top:auto;display:flex;align-items:center;justify-content:space-between;padding:10px;border-top:.5px solid var(--sep)}
.list{border-right:.5px solid var(--sep);display:flex;flex-direction:column;min-width:0}
.lt{display:flex;align-items:center;gap:8px;padding:14px 14px 10px}
.lt h2{margin:0;font-size:21px;flex:1;letter-spacing:-.3px}
.search{display:flex;align-items:center;gap:6px;background:var(--fill);border-radius:10px;padding:0 10px;height:34px;margin:0 14px 8px}
.search svg{width:16px;height:16px;color:var(--label2)}
.search input{border:0;outline:0;background:none;width:100%}
.rows{flex:1;overflow:auto}
.r{display:grid;grid-template-columns:10px 38px 1fr;gap:10px;padding:11px 14px 11px 6px;border-bottom:.5px solid var(--sep);cursor:default;user-select:none}
.r:hover{background:var(--fill)}
.r.on{background:rgba(10,132,255,.14)}
.r .dot{width:8px;height:8px;border-radius:50%;background:var(--accent);margin-top:15px}
.av{width:38px;height:38px;border-radius:50%;display:flex;align-items:center;justify-content:center;color:#fff;font-weight:700;font-size:16px;flex:none}
.r .l1{display:flex;align-items:center;gap:6px}
.r .nm{font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;flex:1}
.r.u .nm,.r.u .sb{font-weight:700}
.r .tm{font-size:12px;color:var(--label2);flex:none}
.r.u .tm{color:var(--accent);font-weight:600}
.r .sb{font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.r .sn{font-size:13.5px;color:var(--label2);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.cnt{font-size:11px;color:var(--label2);border:1px solid var(--label3);border-radius:5px;padding:0 4px;font-weight:600}
.tag{font-size:11px;font-weight:600;border-radius:5px;padding:1px 6px;background:rgba(10,132,255,.14);color:var(--accent)}
.read{display:flex;flex-direction:column;min-width:0;background:var(--bg)}
.rt{display:flex;align-items:center;gap:4px;padding:10px 16px;border-bottom:.5px solid var(--sep);min-height:55px}
.rb{flex:1;overflow:auto;padding:8px 22px 40px}
.subj{font-size:24px;font-weight:700;letter-spacing:-.4px;margin:14px 4px 6px;line-height:1.25}
.tags{display:flex;gap:6px;margin:0 4px 14px;flex-wrap:wrap}
.tags span{font-size:11.5px;font-weight:600;border-radius:6px;padding:2px 8px;background:var(--fill);color:var(--label2)}
.msg{border:.5px solid var(--sep);border-radius:16px;margin:8px 0;background:var(--cell);overflow:hidden}
@media (prefers-color-scheme:dark){.msg{background:var(--bg2)}}
.mh{display:flex;gap:12px;padding:14px 16px;cursor:default}
.mh .meta{flex:1;min-width:0}
.mh .from{font-weight:600}
.mh .to{font-size:13px;color:var(--label2);cursor:pointer;display:inline-flex;align-items:center;gap:3px}
.mh .tm{font-size:12.5px;color:var(--label2);white-space:nowrap}
.mh .sn{font-size:13.5px;color:var(--label2);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.det{margin:0 16px 10px;padding:10px 12px;background:var(--fill);border-radius:10px;font-size:13px;display:grid;grid-template-columns:46px 1fr;gap:3px 8px}
.det b{color:var(--label2);font-weight:500}
.mb{padding:2px 16px 16px}
.mb .plain{white-space:pre-wrap;word-wrap:break-word;line-height:1.5;font-size:15px}
.mb .plain a,.mb a{color:var(--accent)}
.mb iframe{width:100%;border:0;display:block;min-height:40px;background:transparent}
.mb iframe.orig{background:#fff;border-radius:10px}
.quote{display:inline-block;margin-top:8px;padding:0 10px;border-radius:8px;background:var(--fill);color:var(--label2);font-weight:800;letter-spacing:1px}
.qt{margin-top:8px;padding-left:12px;border-left:2px solid var(--sep);color:var(--label2);white-space:pre-wrap}
.warn{margin:0 16px 10px;padding:9px 12px;border-radius:10px;background:rgba(255,149,0,.14);color:var(--orange);font-size:13px;font-weight:600}
.imgs{margin:0 16px 10px;padding:6px 6px 6px 12px;border-radius:10px;background:var(--fill);font-size:13px;display:flex;align-items:center;gap:8px;color:var(--label2)}
.atts{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:8px;padding:6px 16px 16px}
.att{display:flex;align-items:center;gap:10px;padding:8px;border-radius:12px;background:var(--fill);cursor:pointer;min-width:0}
.att:hover{background:var(--fill2)}
.att .ic{width:38px;height:38px;border-radius:8px;display:flex;align-items:center;justify-content:center;font-size:10px;font-weight:800;color:#fff;flex:none;overflow:hidden}
.att .ic img{width:100%;height:100%;object-fit:cover}
.att .n{font-size:13px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.att small{color:var(--label2);font-size:11.5px}
.more{display:flex;align-items:center;gap:10px;margin:6px 0;color:var(--label2)}
.more:before,.more:after{content:"";flex:1;border-top:.5px solid var(--sep)}
.more button{background:var(--fill);border-radius:14px;padding:4px 12px;font-size:13px;font-weight:600;color:var(--label)}
.replies{display:flex;gap:8px;margin-top:16px}
.replies .btn{flex:1;height:40px;border-radius:12px}
.replies svg{width:17px;height:17px}
.none{flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;color:var(--label3);gap:10px}
.none svg{width:60px;height:60px}
.cw{position:fixed;right:24px;bottom:0;width:600px;max-width:calc(100vw - 32px);height:min(640px,calc(100vh - 40px));background:var(--bg);border-radius:14px 14px 0 0;box-shadow:0 10px 50px rgba(0,0,0,.35);display:flex;flex-direction:column;z-index:30;border:.5px solid var(--sep);animation:up .2s}
.cw.big{right:50%;transform:translateX(50%);width:900px;height:calc(100vh - 60px);bottom:30px;border-radius:14px}
@keyframes up{from{transform:translateY(30px);opacity:0}}
.cwt{display:flex;align-items:center;gap:6px;padding:10px 12px 10px 18px;background:var(--bg2);border-radius:14px 14px 0 0;font-weight:600}
.cwt .t{flex:1}
.fld{display:flex;align-items:center;gap:8px;padding:4px 18px;border-bottom:.5px solid var(--sep);min-height:42px;flex-wrap:wrap;position:relative}
.fld>label{color:var(--label2);width:54px;flex:none;font-size:14px}
.fld input{border:0;outline:0;background:none;flex:1;min-width:140px;height:32px}
.fld select{border:0;outline:0;background:none;flex:1;height:32px;font:inherit;color:inherit}
.chip{display:inline-flex;align-items:center;gap:5px;background:var(--fill);border-radius:14px;padding:3px 6px 3px 10px;font-size:13.5px}
.chip button{color:var(--label2);font-size:15px;line-height:1;padding:0 3px}
.chip.lock{background:rgba(52,199,89,.16)}
.sug{position:absolute;left:80px;top:100%;background:var(--bg2);border-radius:12px;box-shadow:var(--shadow);z-index:5;min-width:300px;padding:5px;border:.5px solid var(--sep)}
.sug button{display:flex;align-items:center;gap:10px;width:100%;padding:6px 8px;border-radius:8px;text-align:left}
.sug button.on,.sug button:hover{background:var(--fill)}
.sug .av{width:28px;height:28px;font-size:12px}
.sug small{color:var(--label2);display:block;font-size:12px}
.tb{display:flex;align-items:center;gap:2px;padding:6px 12px;border-bottom:.5px solid var(--sep);flex-wrap:wrap}
.tb button{min-width:32px;height:30px;border-radius:7px;font-size:14px;display:inline-flex;align-items:center;justify-content:center;padding:0 6px}
.tb button:hover{background:var(--fill)}
.tb button.on{background:rgba(10,132,255,.16);color:var(--accent)}
.tb i{width:1px;height:18px;background:var(--sep);margin:0 5px}
.tb select{height:30px;border:0;background:var(--fill);border-radius:7px;font:inherit;font-size:13px;color:inherit;padding:0 6px}
.tb input[type=color]{width:30px;height:28px;border:0;background:none;padding:0;cursor:pointer}
.ed{flex:1;overflow:auto;padding:14px 18px;outline:none;line-height:1.5;font-size:15px}
.ed blockquote{margin:4px 0 4px 2px;border-left:3px solid var(--sep);padding-left:10px;color:var(--label2)}
.ed hr{border:0;border-top:1px solid var(--sep)}
.ed a{color:var(--accent)}
.cwq{padding:0 18px 8px}
.cwq .qbody{max-height:220px;overflow:auto;border-left:2px solid var(--sep);padding-left:10px;margin-top:6px;color:var(--label2);font-size:13.5px}
.files{display:flex;gap:6px;flex-wrap:wrap;padding:6px 18px}
.cwb{display:flex;align-items:center;gap:8px;padding:10px 14px;border-top:.5px solid var(--sep)}
.notice{max-width:440px;text-align:center;display:flex;flex-direction:column;gap:14px;align-items:center}
.notice h2{margin:0;font-size:22px}
@media (max-width:1100px){.app{grid-template-columns:200px 320px 1fr}}
.monly{display:none!important}
@media (max-width:820px){
  .monly{display:inline-flex!important}
  .app{grid-template-columns:1fr;height:100dvh}
  .side,.read{display:none}
  .app.reading .list{display:none}.app.reading .read{display:flex}
  .app.side-open .side{display:flex;position:fixed;inset:0 22% 0 0;z-index:45;box-shadow:var(--shadow);padding-top:calc(env(safe-area-inset-top) + 16px)}
  .app.side-open:after{content:"";position:fixed;inset:0 0 0 78%;background:rgba(0,0,0,.3);z-index:44}
  .lt{padding:calc(env(safe-area-inset-top) + 10px) 10px 8px}
  .lt h2{font-size:20px}
  .rows{padding-bottom:env(safe-area-inset-bottom)}
  .rt{padding-top:calc(env(safe-area-inset-top) + 8px)}
  .rb{padding:6px 12px calc(env(safe-area-inset-bottom) + 30px)}
  .subj{font-size:21px}
  .atts{grid-template-columns:1fr}
  .cw,.cw.big{inset:0;right:0;width:100%;max-width:100%;height:100dvh;border-radius:0;transform:none;bottom:0}
  .cwt{padding-top:calc(env(safe-area-inset-top) + 10px);border-radius:0}
  .cwb{padding-bottom:calc(env(safe-area-inset-bottom) + 10px)}
  .sug{left:10px;right:10px;min-width:0}
}
`;

export const mailScript = String.raw`
const KIND = 'm';
const DOMAIN = 'peerx.win';
const app = $('app');
const FOLDERS = [['inbox', 'Inbox', 'inbox'], ['sent', 'Sent', 'sent'], ['archive', 'Archive', 'archive'], ['spam', 'Spam', 'spam'], ['trash', 'Trash', 'trash']];
let me = null;               // /mail/me
let mailSid = '';
let mails = new Map();       // hash -> { hash, item ids, kind, rc, e2e, s: summary }
let flags = {};              // hash -> { f, r }
let localChanges = {};       // hash -> { f?, r?, gone? } not yet saved
let folder = 'inbox', inbox = 'all', query = '', openThread = '';
let stateItems = [];
let loading = true, syncing = false, sideOpen = false;
const MENU = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 7h16M4 12h16M4 17h16"/></svg>';
const raws = new Map();      // hash -> bytes (recently opened)

const COLORS = ['#3D7BFF', '#30D158', '#FF9F0A', '#FF375F', '#5E5CE6', '#64D2FF', '#BF5AF2', '#FF6B35'];
function hashCode(s) { let x = 0; for (let i = 0; i < s.length; i++) x = (x * 31 + s.charCodeAt(i)) | 0; return Math.abs(x); }
const PX_LOGO = 'data:image/png;base64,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';
// Pictures people chose for their PeerX Mail address (same maths as the app's mail_pic.dart).
const picCache = new Map();
function pxFnv(str) { let h = 0x811c9dc5; for (const c of pxEnc.encode(str)) { h ^= c; h = Math.imul(h, 0x01000193) >>> 0; } return h >>> 0; }
function pxRandom(a) { return () => { a = (a + 0x6d2b79f5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
function pxGrad(addr, style, seed) {
  const r = pxRandom((pxFnv(addr.toLowerCase()) ^ seed) >>> 0);
  const hh = r() * 360;
  const c = (dh, s, l) => 'hsl(' + (((hh + dh) % 360) + 360) % 360 + ',' + s * 100 + '%,' + l * 100 + '%)';
  const svg = (defs, body) => '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><defs>' + defs + '</defs>' + body + '</svg>';
  switch (style % 6) {
    case 0: return svg('<linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="' + c(0, .85, .58) + '"/><stop offset="1" stop-color="' + c(70, .8, .52) + '"/></linearGradient>', '<rect width="100" height="100" fill="url(#g)"/>');
    case 1: return svg('<linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="' + c(0, .9, .62) + '"/><stop offset=".5" stop-color="' + c(35, .85, .55) + '"/><stop offset="1" stop-color="' + c(85, .7, .45) + '"/></linearGradient>', '<rect width="100" height="100" fill="url(#g)"/>');
    case 2: return svg('<radialGradient id="g" cx=".3" cy=".3" r=".8"><stop offset="0" stop-color="' + c(25, .9, .75) + '"/><stop offset=".55" stop-color="' + c(0, .75, .45) + '"/><stop offset="1" stop-color="' + c(-20, .7, .25) + '"/></radialGradient>', '<rect width="100" height="100" fill="url(#g)"/>');
    case 3: return '<div style="width:100%;height:100%;background:conic-gradient(from 90deg,' + c(0, .85, .55) + ',' + c(120, .85, .55) + ',' + c(240, .85, .55) + ',' + c(0, .85, .55) + ')"></div>';
    case 4: {
      let b = '<rect width="100" height="100" fill="' + c(0, .75, .5) + '"/>';
      for (let i = 0; i < 3; i++) { const ang = r() * 360, dx = (r() - .5) * 90, dy = (r() - .5) * 90; b += '<rect x="-55" y="-27.5" width="110" height="55" fill="' + c(35 * (i + 1), .8, .45 + .08 * i) + '" transform="translate(' + (50 + dx) + ' ' + (50 + dy) + ') rotate(' + ang + ')"/>'; }
      return svg('', b);
    }
    default: {
      const ang = r() * 180;
      return '<div style="width:100%;height:100%;background:linear-gradient(' + (ang + 90) + 'deg,' + c(0, .8, .55) + ' 50%,' + c(180, .75, .5) + ' 50%)"></div>';
    }
  }
}
async function loadPic(addr) {
  if (picCache.has(addr)) return picCache.get(addr);
  const p = pxJson('GET', '/mail/picture?addr=' + encodeURIComponent(addr)).catch(() => ({ k: 'none' }));
  picCache.set(addr, p);
  return p;
}
function avatar(name, addr) {
  const a = (addr || '').toLowerCase();
  const el = avatarPlain(name, addr);
  if (a.endsWith('@' + DOMAIN) && a !== 'hello@' + DOMAIN && typeof pxJson === 'function' && pxSession) {
    loadPic(a).then((p) => {
      if (!p || p.k === 'none') return;
      el.style.background = 'none';
      el.style.overflow = 'hidden';
      el.textContent = '';
      if (p.k === 'photo') el.append(h('img', { src: 'data:image/jpeg;base64,' + p.d, alt: '', style: 'width:100%;height:100%;object-fit:cover' }));
      else el.innerHTML = pxGrad(a, p.s, p.n).replace('<svg ', '<svg width="100%" height="100%" ');
    });
  }
  return el;
}
function avatarPlain(name, addr) { if (addr === 'hello@' + DOMAIN) { const a = h('div', { class: 'av', style: 'background:#000;overflow:hidden' }, h('img', { src: PX_LOGO, alt: 'PeerX', style: 'width:100%;height:100%' })); return a; } const t = (name || addr || '?').trim(); return h('div', { class: 'av', style: 'background:' + COLORS[hashCode(addr || '') % COLORS.length], text: (t[0] || '?').toUpperCase() }); }
function mailTime(ms) {
  if (!ms) return '';
  const d = new Date(ms), n = new Date();
  const day = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const diff = Math.round((day(n) - day(d)) / 86400000);
  if (diff === 0) return d.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' });
  if (diff === 1) return 'Yesterday';
  if (diff < 7) return d.toLocaleDateString(undefined, { weekday: 'short' });
  return d.toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: d.getFullYear() === n.getFullYear() ? undefined : '2-digit' });
}
function fullTime(ms) { return ms ? new Date(ms).toLocaleString(undefined, { day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit' }) : ''; }
function size(n) { return n < 1024 ? n + ' B' : n < 1048576 ? Math.round(n / 1024) + ' KB' : (n / 1048576).toFixed(1) + ' MB'; }
function mine() { const s = new Set(); for (const a of me.addresses || []) if (a.kind === 'mail') s.add(a.name + '@' + DOMAIN); for (const a of me.aliases || []) { const p = (me.addresses || []).find((x) => x.name === a.parent); if (p && p.kind === 'mail' && a.on) s.add(a.name + '@' + DOMAIN); } return s; }
function baseRc(rc) { return String(rc || '').replace(/\+[^@]*@/, '@'); }
function inboxOf(rc) {
  const local = baseRc(rc).split('@')[0];
  if ((me.addresses || []).some((a) => a.name === local)) return local;
  const al = (me.aliases || []).find((a) => a.name === local);
  return al ? al.parent : local;
}

// ── Cloud storage of mail ──
const STATE = 'peerx-mail-state';
async function summaryCache() { const c = await pxGet('cache-m'); if (!c || c.id !== pxSession.id) return {}; try { return JSON.parse(pxDec.decode(await pxOpenPiece(pxSession.fk, c.blob))); } catch (e) { return {}; } }
async function saveSummaryCache() {
  const out = {};
  for (const [hsh, m] of mails) out[hsh] = m.s;
  await pxPut('cache-m', { id: pxSession.id, blob: await pxSealPiece(pxSession.fk, pxEnc.encode(JSON.stringify(out))) });
}
async function load(first) {
  const r = await pxFiles();
  const hidden = r.items.filter((i) => i.done && i.meta.h);
  const cache = first ? await summaryCache() : null;
  const seen = new Set();
  const todo = [];
  for (const it of hidden) {
    if (!it.meta.n.startsWith('mail-')) continue;
    const hsh = it.meta.n.slice(5);
    seen.add(hsh);
    let head = {};
    const semi = (it.meta.m || '').indexOf(';');
    if (semi > 0) { try { head = JSON.parse(it.meta.m.slice(semi + 1)); } catch (e) {} }
    const cur = mails.get(hsh);
    if (cur) { if (!cur.items.includes(it.id)) cur.items.push(it.id); continue; }
    const m = { hash: hsh, items: [it.id], item: it, kind: head.kind || 'in', rc: head.rc || '', e2e: head.e2e === true, s: cache && cache[hsh] };
    mails.set(hsh, m);
    if (!m.s) todo.push(m);
  }
  for (const hsh of [...mails.keys()]) if (!seen.has(hsh)) mails.delete(hsh);
  stateItems = hidden.filter((i) => i.meta.n === STATE).sort((a, b) => (b.meta.t || 0) - (a.meta.t || 0));
  if (stateItems.length) {
    try { flags = JSON.parse(pxDec.decode(await pxDownload(stateItems[0]))); } catch (e) {}
  }
  for (const [hsh, c] of Object.entries(localChanges)) flags[hsh] = Object.assign({}, flags[hsh], c);
  let done = 0;
  const work = async () => {
    for (;;) {
      const m = todo.shift();
      if (!m) return;
      try {
        const b = await pxDownload(m.item);
        raws.set(m.hash, b);
        m.s = pxSummary(pxParseMail(b));
      } catch (e) { m.s = { from: { name: '', addr: '' }, to: [], cc: [], subject: "(Couldn't open)", date: m.item.meta.t || 0, snippet: '', refs: [], files: 0 }; }
      if (++done % 15 === 0) render();
    }
  };
  if (todo.length) { await Promise.all([work(), work(), work(), work(), work(), work()]); await saveSummaryCache(); }
}
function folderOf(m) { const f = flags[m.hash]; if (f && f.f) return m.kind === 'sent' && f.f === 'inbox' ? 'sent' : f.f; return m.kind === 'sent' ? 'sent' : (m.s && m.s.unverified ? 'spam' : 'inbox'); }
function isRead(m) { const f = flags[m.hash]; return m.kind === 'sent' || !!(f && f.r); }
function mark(list, change) {
  for (const m of list) { localChanges[m.hash] = Object.assign({}, localChanges[m.hash], change); flags[m.hash] = Object.assign({}, flags[m.hash], change); }
  saveSoon();
  render();
}
let saveTimer = null;
function saveSoon() { clearTimeout(saveTimer); saveTimer = setTimeout(saveFlags, 2500); }
async function saveFlags() {
  const changes = localChanges;
  if (!Object.keys(changes).length) return;
  localChanges = {};
  try {
    const r = await pxFiles();
    const sts = r.items.filter((i) => i.done && i.meta.h && i.meta.n === STATE).sort((a, b) => (b.meta.t || 0) - (a.meta.t || 0));
    let latest = {};
    if (sts.length) { try { latest = JSON.parse(pxDec.decode(await pxDownload(sts[0]))); } catch (e) {} }
    for (const [hsh, c] of Object.entries(changes)) {
      if (c.gone) { delete latest[hsh]; continue; }
      latest[hsh] = Object.assign({ f: (flags[hsh] || {}).f || 'inbox', r: false }, latest[hsh], c);
    }
    flags = Object.assign({}, latest);
    await pxUpload(pxEnc.encode(JSON.stringify(latest)), { n: STATE, m: 'application/json', h: 1 });
    for (const s of sts) { try { await pxJson('POST', '/cloud/files/' + s.id + '/delete', {}); } catch (e) {} }
  } catch (e) {
    localChanges = Object.assign({}, changes, localChanges);
    if (!e.gone) saveSoon();
  }
}

/** New mail waiting on the server: opened here and put in Cloud. */
async function takeWaiting() {
  if (!mailSid || !pxSession.mk) return 0;
  let list;
  try { list = (await pxJson('GET', '/mail/waiting?sid=' + mailSid)).items || []; }
  catch (e) { if (e.status === 409) { me.mode = 'device'; render(); } return 0; }
  const ids = [];
  let n = 0;
  for (const w of list) {
    try {
      const blob = await pxBytes('GET', '/mail/waiting/' + w.id + '?sid=' + mailSid);
      let p;
      try { p = pxUnpack(await pxOpenBox(pxSession.mk, pxUnB64(pxSession.mp), blob, 'peerx-mail')); }
      catch (e) { ids.push(w.id); continue; } // not for this key: let go
      const hsh = (await pxSha256Hex(p.raw)).slice(0, 32);
      if (!mails.has(hsh)) {
        const kind = p.head.k === 'move' ? (p.head.kind || 'in') : 'in';
        const head = { kind, rc: p.head.to || p.head.rc || '', e2e: p.head.e2e === true };
        const id = await pxUpload(p.raw, { n: 'mail-' + hsh, m: 'message/rfc822;' + JSON.stringify(head), h: 1 });
        raws.set(hsh, p.raw);
        const s = pxSummary(pxParseMail(p.raw));
        mails.set(hsh, { hash: hsh, items: [id], item: null, kind, rc: head.rc, e2e: head.e2e, s });
        n++;
      }
      ids.push(w.id);
    } catch (e) { if (e.gone) throw e; }
  }
  if (ids.length) { try { await pxJson('POST', '/mail/ack', { sid: mailSid, ids }); } catch (e) {} }
  if (n) saveSummaryCache();
  return n;
}
async function sync(first) {
  if (syncing) return;
  syncing = true;
  try {
    if (!first) { try { me = await pxJson('GET', '/mail/me'); } catch (e) { if (e.gone) return; } }
    if (me.mode !== 'cloud') { render(); return; }
    await load(first);
    loading = false;
    render();
    if (await takeWaiting()) render();
  } catch (e) { if (!e.gone) toast(e.message); }
  finally { syncing = false; loading = false; }
}

// ── Threads ──
function threads() {
  const all = [...mails.values()].filter((m) => m.s);
  const byMid = new Map();
  const parent = new Map();
  const find = (x) => { while (parent.get(x) !== x) { parent.set(x, parent.get(parent.get(x))); x = parent.get(x); } return x; };
  const union = (a, b) => { a = find(a); b = find(b); if (a !== b) parent.set(a, b); };
  for (const m of all) parent.set(m.hash, m.hash);
  for (const m of all) if (m.s.mid) byMid.set(m.s.mid, m.hash);
  for (const m of all) for (const r of [m.s.irt].concat(m.s.refs || [])) { const o = r && byMid.get(r); if (o) union(m.hash, o); }
  const other = (m) => m.kind === 'sent' ? ((m.s.to[0] || {}).addr || '') : m.s.from.addr;
  const bySubj = new Map();
  for (const m of all.slice().sort((a, b) => a.s.date - b.s.date)) {
    const k = pxSubjectKey(m.s.subject);
    if (!k) continue;
    const key = k + '|' + other(m);
    const prev = bySubj.get(key);
    if (prev && Math.abs(prev.s.date - m.s.date) < 60 * 86400000) union(m.hash, prev.hash);
    bySubj.set(key, m);
  }
  const groups = new Map();
  for (const m of all) { const r = find(m.hash); if (!groups.has(r)) groups.set(r, []); groups.get(r).push(m); }
  for (const g of groups.values()) g.sort((a, b) => a.s.date - b.s.date);
  return groups;
}
function listFor(groups) {
  const out = [];
  const q = query.trim().toLowerCase();
  for (const [id, g] of groups) {
    const inF = g.filter((m) => folderOf(m) === folder && !flags[m.hash]?.gone);
    if (!inF.length) continue;
    if (inbox !== 'all' && !inF.some((m) => m.kind === 'sent' || inboxOf(m.rc) === inbox)) continue;
    if (q && !g.some((m) => (m.s.subject + ' ' + m.s.from.name + ' ' + m.s.from.addr + ' ' + m.s.snippet + ' ' + m.s.to.map((x) => x.addr).join(' ')).toLowerCase().includes(q))) continue;
    const last = inF[inF.length - 1];
    out.push({ id, g, last, inF, unread: inF.some((m) => !isRead(m)) });
  }
  return out.sort((a, b) => b.last.s.date - a.last.s.date);
}
function unreadIn(groups, f) { let n = 0; for (const g of groups.values()) if (g.some((m) => folderOf(m) === f && !isRead(m) && (inbox === 'all' || inboxOf(m.rc) === inbox))) n++; return n; }

// ── Screens ──
function render() {
  if (!me) return;
  if (me.mode !== 'cloud') { renderNotice(); return; }
  const groups = threads();
  const list = listFor(groups);
  const keep = { list: $('rows') ? $('rows').scrollTop : 0, read: $('rb') ? $('rb').scrollTop : 0 };
  app.innerHTML = '';
  const side = h('div', { class: 'side' }, [
    h('div', { class: 'brand' }, [h('i', { text: '✉' }), 'PeerX Mail']),
    h('button', { class: 'compose', html: ICONS.pencil + 'New email', onclick: () => compose({}) }),
    ...FOLDERS.map(([f, label, icon]) => {
      const n = f === 'inbox' || f === 'spam' ? unreadIn(groups, f) : 0;
      return h('button', { class: 'fold' + (folder === f ? ' on' : ''), html: ICONS[icon] + label + (n ? '<span class="n">' + n + '</span>' : ''), onclick: () => { folder = f; openThread = ''; render(); } });
    }),
    h('div', { class: 'sideh', text: 'Inboxes' }),
    h('button', { class: 'addr' + (inbox === 'all' ? ' on' : ''), text: 'All inboxes', onclick: () => { inbox = 'all'; render(); } }),
    ...(me.addresses || []).filter((a) => a.kind === 'mail').map((a) => h('button', { class: 'addr' + (inbox === a.name ? ' on' : ''), text: a.name + '@' + DOMAIN, title: a.name + '@' + DOMAIN, onclick: () => { inbox = a.name; render(); } })),
    h('div', { class: 'who' }, [h('div', { style: 'min-width:0' }, [h('div', { style: 'font-weight:600;font-size:13px', text: 'This computer' }), h('div', { class: 'ends', id: 'ends', text: endsText(pxSession.until) })]),
      h('button', { class: 'icon', title: 'Sign out', html: ICONS.out, onclick: () => signOut(KIND, true) })]),
  ]);
  const rows = h('div', { class: 'rows', id: 'rows' });
  if (loading && !list.length) rows.append(h('div', { class: 'none', style: 'padding:80px 0', html: '<span class="spin"></span>' }));
  else if (!list.length) rows.append(h('div', { class: 'none', style: 'padding:80px 0', html: ICONS[FOLDERS.find((x) => x[0] === folder)[2]] + '<div>No mail</div>' }));
  for (const t of list) {
    const m = t.last;
    const toThem = m.kind === 'sent' || folder === 'sent';
    const who = toThem ? ((m.s.to[0] || {}).name || (m.s.to[0] || {}).addr || '') : (m.s.from.name || m.s.from.addr);
    const local = baseRc(m.rc).split('@')[0];
    const viaAlias = m.kind !== 'sent' && (me.aliases || []).some((a) => a.name === local);
    const r = h('div', { class: 'r' + (t.unread ? ' u' : '') + (openThread === t.id ? ' on' : '') }, [
      t.unread ? h('div', { class: 'dot' }) : h('div'),
      avatar(who, toThem ? (m.s.to[0] || {}).addr : m.s.from.addr),
      h('div', { style: 'min-width:0' }, [
        h('div', { class: 'l1' }, [h('span', { class: 'nm', text: (toThem ? 'To: ' : '') + (who || '(No one)') }), t.g.length > 1 ? h('span', { class: 'cnt', text: String(t.g.length) }) : null, m.e2e ? h('span', { style: 'color:var(--green);display:inline-flex', html: ICONS.lock.replace('<svg', '<svg width="11" height="11"') }) : null, h('span', { class: 'tm', text: mailTime(m.s.date) })]),
        h('div', { class: 'l1' }, [h('span', { class: 'sb', style: 'flex:1;min-width:0', text: m.s.subject || '(No subject)' }), m.s.files ? h('span', { style: 'color:var(--label2);display:inline-flex', html: ICONS.clip.replace('<svg', '<svg width="13" height="13"') }) : null]),
        h('div', { class: 'l1' }, [viaAlias ? h('span', { class: 'tag', text: local }) : null, h('span', { class: 'sn', style: 'flex:1;min-width:0', text: m.s.snippet || ' ' })]),
      ]),
    ]);
    r.addEventListener('click', () => { openThread = t.id; if (t.unread) mark(t.inF, { r: true }); else render(); });
    r.addEventListener('contextmenu', (e) => { e.preventDefault(); rowMenu(t, e.clientX, e.clientY); });
    rows.append(r);
  }
  const listCol = h('div', { class: 'list' }, [
    h('div', { class: 'lt' }, [h('button', { class: 'icon monly', title: 'Menu', html: MENU, onclick: () => { sideOpen = true; render(); } }), h('h2', { text: FOLDERS.find((x) => x[0] === folder)[1] }), h('button', { class: 'icon', title: 'Check for mail', html: ICONS.refresh, onclick: () => sync(false) }), h('button', { class: 'icon monly', title: 'New email', html: ICONS.pencil, onclick: () => compose({}) })]),
    h('label', { class: 'search', html: ICONS.search }, h('input', { placeholder: 'Search mail', value: query, oninput: (e) => { query = e.target.value; const pos = e.target.selectionStart; render(); const i = document.querySelector('.search input'); i.focus(); i.setSelectionRange(pos, pos); } })),
    rows,
  ]);
  const cur = list.find((t) => t.id === openThread) || (openThread && groups.has(openThread) ? { id: openThread, g: groups.get(openThread) } : null);
  const shell = h('div', { class: 'app' + (cur ? ' reading' : '') + (sideOpen ? ' side-open' : '') }, [side, listCol, readPane(cur)]);
  shell.addEventListener('click', (e) => { if (sideOpen && !e.target.closest('.side')) { sideOpen = false; render(); } });
  side.addEventListener('click', (e) => { if (e.target.closest('.fold,.addr')) sideOpen = false; });
  app.append(shell);
  const bb = $('backbtn'); if (bb) bb.style.display = innerWidth <= 820 ? '' : 'none';
  if ($('rows')) $('rows').scrollTop = keep.list;
  if ($('rb') && cur && cur.id === lastRead) $('rb').scrollTop = keep.read;
  lastRead = cur ? cur.id : '';
}
let lastRead = '';
function renderNotice() {
  app.innerHTML = '';
  app.append(h('div', { class: 'sign' }, h('div', { class: 'notice' }, [
    h('div', { class: 'brand' }, [h('i', { text: '✉' }), 'PeerX Mail']),
    h('h2', { text: 'Your mail is only on your phone' }),
    h('div', { class: 'muted', html: 'To use Mail here, open <b>Mail</b> › <b>⚙</b> › <b>Storage</b> on your phone and choose <b>PeerX Cloud</b>.' }),
    h('div', { style: 'display:flex;gap:8px' }, [h('button', { class: 'btn blue', text: 'Check again', onclick: () => sync(false) }), h('button', { class: 'btn', text: 'Sign out', onclick: () => signOut(KIND, true) })]),
  ])));
}
function threadFolder(g) { const l = g.filter((m) => m.kind !== 'sent'); return folderOf((l.length ? l : g)[l.length ? l.length - 1 : g.length - 1]); }
function rowMenu(t, x, y) {
  const f = threadFolder(t.g);
  const items = [
    { t: t.unread ? 'Mark as read' : 'Mark as unread', f: () => mark(t.inF, { r: !!t.unread }) },
    f !== 'archive' ? { t: 'Archive', f: () => move(t.g, 'archive') } : { t: 'Move to Inbox', f: () => move(t.g, 'inbox') },
    f === 'spam' ? { t: 'Not spam', f: () => move(t.g, 'inbox') } : { t: 'Spam', f: () => move(t.g, 'spam') },
    '-',
    f === 'trash' ? { t: 'Delete forever', red: true, f: () => forever(t.g) } : { t: 'Delete', red: true, f: () => move(t.g, 'trash') },
  ];
  menu(x, y, items);
}
function move(g, to) { mark(g, { f: to }); if (openThread && g.some((m) => threads().get(openThread)?.includes(m))) openThread = ''; render(); toast(to === 'inbox' ? 'Moved to Inbox' : to === 'trash' ? 'Deleted' : to[0].toUpperCase() + to.slice(1)); }
async function forever(g) {
  if (!(await confirmBox('Delete forever?', 'Delete'))) return;
  for (const m of g) {
    for (const id of m.items) { try { await pxJson('POST', '/cloud/files/' + id + '/delete', {}); } catch (e) {} }
    mails.delete(m.hash);
    localChanges[m.hash] = { gone: true };
  }
  saveSoon();
  openThread = '';
  render();
}

// ── Reading ──
const showAll = new Set(), detailsOpen = new Set(), quoteOpen = new Set(), imagesOn = new Set(), original = new Set();
let openMsgs = new Set();
function readPane(t) {
  if (!t) return h('div', { class: 'read' }, h('div', { class: 'none', html: ICONS.mail + '<div>No email open</div>' }));
  const g = t.g;
  const last = g[g.length - 1];
  const f = threadFolder(g);
  const unread = g.some((m) => !isRead(m));
  if (!openMsgs.has(t.id + '|' + last.hash)) { openMsgs.add(t.id + '|' + last.hash); openMsgs.add('open:' + last.hash); }
  const act = (icon, title, fn) => h('button', { class: 'icon', title, html: ICONS[icon], onclick: fn });
  const top = h('div', { class: 'rt' }, [
    h('button', { class: 'icon', title: 'Back', html: ICONS.back, style: 'display:none', id: 'backbtn', onclick: () => { openThread = ''; render(); } }),
    f === 'archive' || f === 'spam' || f === 'trash' ? act('inbox', 'Move to Inbox', () => move(g, 'inbox')) : act('archive', 'Archive', () => move(g, 'archive')),
    f === 'trash' ? act('trash', 'Delete forever', () => forever(g)) : act('trash', 'Delete', () => move(g, 'trash')),
    act('unread', unread ? 'Mark as read' : 'Mark as unread', () => { mark(g, { r: unread }); }),
    h('span', { style: 'flex:1' }),
    act('more', 'More', (e) => {
      e.stopPropagation(); // or the same click closes the menu at once
      const r = e.currentTarget.getBoundingClientRect();
      menu(r.right - 200, r.bottom + 4, [
        f === 'spam' ? { t: 'Not spam', f: () => move(g, 'inbox') } : { t: 'Spam', f: () => move(g, 'spam') },
        { t: original.has(t.id) ? 'Adapted' : 'Original', f: () => { original.has(t.id) ? original.delete(t.id) : original.add(t.id); render(); } },
        { t: 'Print', f: () => printThread(g) },
      ]);
    }),
  ]);
  const body = h('div', { class: 'rb', id: 'rb' });
  body.append(h('div', { class: 'subj', text: last.s.subject || '(No subject)' }));
  const local = g.map((m) => baseRc(m.rc)).find((r) => (me.aliases || []).some((a) => a.name === r.split('@')[0]));
  body.append(h('div', { class: 'tags' }, [h('span', { text: FOLDERS.find((x) => x[0] === f)[1] }), g.length > 1 ? h('span', { text: g.length + ' messages' }) : null, local ? h('span', { style: 'color:var(--accent)', text: local.split('@')[0] }) : null, g.some((m) => m.e2e) ? h('span', { style: 'color:var(--green)', text: 'Encrypted' }) : null]));
  const fold = !showAll.has(t.id) && g.length >= 4;
  g.forEach((m, i) => {
    if (fold && i > 0 && i < g.length - 2) { if (i === 1) body.append(h('div', { class: 'more' }, h('button', { text: (g.length - 3) + ' more', onclick: () => { showAll.add(t.id); render(); } }))); return; }
    body.append(card(t, m, openMsgs.has('open:' + m.hash)));
  });
  const many = (last.s.to.length + last.s.cc.length) > 1 || last.kind === 'sent';
  body.append(h('div', { class: 'replies' }, [
    h('button', { class: 'btn', html: ICONS.reply + 'Reply', onclick: () => reply(last, false) }),
    many ? h('button', { class: 'btn', html: ICONS.replyAll + 'Reply all', onclick: () => reply(last, true) }) : null,
    h('button', { class: 'btn', html: ICONS.fwd + 'Forward', onclick: () => forward(last) }),
  ]));
  return h('div', { class: 'read' }, [top, body]);
}
function toLine(m) {
  const my = mine();
  const names = m.s.to.concat(m.s.cc).map((x) => my.has(x.addr) || x.addr === baseRc(m.rc) ? 'me' : (x.name || x.addr).split(' ')[0]);
  if (m.kind !== 'sent' && !names.includes('me')) names.unshift('me');
  return 'to ' + [...new Set(names)].join(', ');
}
function card(t, m, open) {
  const mineMsg = m.kind === 'sent';
  const name = mineMsg ? 'Me' : (m.s.from.name || m.s.from.addr);
  const c = h('div', { class: 'msg' });
  const hd = h('div', { class: 'mh' }, [
    avatar(name, mineMsg ? 'me' : m.s.from.addr),
    h('div', { class: 'meta' }, [
      h('div', { style: 'display:flex;gap:8px;align-items:center' }, [h('span', { class: 'from', text: name }), m.e2e ? h('span', { style: 'color:var(--green);display:inline-flex', title: 'End-to-end encrypted', html: ICONS.lock.replace('<svg', '<svg width="12" height="12"') }) : null, h('span', { style: 'flex:1' }), h('span', { class: 'tm', text: mailTime(m.s.date) })]),
      open ? h('span', { class: 'to', text: toLine(m) + ' ⌄', onclick: (e) => { e.stopPropagation(); detailsOpen.has(m.hash) ? detailsOpen.delete(m.hash) : detailsOpen.add(m.hash); render(); } }) : h('div', { class: 'sn', text: m.s.snippet || '(No text)' }),
    ]),
    open ? h('div', { style: 'display:flex' }, [h('button', { class: 'icon', title: 'Reply', html: ICONS.reply, onclick: (e) => { e.stopPropagation(); reply(m, false); } }), h('button', { class: 'icon', title: 'More', html: ICONS.more, onclick: (e) => { e.stopPropagation(); const r = e.currentTarget.getBoundingClientRect(); menu(r.right - 190, r.bottom, [{ t: 'Reply', f: () => reply(m, false) }, { t: 'Reply all', f: () => reply(m, true) }, { t: 'Forward', f: () => forward(m) }, { t: 'Download .eml', f: () => saveRaw(m) }]); } })]) : null,
  ]);
  hd.addEventListener('click', () => { const k = 'open:' + m.hash; openMsgs.has(k) && t.g.length > 1 ? openMsgs.delete(k) : openMsgs.add(k); render(); });
  c.append(hd);
  if (!open) return c;
  if (detailsOpen.has(m.hash)) {
    const d = h('div', { class: 'det' });
    const add = (k, v) => { d.append(h('b', { text: k }), h('span', { style: 'word-break:break-all', text: v })); };
    add('From', m.s.from.name ? m.s.from.name + ' <' + m.s.from.addr + '>' : m.s.from.addr);
    if (m.s.to.length) add('To', m.s.to.map((x) => x.name ? x.name + ' <' + x.addr + '>' : x.addr).join(', '));
    if (m.s.cc.length) add('Cc', m.s.cc.map((x) => x.addr).join(', '));
    add('Date', fullTime(m.s.date));
    if (m.e2e) add('', 'End-to-end encrypted');
    c.append(d);
  }
  if (m.s.unverified && !mineMsg) c.append(h('div', { class: 'warn', text: 'Unverified sender. Be careful with links and files.' }));
  const holder = h('div', { class: 'mb' }, h('div', { class: 'plain muted', text: m.s.snippet }));
  c.append(holder);
  fillBody(t, m, holder, c);
  return c;
}
async function rawOf(m) {
  if (raws.has(m.hash)) return raws.get(m.hash);
  const it = m.item || (await pxFiles()).items.find((i) => m.items.includes(i.id));
  const b = await pxDownload(it);
  raws.set(m.hash, b);
  if (raws.size > 60) raws.delete(raws.keys().next().value);
  return b;
}
function linkify(text) {
  return esc(text).replace(/(https?:\/\/[^\s<>"']+[^\s<>"'.,;:!?)])|([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})/g, (x, u) => u ? '<a href="' + u + '" target="_blank" rel="noopener noreferrer">' + u + '</a>' : '<a href="#" data-mail="' + x + '">' + x + '</a>');
}
function splitQuote(t) {
  const lines = t.replace(/\r\n/g, '\n').split('\n');
  for (let i = 1; i < lines.length; i++) {
    const l = lines[i].trim();
    const starts = /^On .{4,200}wrote:\s*$/.test(l) || l.startsWith('---------- Forwarded message') || /^-{2,}\s*Original Message/.test(l);
    const quoted = l.startsWith('>') && lines.slice(i).filter((x) => x.trim()).every((x) => x.trim().startsWith('>'));
    if (starts || quoted) return [lines.slice(0, i).join('\n').trim(), lines.slice(i).join('\n').trim()];
  }
  return [t.trim(), ''];
}
function simple(html) { return !/<img|<table|<style|background|color\s*[:=]|font-size|<h[1-6]|<ul|<ol|<blockquote/i.test(html); }
function DARKFN(root) {
  function p(c){var m=/rgba?\(([^)]+)\)/.exec(c);if(!m)return null;var a=m[1].split(/[ ,\/]+/).filter(function(x){return x}).map(parseFloat);return{r:a[0],g:a[1],b:a[2],a:a.length>3?a[3]:1}}
  function hsl(r,g,b){r/=255;g/=255;b/=255;var mx=Math.max(r,g,b),mn=Math.min(r,g,b),hh=0,s=0,l=(mx+mn)/2;if(mx!=mn){var d=mx-mn;s=l>.5?d/(2-mx-mn):d/(mx+mn);hh=mx==r?(g-b)/d+(g<b?6:0):mx==g?(b-r)/d+2:(r-g)/d+4;hh/=6}return[hh,s,l]}
  function css(hh,s,l,a){return'hsla('+Math.round(hh*360)+','+Math.round(s*100)+'%,'+Math.round(l*100)+'%,'+a+')'}
  var win=root.ownerDocument.defaultView;
  var els=[root].concat(Array.prototype.slice.call(root.querySelectorAll('*'),0,4000));
  var plan=[];
  for(var i=0;i<els.length;i++){var e=els[i],t=e.tagName;if(t=='IMG'||t=='svg'||t=='SVG'||t=='VIDEO'||t=='PICTURE'||t=='CANVAS')continue;
    var cs=win.getComputedStyle(e),bg=p(cs.backgroundColor),fg=p(cs.color),ch={};
    var hasImg=cs.backgroundImage&&cs.backgroundImage!='none';
    if(bg&&bg.a>0.05&&!hasImg){var b=hsl(bg.r,bg.g,bg.b);if(b[2]>0.88&&b[1]<0.35)ch.bg='transparent';else if(b[2]>0.5)ch.bg=css(b[0],Math.min(b[1],0.6),Math.max(0.1,1.02-b[2]-(b[1]>0.4?0.05:0.3)),bg.a);}
    if(fg){var f=hsl(fg.r,fg.g,fg.b);if(f[2]<0.6)ch.fg=css(f[0],f[1],f[1]<0.2?0.88:Math.max(0.68,1-f[2]),fg.a);}
    var bc=p(cs.borderTopColor);if(bc&&cs.borderTopStyle!='none'){var q=hsl(bc.r,bc.g,bc.b);if(q[2]>0.6)ch.bd=css(q[0],q[1],0.3,bc.a)}
    plan.push([e,ch]);}
  for(var j=0;j<plan.length;j++){var e2=plan[j][0],c2=plan[j][1];if(c2.bg)e2.style.setProperty('background-color',c2.bg,'important');if(c2.fg)e2.style.setProperty('color',c2.fg,'important');if(c2.bd)e2.style.setProperty('border-color',c2.bd,'important');}
  var as=root.querySelectorAll('a');for(var k=0;k<as.length;k++){var ac=p(win.getComputedStyle(as[k]).color);if(ac){var h3=hsl(ac.r,ac.g,ac.b);if(h3[2]<0.55)as[k].style.setProperty('color',css(h3[0],h3[1],0.7,1),'important')}}
}
async function fillBody(t, m, holder, c) {
  let b, p;
  try { b = await rawOf(m); p = pxParseMail(b); } catch (e) { holder.innerHTML = ''; holder.append(h('div', { class: 'plain', text: "Couldn't open this email" })); return; }
  holder.innerHTML = '';
  const html = p.html && p.html.trim() && (!p.text.trim() || !simple(p.html)) ? p.html : '';
  if (html) {
    const remote = /<img[^>]+src\s*=\s*["']?https?:|url\(\s*["']?https?:/i.test(html);
    const imgs = imagesOn.has(m.hash) || pxSession.loadImages !== false;
    if (remote && !imgs) holder.before(h('div', { class: 'imgs' }, [h('span', { style: 'flex:1', text: 'Images hidden' }), h('button', { class: 'btn', style: 'height:28px', text: 'Load', onclick: () => { imagesOn.add(m.hash); render(); } })]));
    const dark = matchMedia('(prefers-color-scheme: dark)').matches && !original.has(t.id);
    const hasQuote = /class\s*=\s*["']?[^"'>]*(gmail_quote|px-quote|yahoo_quoted)|<blockquote[^>]+type\s*=\s*["']?cite|id\s*=\s*["']?(divRplyFwdMsg|appendonsend)/i.test(html);
    const withCid = html.replace(/src\s*=\s*(["'])cid:([^"']+)\1/gi, (x, q, id) => { const im = p.cids[id]; return im && im.data.length < 4194304 ? 'src="data:' + im.type + ';base64,' + pxB64(im.data) + '"' : 'src=""'; });
    const csp = "default-src 'none'; style-src 'unsafe-inline'" + (imgs ? ' https:' : '') + "; img-src data: blob:" + (imgs ? ' https:' : '') + "; font-src data:";
    const hide = quoteOpen.has(m.hash) ? '' : '.gmail_quote,.px-quote,.yahoo_quoted,blockquote[type=cite],#divRplyFwdMsg,#divRplyFwdMsg~*,#appendonsend~*{display:none!important}';
    const doc = '<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="' + csp + '"><meta name="referrer" content="no-referrer"><meta name="color-scheme" content="' + (dark ? 'dark' : 'light') + '"><base target="_blank"><style>:root{color-scheme:' + (dark ? 'dark' : 'light') + '}html,body{margin:0;padding:0;background:' + (dark ? 'transparent' : '#fff') + '}body{padding:6px 2px;font:15px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;color:' + (dark ? '#f2f2f7' : '#111') + ';word-wrap:break-word;overflow-wrap:anywhere}a{color:#0a84ff}img{max-width:100%!important;height:auto!important}table{max-width:100%!important}pre{white-space:pre-wrap}' + hide + '</style></head><body>' + withCid.replace(/<script[\s\S]*?<\/script>/gi, '').replace(/<\/?(html|head|body)[^>]*>/gi, '') + '</body></html>';
    const fr = h('iframe', { sandbox: 'allow-same-origin allow-popups allow-popups-to-escape-sandbox', class: dark ? '' : 'orig', title: 'Email', srcdoc: doc });
    fr.addEventListener('load', () => {
      const d = fr.contentDocument;
      if (!d) return;
      if (dark) { try { DARKFN(d.body); } catch (e) {} }
      for (const a of d.querySelectorAll('a[href]')) { a.setAttribute('rel', 'noopener noreferrer'); const href = a.getAttribute('href') || ''; if (/^mailto:/i.test(href)) a.addEventListener('click', (e) => { e.preventDefault(); compose({ to: [{ name: '', addr: decodeURIComponent(href.slice(7).split('?')[0]).toLowerCase() }] }); }); else if (!/^https?:/i.test(href)) a.removeAttribute('href'); }
      const fit = () => { fr.style.height = Math.ceil(d.documentElement.scrollHeight) + 'px'; };
      fit();
      try { new ResizeObserver(fit).observe(d.body); } catch (e) {}
      for (const im of d.images) im.addEventListener('load', fit);
    });
    holder.append(fr);
    if (hasQuote) holder.append(h('button', { class: 'quote', text: '•••', onclick: () => { quoteOpen.has(m.hash) ? quoteOpen.delete(m.hash) : quoteOpen.add(m.hash); render(); } }));
  } else {
    const [fresh, quoted] = splitQuote(p.text || pxHtmlToText(p.html));
    const el = h('div', { class: 'plain', html: linkify(fresh || (quoted ? '' : '(No text)')) });
    el.addEventListener('click', (e) => { const a = e.target.closest('a[data-mail]'); if (a) { e.preventDefault(); compose({ to: [{ name: '', addr: a.dataset.mail.toLowerCase() }] }); } });
    holder.append(el);
    if (quoted) {
      holder.append(h('button', { class: 'quote', text: '•••', onclick: () => { quoteOpen.has(m.hash) ? quoteOpen.delete(m.hash) : quoteOpen.add(m.hash); render(); } }));
      if (quoteOpen.has(m.hash)) holder.append(h('div', { class: 'qt', html: linkify(quoted.split('\n').map((l) => l.replace(/^>\s?/, '')).join('\n')) }));
    }
  }
  const files = p.files.filter((f) => !f.inline);
  if (files.length) {
    const box = h('div', { class: 'atts' });
    for (const f of files) {
      const [col, tag] = fileLook(f.name, f.type);
      const isImg = f.type.startsWith('image/') && f.data.length < 8388608;
      const url = isImg ? URL.createObjectURL(new Blob([f.data], { type: f.type })) : '';
      box.append(h('div', { class: 'att', title: f.name, onclick: () => saveFile(f) }, [
        h('div', { class: 'ic', style: 'background:' + col }, isImg ? h('img', { src: url, alt: '' }) : tag),
        h('div', { style: 'min-width:0' }, [h('div', { class: 'n', text: f.name }), h('small', { text: size(f.data.length) })]),
      ]));
    }
    c.append(box);
  }
}
function fileLook(name, type) {
  const e = (name.split('.').pop() || '').toLowerCase();
  if (type.startsWith('image/')) return ['#30b0c7', 'IMG'];
  if (type.startsWith('video/')) return ['#af52de', 'VID'];
  if (e === 'pdf') return ['#ff3b30', 'PDF'];
  if (['zip','rar','7z','gz'].includes(e)) return ['#8e8e93', 'ZIP'];
  if (['xls','xlsx','csv'].includes(e)) return ['#34c759', 'XLS'];
  if (['doc','docx'].includes(e)) return ['#007aff', 'DOC'];
  return ['#8e8e93', (e || 'FILE').toUpperCase().slice(0, 4)];
}
function saveFile(f) {
  const url = URL.createObjectURL(new Blob([f.data], { type: f.type || 'application/octet-stream' }));
  const a = h('a', { href: url, download: f.name }); document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
}
async function saveRaw(m) { try { saveFile({ name: (m.s.subject || 'email').replace(/[\\/:*?"<>|]/g, '_').slice(0, 80) + '.eml', type: 'message/rfc822', data: await rawOf(m) }); } catch (e) { toast(e.message); } }
async function printThread(g) {
  const w = window.open('', '_blank');
  if (!w) return;
  let s = '<!doctype html><meta charset="utf-8"><title>' + esc(g[g.length - 1].s.subject) + '</title><body style="font:14px -apple-system,sans-serif;max-width:800px;margin:30px auto">';
  for (const m of g) { const p = pxParseMail(await rawOf(m)); s += '<h3>' + esc(m.s.subject) + '</h3><p><b>' + esc(m.s.from.name || m.s.from.addr) + '</b> · ' + esc(fullTime(m.s.date)) + '</p><pre style="white-space:pre-wrap;font:inherit">' + esc(p.text || pxHtmlToText(p.html)) + '</pre><hr>'; }
  w.document.write(s); w.document.close(); w.print();
}

// ── Menus ──
let menuEl = null;
function closeMenu() { if (menuEl) { menuEl.remove(); menuEl = null; } }
let menuAt = 0;
// A click that opened a menu doesn't also close it.
document.addEventListener('click', () => { if (performance.now() - menuAt > 80) closeMenu(); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeMenu(); });
function menu(x, y, entries) {
  closeMenu();
  menuAt = performance.now();
  menuEl = h('div', { class: 'menu' }, entries.filter(Boolean).map((e) => e === '-' ? h('hr') : h('button', { class: e.red ? 'red' : '', text: e.t, onclick: (ev) => { ev.stopPropagation(); closeMenu(); e.f(); } })));
  document.body.append(menuEl);
  const r = menuEl.getBoundingClientRect();
  menuEl.style.left = Math.max(8, Math.min(x, innerWidth - r.width - 8)) + 'px';
  menuEl.style.top = Math.min(y, innerHeight - r.height - 8) + 'px';
  setTimeout(() => {}, 0);
}
function confirmBox(title, ok) {
  return new Promise((done) => {
    const close = (v) => { bg.remove(); done(v); };
    const bg = h('div', { class: 'sheetbg', onclick: (e) => { if (e.target === bg) close(false); } }, h('div', { class: 'sheet' }, [
      h('h3', { text: title }),
      h('div', { class: 'row' }, [h('button', { class: 'btn', text: 'Cancel', onclick: () => close(false) }), h('button', { class: 'btn blue', style: 'background:var(--red)', text: ok, onclick: () => close(true) })]),
    ]));
    document.body.append(bg);
  });
}

// ── Writing ──
function suggestions(q, skip) {
  const score = new Map(), label = new Map();
  const now = Date.now(), my = mine();
  const add = (x, w, at) => {
    if (!x || !x.addr || my.has(x.addr) || skip.has(x.addr)) return;
    score.set(x.addr, (score.get(x.addr) || 0) + w / (1 + (now - at) / 86400000 / 30));
    if (x.name || !label.has(x.addr)) label.set(x.addr, x);
  };
  for (const m of mails.values()) {
    if (!m.s) continue;
    if (m.kind === 'sent') m.s.to.concat(m.s.cc).forEach((x) => add(x, 3, m.s.date));
    else if (!m.s.list && folderOf(m) !== 'spam') add(m.s.from, 1, m.s.date);
  }
  q = q.trim().toLowerCase();
  return [...score.keys()].filter((a) => !q || a.includes(q) || (label.get(a).name || '').toLowerCase().includes(q)).sort((a, b) => score.get(b) - score.get(a)).slice(0, q ? 6 : 5).map((a) => label.get(a));
}
const keyCache = new Map();
async function keyOf(addr) {
  const c = keyCache.get(addr);
  if (c && Date.now() - c.at < 600000) return c;
  const j = await pxJson('GET', '/mail/key?addr=' + encodeURIComponent(addr));
  const r = { pub: j.pub || null, kind: j.kind || 'none', at: Date.now() };
  keyCache.set(addr, r);
  return r;
}
function fromFor(m) {
  const my = mine();
  const rc = baseRc(m.rc);
  if (my.has(rc)) return rc;
  const def = pxSession.from && my.has(pxSession.from + '@' + DOMAIN) ? pxSession.from + '@' + DOMAIN : null;
  return def || [...my][0] || '';
}
async function reply(m, all) {
  const p = pxParseMail(await rawOf(m));
  const body = p.html && p.html.trim() ? p.html.replace(/<script[\s\S]*?<\/script>/gi, '').replace(/<\/?(html|head|body)[^>]*>/gi, '') : esc(p.text).replace(/\n/g, '<br>');
  const my = mine();
  const to = m.kind === 'sent' ? m.s.to.slice() : [m.s.from];
  const cc = all ? m.s.to.concat(m.s.cc).filter((x) => !my.has(x.addr) && x.addr !== m.s.from.addr) : [];
  compose({
    from: fromFor(m), to, cc,
    subject: /^\s*re\s*:/i.test(m.s.subject) ? m.s.subject : 'Re: ' + m.s.subject,
    irt: m.s.mid, refs: (m.s.refs || []).concat(m.s.mid ? [m.s.mid] : []),
    quote: '<div class="px-quote"><div>On ' + esc(fullTime(m.s.date)) + ', ' + esc(m.s.from.name || m.s.from.addr) + ' &lt;' + esc(m.s.from.addr) + '&gt; wrote:</div><blockquote type="cite" style="margin:0 0 0 .8ex;border-left:2px solid #ccc;padding-left:1ex">' + body + '</blockquote></div>',
  });
}
async function forward(m) {
  const p = pxParseMail(await rawOf(m));
  const body = p.html && p.html.trim() ? p.html.replace(/<script[\s\S]*?<\/script>/gi, '').replace(/<\/?(html|head|body)[^>]*>/gi, '') : esc(p.text).replace(/\n/g, '<br>');
  compose({
    from: fromFor(m),
    subject: /^\s*fwd?\s*:/i.test(m.s.subject) ? m.s.subject : 'Fwd: ' + m.s.subject,
    quote: '<div class="px-quote">---------- Forwarded message ---------<br>From: ' + esc(m.s.from.name || '') + ' &lt;' + esc(m.s.from.addr) + '&gt;<br>Date: ' + esc(fullTime(m.s.date)) + '<br>Subject: ' + esc(m.s.subject) + '<br>To: ' + esc(m.s.to.map((x) => x.addr).join(', ')) + '<br><br>' + body + '</div>',
    files: p.files.filter((f) => !f.inline).map((f) => ({ name: f.name, type: f.type, data: f.data })),
  });
}
const TB = {
  ul: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1.2" fill="currentColor"/><circle cx="4.5" cy="12" r="1.2" fill="currentColor"/><circle cx="4.5" cy="18" r="1.2" fill="currentColor"/></svg>',
  ol: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M10 6h10M10 12h10M10 18h10"/><text x="2" y="8.5" font-size="7" fill="currentColor" stroke="none" font-family="sans-serif" font-weight="700">1</text><text x="2" y="14.5" font-size="7" fill="currentColor" stroke="none" font-family="sans-serif" font-weight="700">2</text><text x="2" y="20.5" font-size="7" fill="currentColor" stroke="none" font-family="sans-serif" font-weight="700">3</text></svg>',
  quote: '<svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M4 18h5l2-5V6H4v7h3zm9 0h5l2-5V6h-7v7h3z"/></svg>',
  hr: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M3 12h18"/></svg>',
  link: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M10 14a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-1 1"/><path d="M14 10a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l1-1"/></svg>',
  clear: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 5h12M12 5l-3 14M4 4l16 16"/></svg>',
};
let cw = null;
function compose(o) {
  if (cw) { if (!confirm('Discard the email you were writing?')) return; cw.remove(); cw = null; }
  const my = [...mine()];
  const st = { to: (o.to || []).slice(), cc: (o.cc || []).slice(), bcc: [], files: (o.files || []).slice(), from: o.from && my.includes(o.from) ? o.from : (pxSession.from && my.includes(pxSession.from + '@' + DOMAIN) ? pxSession.from + '@' + DOMAIN : my[0] || '') };
  let showCc = st.cc.length > 0;
  const fromSel = h('select', {}, my.map((a) => h('option', { value: a, selected: a === st.from, text: (pxSession.names[a.split('@')[0]] ? pxSession.names[a.split('@')[0]] + ' · ' : '') + a })));
  fromSel.addEventListener('change', () => { st.from = fromSel.value; setSig(); });
  const subj = h('input', { placeholder: 'Subject', value: o.subject || '' });
  const sig = () => (pxSession.sigs || {})[st.from.split('@')[0]] || '';
  const ed = h('div', { class: 'ed', contenteditable: 'true', spellcheck: 'true' });
  const sigHtml = () => sig().trim() ? '<div class="px-sig" style="color:#8e8e93">—<br>' + esc(sig().trim()).replace(/\n/g, '<br>') + '</div>' : '';
  ed.innerHTML = '<div><br></div>' + (sigHtml() ? '<div><br></div>' + sigHtml() : '');
  function setSig() { const old = ed.querySelector('.px-sig'); const s = sigHtml(); if (old) { if (s) old.outerHTML = s; else old.remove(); } else if (s) ed.insertAdjacentHTML('beforeend', '<div><br></div>' + s); }
  const fields = h('div');
  const chipField = (label, list) => {
    const wrap = h('div', { class: 'fld' });
    const input = h('input', { type: 'text', autocomplete: 'off', spellcheck: 'false' });
    let sugEl = null, sugList = [], sugAt = 0;
    const closeSug = () => { if (sugEl) { sugEl.remove(); sugEl = null; } };
    const addAddr = (x) => {
      const addr = (x.addr || '').trim().toLowerCase();
      if (!/^[^\s@<>]+@[^\s@<>]+\.[A-Za-z]{2,}$/.test(addr)) { toast("That email doesn't look right"); return; }
      if (!list.some((y) => y.addr === addr)) list.push({ name: x.name || '', addr });
      input.value = ''; closeSug(); drawChips(); input.focus();
    };
    const parse = (v) => { const a = pxAddrs(v)[0]; return a || { name: '', addr: v.trim() }; };
    const showSug = () => {
      closeSug();
      sugList = suggestions(input.value, new Set(st.to.concat(st.cc, st.bcc).map((x) => x.addr)));
      if (!sugList.length) return;
      sugAt = 0;
      sugEl = h('div', { class: 'sug' }, sugList.map((s, i) => h('button', { class: i === 0 ? 'on' : '', onmousedown: (e) => { e.preventDefault(); addAddr(s); } }, [avatar(s.name, s.addr), h('div', { style: 'min-width:0' }, [h('div', { text: s.name || s.addr }), s.name ? h('small', { text: s.addr }) : null])])));
      wrap.append(sugEl);
    };
    input.addEventListener('focus', showSug);
    input.addEventListener('blur', () => { setTimeout(closeSug, 120); if (input.value.trim()) addAddr(parse(input.value)); });
    input.addEventListener('input', () => { if (/[,;\s]$/.test(input.value) && input.value.trim()) { addAddr(parse(input.value.replace(/[,;\s]+$/, ''))); return; } showSug(); });
    input.addEventListener('keydown', (e) => {
      if (sugEl && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) { e.preventDefault(); sugAt = (sugAt + (e.key === 'ArrowDown' ? 1 : sugList.length - 1)) % sugList.length; [...sugEl.children].forEach((b, i) => b.classList.toggle('on', i === sugAt)); return; }
      if (e.key === 'Enter' || e.key === 'Tab') { if (sugEl && sugList[sugAt] && (!input.value.includes('@') || e.key === 'Enter')) { e.preventDefault(); addAddr(sugList[sugAt]); } else if (input.value.trim()) { e.preventDefault(); addAddr(parse(input.value)); } }
      if (e.key === 'Backspace' && !input.value && list.length) { list.pop(); drawChips(); }
    });
    const drawChips = () => {
      wrap.innerHTML = '';
      wrap.append(h('label', { text: label }));
      for (const x of list) wrap.append(h('span', { class: 'chip' + (x.addr.endsWith('@' + DOMAIN) ? ' lock' : ''), title: x.addr }, [x.name || x.addr, h('button', { text: '×', onclick: () => { list.splice(list.indexOf(x), 1); drawChips(); } })]));
      wrap.append(input);
      if (label === 'To' && !showCc) wrap.append(h('button', { class: 'btn', style: 'height:26px;font-size:12px', text: 'Cc/Bcc', onclick: () => { showCc = true; drawFields(); } }));
    };
    drawChips();
    return wrap;
  };
  function drawFields() {
    fields.innerHTML = '';
    fields.append(h('div', { class: 'fld' }, [h('label', { text: 'From' }), fromSel]));
    fields.append(chipField('To', st.to));
    if (showCc) { fields.append(chipField('Cc', st.cc)); fields.append(chipField('Bcc', st.bcc)); }
    fields.append(h('div', { class: 'fld' }, [h('label', { text: 'Subject' }), subj]));
  }
  drawFields();
  const cmd = (c, v) => { ed.focus(); document.execCommand('styleWithCSS', false, true); document.execCommand(c, false, v === undefined ? null : v); state(); };
  const tbBtn = (label, title, fn, key) => { const b = h('button', { title, html: label, onmousedown: (e) => e.preventDefault(), onclick: fn }); if (key) b.dataset.k = key; return b; };
  const sizeSel = h('select', { title: 'Size', onchange: () => { cmd('fontSize', sizeSel.value); sizeSel.value = '3'; } }, [['2', 'Small'], ['3', 'Normal'], ['5', 'Large'], ['6', 'Huge']].map(([v, t]) => h('option', { value: v, selected: v === '3', text: t })));
  const fg = h('input', { type: 'color', title: 'Text colour', value: '#ff3b30', onchange: () => cmd('foreColor', fg.value) });
  const bg = h('input', { type: 'color', title: 'Highlight', value: '#fff59d', onchange: () => cmd('hiliteColor', bg.value) });
  const tb = h('div', { class: 'tb' }, [
    tbBtn('<b>B</b>', 'Bold', () => cmd('bold'), 'bold'), tbBtn('<i style="font-family:Georgia">I</i>', 'Italic', () => cmd('italic'), 'italic'), tbBtn('<u>U</u>', 'Underline', () => cmd('underline'), 'underline'), tbBtn('<s>S</s>', 'Strikethrough', () => cmd('strikeThrough'), 'strikeThrough'),
    h('i'), sizeSel, fg, bg, h('i'),
    tbBtn(TB.ul, 'Bullets', () => cmd('insertUnorderedList'), 'insertUnorderedList'), tbBtn(TB.ol, 'Numbers', () => cmd('insertOrderedList'), 'insertOrderedList'),
    tbBtn(TB.quote, 'Quote', () => { const inQ = document.getSelection().anchorNode?.parentElement?.closest('blockquote'); cmd('formatBlock', inQ ? 'div' : 'blockquote'); }),
    tbBtn(TB.hr, 'Line', () => cmd('insertHTML', '<hr><div><br></div>')),
    tbBtn(TB.link, 'Link', () => { const sel = document.getSelection(); const r = sel.rangeCount ? sel.getRangeAt(0).cloneRange() : null; const u = prompt('Link', 'https://'); if (!u || u.length < 4) return; const url = /:\/\//.test(u) || /^mailto:/.test(u) ? u : 'https://' + u; ed.focus(); if (r) { sel.removeAllRanges(); sel.addRange(r); } if (!r || r.collapsed) cmd('insertHTML', '<a href="' + esc(url) + '">' + esc(url.replace(/^https?:\/\//, '')) + '</a>'); else cmd('createLink', url); }),
    tbBtn(TB.clear, 'Clear formatting', () => { cmd('removeFormat'); cmd('unlink'); }),
  ]);
  const state = () => { for (const b of tb.querySelectorAll('button[data-k]')) { let on = false; try { on = document.queryCommandState(b.dataset.k); } catch (e) {} b.classList.toggle('on', on); } };
  document.addEventListener('selectionchange', state);
  let qOpen = false;
  const qbox = o.quote ? h('div', { class: 'cwq' }) : null;
  const drawQ = () => { if (!qbox) return; qbox.innerHTML = ''; qbox.append(h('button', { class: 'quote', text: '•••', onclick: () => { qOpen = !qOpen; drawQ(); } })); if (qOpen) { const q = h('div', { class: 'qbody' }); q.innerHTML = pxHtmlToText(o.quote).replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c])).replace(/\n/g, '<br>'); qbox.append(q); } };
  drawQ();
  const filesEl = h('div', { class: 'files' });
  const drawFiles = () => { filesEl.innerHTML = ''; for (const f of st.files) filesEl.append(h('span', { class: 'chip' }, [f.name + ' · ' + size(f.data.length), h('button', { text: '×', onclick: () => { st.files.splice(st.files.indexOf(f), 1); drawFiles(); } })])); };
  drawFiles();
  const addFiles = async (list) => { for (const f of list) { const data = new Uint8Array(await f.arrayBuffer()); if (st.files.reduce((n, x) => n + x.data.length, 0) + data.length > 20 * 1048576) { toast('Up to 20 MB of files'); break; } st.files.push({ name: f.name, type: f.type || 'application/octet-stream', data }); } drawFiles(); };
  const sendBtn = h('button', { class: 'btn blue', style: 'padding:0 22px', text: 'Send' });
  const title = h('span', { class: 't', text: o.irt ? 'Reply' : (o.quote ? 'Forward' : 'New email') });
  const close = () => { document.removeEventListener('selectionchange', state); win.remove(); cw = null; };
  const win = h('div', { class: 'cw' }, [
    h('div', { class: 'cwt' }, [title, h('button', { class: 'icon', title: 'Bigger', html: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M14 4h6v6M10 20H4v-6M20 4l-7 7M4 20l7-7"/></svg>', onclick: () => win.classList.toggle('big') }), h('button', { class: 'icon', title: 'Close', html: ICONS.close, onclick: () => { if (ed.textContent.trim() || st.to.length || subj.value) { if (!confirm('Discard this email?')) return; } close(); } })]),
    fields, tb, ed, qbox, filesEl,
    h('div', { class: 'cwb' }, [sendBtn, h('button', { class: 'icon', title: 'Attach', html: ICONS.clip, onclick: () => { const i = h('input', { type: 'file', multiple: true, style: 'display:none' }); i.addEventListener('change', () => { addFiles([...i.files]); i.remove(); }); document.body.append(i); i.click(); } }), h('span', { style: 'flex:1' }), h('span', { class: 'muted', style: 'font-size:12px', text: '' })]),
  ]);
  win.addEventListener('dragover', (e) => { if (e.dataTransfer.types.includes('Files')) e.preventDefault(); });
  win.addEventListener('drop', (e) => { if (!e.dataTransfer.files.length) return; e.preventDefault(); addFiles([...e.dataTransfer.files]); });
  ed.addEventListener('keydown', (e) => { if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') sendBtn.click(); });
  sendBtn.addEventListener('click', async () => {
    if (!st.to.length && !st.cc.length && !st.bcc.length) { toast('Add someone to send to'); return; }
    if (!st.from) { toast('Add an address first'); return; }
    sendBtn.disabled = true; sendBtn.textContent = 'Sending…';
    try {
      const html = ed.innerHTML + (o.quote ? '<br>' + o.quote : '');
      const name = (pxSession.names || {})[st.from.split('@')[0]] || '';
      const raw = pxBuildMail({ from: st.from, fromName: name, to: st.to, cc: st.cc, subject: subj.value, text: pxHtmlToText(html), html: '<div style="font-family:-apple-system,system-ui,sans-serif;font-size:15px;line-height:1.45">' + html + '</div>', irt: o.irt, refs: o.refs, files: st.files });
      if (raw.length > 25 * 1048576) throw new Error('Up to 25 MB');
      await sendRaw(st.from, name, st.to.concat(st.cc, st.bcc).map((x) => x.addr), subj.value, raw);
      close();
      toast('Sent');
    } catch (e) { toast(e.message || "Couldn't send"); sendBtn.disabled = false; sendBtn.textContent = 'Send'; }
  });
  document.body.append(win);
  cw = win;
  setTimeout(() => (st.to.length ? ed : fields.querySelector('.fld:nth-child(2) input')).focus(), 50);
}
async function sendRaw(from, name, rcpts, subject, raw) {
  const all = [...new Set(rcpts)];
  const outside = [], sealed = [];
  for (const a of all) {
    if (!a.endsWith('@' + DOMAIN)) { outside.push(a); continue; }
    try {
      const k = await keyOf(a);
      if (k.kind === 'mail' && k.pub) {
        const pub = pxUnB64(k.pub);
        const blob = await pxSealTo(pub, pxPack({ k: 'in', to: a, from, at: Date.now(), e2e: true }, raw), 'peerx-mail');
        const preview = await pxSealTo(pub, pxEnc.encode((name || from) + '\n' + subject + '\n' + a), 'peerx-mail');
        sealed.push({ to: a, blob, preview: pxB64(preview) });
      } else outside.push(a);
    } catch (e) { outside.push(a); }
  }
  const parts = [];
  if (outside.length) parts.push({ kind: 'raw', to: outside, len: raw.length });
  for (const s of sealed) parts.push({ kind: 'e2e', to: s.to, len: s.blob.length, preview: s.preview });
  const frame = pxFrame({ from, parts }, pxCat.apply(null, (outside.length ? [raw] : []).concat(sealed.map((s) => s.blob))));
  await pxJson('POST', '/mail/send?sid=' + mailSid, frame);
  // My own copy, in Sent (in Cloud, so the phone has it too).
  const hsh = (await pxSha256Hex(raw)).slice(0, 32);
  const head = { kind: 'sent', rc: from, e2e: sealed.length > 0 && !outside.length };
  try {
    const id = await pxUpload(raw, { n: 'mail-' + hsh, m: 'message/rfc822;' + JSON.stringify(head), h: 1 });
    raws.set(hsh, raw);
    mails.set(hsh, { hash: hsh, items: [id], item: null, kind: 'sent', rc: from, e2e: head.e2e, s: pxSummary(pxParseMail(raw)) });
    saveSummaryCache();
    render();
  } catch (e) {}
}

// ── Start ──
(async () => {
  pxOnGone = () => { toast('Signed out'); setTimeout(() => signOut(KIND, false), 800); };
  let s = await loadSession(KIND);
  if (!s) s = await signIn(KIND, app, 'PeerX Mail', '<li>Open <b>PeerX</b> on your phone</li><li>Go to <b>Cloud</b> › <b>⚙</b> › <b>Sign in on a computer</b></li><li>Point your phone at this code</li>');
  pxSession = s;
  if (!s.mk) {
    // Signed in (on another PeerX site) from a phone without PeerX Mail.
    app.innerHTML = '';
    app.append(h('div', { class: 'sign' }, h('div', { class: 'card', style: 'display:block;text-align:center' }, [
      h('h1', { text: 'Mail isn\u2019t on this sign-in' }),
      h('div', { style: 'margin-top:16px' }, h('button', { class: 'btn blue', text: 'Sign in again', onclick: () => signOut(KIND, true) })),
    ])));
    return;
  }
  watchEnd(KIND);
  setInterval(() => { const e = $('ends'); if (e) e.textContent = endsText(pxSession.until); }, 30000);
  app.innerHTML = '<div class="sign"><span class="spin"></span></div>';
  try { me = await pxJson('GET', '/mail/me'); }
  catch (e) { if (!e.gone) app.innerHTML = '<div class="sign"><div class="muted">' + esc(e.message) + '</div></div>'; return; }
  mailSid = (await pxGet('mailsid-' + pxSession.id)) || pxB64u(pxRand(18));
  await pxPut('mailsid-' + pxSession.id, mailSid);
  if (me.mode === 'cloud') { try { await pxJson('POST', '/mail/session', { sid: mailSid, take: 'fresh' }); } catch (e) {} }
  render();
  await sync(true);
  setInterval(() => { if (!document.hidden) sync(false); }, 45000);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) sync(false); });
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => render());
  window.addEventListener('resize', () => { const b = $('backbtn'); if (b) b.style.display = innerWidth <= 820 ? '' : 'none'; });
})();
`;
