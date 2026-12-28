// PeerX Cloud in a browser (cloud.peerx.win): your files, opened and sealed
// in the page itself. See webCore.ts for the formats and sign-in.

export const cloudCss = String.raw`
.pdfp{flex:1;min-height:0;overflow:auto;display:flex;flex-direction:column;align-items:center;gap:10px;padding:4px 0;-webkit-overflow-scrolling:touch}
.pdfpg{background:#fff;box-shadow:0 2px 12px rgba(0,0,0,.35);max-width:100%;flex:none}
.pdfpg canvas{width:100%;height:100%;display:block}
.app{display:grid;grid-template-columns:232px 1fr;height:100vh}
.side{background:var(--bg2);display:flex;flex-direction:column;padding:16px 12px;gap:4px;border-right:.5px solid var(--sep)}
.side .brand{padding:4px 8px 16px}
.nav{display:flex;align-items:center;gap:10px;padding:8px 10px;border-radius:9px;font-weight:500;color:var(--label)}
.nav svg{width:18px;height:18px;color:var(--accent)}
.nav.on{background:var(--fill2)}
.nav:hover:not(.on){background:var(--fill)}
.meter{margin-top:auto;padding:12px 10px 6px}
.meter .bar{height:6px;border-radius:3px;background:var(--fill2);overflow:hidden;margin:8px 0 6px}
.meter .bar i{display:block;height:100%;background:var(--accent);border-radius:3px}
.meter small{color:var(--label2);font-size:12px}
.who{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:10px;border-top:.5px solid var(--sep);margin-top:10px}
.main{display:flex;flex-direction:column;min-width:0;position:relative}
.top{display:flex;align-items:center;gap:10px;padding:14px 22px;border-bottom:.5px solid var(--sep)}
.crumbs{display:flex;align-items:center;gap:4px;font-size:19px;font-weight:700;min-width:0;flex:1}
.crumbs button{padding:2px 6px;border-radius:7px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:240px}
.crumbs button:hover{background:var(--fill)}
.crumbs span{color:var(--label3)}
.crumbs button:not(:last-child){color:var(--label2);font-weight:600}
.search{display:flex;align-items:center;gap:6px;background:var(--fill);border-radius:10px;padding:0 10px;height:34px;width:230px}
.search svg{width:16px;height:16px;color:var(--label2)}
.search input{border:0;outline:0;background:none;width:100%}
.selbar{display:flex;align-items:center;gap:8px;padding:10px 22px;background:var(--bg2);border-bottom:.5px solid var(--sep)}
.body{flex:1;overflow:auto;padding:18px 22px 60px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:14px}
.tile{border-radius:14px;padding:10px;cursor:default;user-select:none;position:relative;transition:background .12s}
.tile:hover{background:var(--fill)}
.tile.sel{background:rgba(10,132,255,.16);box-shadow:inset 0 0 0 1.5px var(--accent)}
.thumb{aspect-ratio:1;border-radius:10px;background:var(--bg2);display:flex;align-items:center;justify-content:center;overflow:hidden;margin-bottom:8px}
.thumb img{width:100%;height:100%;object-fit:cover}
.thumb .ic{width:46%;height:46%;border-radius:12px;display:flex;align-items:center;justify-content:center;font-weight:800;font-size:13px;color:#fff}
.tile .nm{font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;text-align:center}
.tile .sz{font-size:11.5px;color:var(--label2);text-align:center;margin-top:1px}
.tile .badge{position:absolute;top:16px;right:16px;font-size:10px;font-weight:700;background:var(--accent);color:#fff;border-radius:5px;padding:1px 5px}
.rows .row{display:grid;grid-template-columns:36px 1fr 120px 110px;align-items:center;gap:12px;padding:7px 10px;border-radius:10px;user-select:none}
.rows .row:hover{background:var(--fill)}
.rows .row.sel{background:rgba(10,132,255,.16)}
.rows .row .thumb{width:36px;height:36px;margin:0;border-radius:8px}
.rows .row .thumb .ic{width:70%;height:70%;border-radius:7px;font-size:9px}
.rows .row .nm{font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.rows .row small{color:var(--label2);font-size:12.5px;text-align:right}
.rows .head{color:var(--label2);font-size:12px;font-weight:600;padding:0 10px 6px}
.empty{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;color:var(--label2);padding:90px 0}
.empty svg{width:56px;height:56px;color:var(--label3)}
.drop{position:absolute;inset:10px;border:2.5px dashed var(--accent);border-radius:18px;background:rgba(10,132,255,.08);display:flex;align-items:center;justify-content:center;font-size:20px;font-weight:700;color:var(--accent);pointer-events:none;z-index:20}
.ups{position:fixed;right:20px;bottom:20px;width:330px;background:var(--bg2);border-radius:14px;box-shadow:var(--shadow);padding:12px 14px;z-index:30;border:.5px solid var(--sep)}
.ups .t{display:flex;justify-content:space-between;font-weight:600;margin-bottom:6px}
.up{padding:6px 0}
.up .n{font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.up .bar{height:4px;border-radius:2px;background:var(--fill2);overflow:hidden;margin-top:5px}
.up .bar i{display:block;height:100%;background:var(--accent);transition:width .2s}
.up.err .n{color:var(--red)}
.view{position:fixed;inset:0;background:rgba(0,0,0,.86);-webkit-backdrop-filter:blur(24px) saturate(1.2);backdrop-filter:blur(24px) saturate(1.2);z-index:40;display:flex;flex-direction:column;animation:fade .15s}
.view .vt{display:flex;align-items:center;gap:10px;padding:12px 16px;color:#fff}
.view .vt .nm{flex:1;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.view .vt .icon{color:#fff}.view .vt .icon:hover{background:rgba(255,255,255,.15)}
.view .vb{flex:1;display:flex;align-items:center;justify-content:center;min-height:0;padding:0 60px 30px;position:relative}
.view img,.view video{max-width:100%;max-height:100%;border-radius:6px}
.view iframe{width:100%;height:100%;border:0;background:#fff;border-radius:8px}
.view pre{background:var(--bg);color:var(--label);padding:20px;border-radius:10px;max-width:900px;width:100%;max-height:100%;overflow:auto;white-space:pre-wrap;font:13px/1.5 ui-monospace,Menlo,monospace}
.view .nav2{position:absolute;top:50%;transform:translateY(-50%);width:44px;height:44px;border-radius:50%;background:rgba(255,255,255,.14);color:#fff;display:flex;align-items:center;justify-content:center}
.view .nav2:hover{background:rgba(255,255,255,.25)}
.view .nav2 svg{width:22px;height:22px}
.view .card2{background:var(--bg2);color:var(--label);border-radius:18px;padding:34px 40px;text-align:center;display:flex;flex-direction:column;align-items:center;gap:12px}
.loadbar{height:4px;width:260px;border-radius:2px;background:rgba(255,255,255,.2);overflow:hidden}
.loadbar i{display:block;height:100%;background:#fff;transition:width .2s}
.mbar{display:none}
@media (max-width:1100px){.app{grid-template-columns:200px 1fr}.grid{grid-template-columns:repeat(auto-fill,minmax(130px,1fr))}}
@media (max-width:760px){
  .app{grid-template-columns:1fr;grid-template-rows:auto 1fr;height:100dvh}
  .mbar{display:flex;align-items:center;gap:8px;padding:calc(env(safe-area-inset-top) + 8px) 12px 8px;border-bottom:.5px solid var(--sep);background:var(--bg)}
  .mbar b{font-size:17px}
  .side{display:none;position:fixed;inset:0 25% 0 0;z-index:45;box-shadow:var(--shadow);padding-top:calc(env(safe-area-inset-top) + 16px)}
  .app.side-open .side{display:flex}
  .app.side-open:after{content:"";position:fixed;inset:0 0 0 75%;background:rgba(0,0,0,.3);z-index:44}
  .top{flex-wrap:wrap;padding:10px 14px}
  .crumbs{font-size:17px;min-width:100%;order:-1}
  .search{flex:1;width:auto}
  .body{padding:12px 12px calc(env(safe-area-inset-bottom) + 70px)}
  .grid{grid-template-columns:repeat(auto-fill,minmax(104px,1fr));gap:8px}
  .rows .row{grid-template-columns:36px 1fr 70px}.rows .row small:last-child{display:none}
  .ups{left:12px;right:12px;width:auto;bottom:calc(env(safe-area-inset-bottom) + 12px)}
  .view .vb{padding:0 8px calc(env(safe-area-inset-bottom) + 12px)}
  .view .nav2{display:none}
  .sheet{min-width:0;width:92vw}
  .form{grid-template-columns:1fr}
  .codes{padding:12px;grid-template-columns:1fr}
  .status{padding:18px}
}
`;

export const cloudScript = String.raw`
const KIND = 'c';
let items = [], used = 0, quota = 0, folder = '', query = '', mode = localStorage.getItem('px-view') || 'grid';
let section = 'files', sideOpen = false;
const SECTIONS = [['files', 'Files', 'grid'], ['notes', 'Notes', 'pencil'], ['cal', 'Calendar', 'cal'], ['pw', 'Passwords', 'lock'], ['auth', 'Authenticator', 'shield'], ['links', 'Links', 'link'], ['status', 'Status', 'pulse']];
function sectionsAllowed() { const rk = pxSession.rk || {}; return SECTIONS.filter(([k]) => k === 'files' || k === 'status' || k === 'links' || rk[k]); }
const sel = new Set();
const app = $('app');

function size(n) { if (n < 1024) return n + ' B'; if (n < 1048576) return Math.round(n / 1024) + ' KB'; if (n < 1073741824) return (n / 1048576).toFixed(1) + ' MB'; return (n / 1073741824).toFixed(2) + ' GB'; }
function when(t) { const d = new Date(t), n = new Date(); return d.toDateString() === n.toDateString() ? d.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' }) : d.toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: d.getFullYear() === n.getFullYear() ? undefined : 'numeric' }); }
function kindOf(m) {
  const t = m.m || '', e = (m.n.split('.').pop() || '').toLowerCase();
  if (m.kind === 'folder') return ['folder', '#0a84ff', ''];
  if (t.startsWith('image/')) return ['image', '#30b0c7', 'IMG'];
  if (t.startsWith('video/')) return ['video', '#af52de', 'VID'];
  if (t.startsWith('audio/')) return ['audio', '#ff2d55', '♪'];
  if (t === 'application/pdf' || e === 'pdf') return ['pdf', '#ff3b30', 'PDF'];
  if (['zip','rar','7z','gz','tar'].includes(e)) return ['zip', '#8e8e93', 'ZIP'];
  if (['xls','xlsx','csv','numbers'].includes(e)) return ['sheet', '#34c759', e.toUpperCase().slice(0, 4)];
  if (['doc','docx','pages','rtf'].includes(e)) return ['doc', '#007aff', 'DOC'];
  if (['ppt','pptx','key'].includes(e)) return ['slides', '#ff9500', e.toUpperCase().slice(0, 4)];
  if (t.startsWith('text/') || ['txt','md','json','csv','log','js','ts','py','dart','html','css','xml','yaml','yml'].includes(e)) return ['text', '#5e5ce6', e.toUpperCase().slice(0, 4) || 'TXT'];
  return ['file', '#8e8e93', (e || 'FILE').toUpperCase().slice(0, 4)];
}
function guessType(name) {
  const e = (name.split('.').pop() || '').toLowerCase();
  return ({ jpg:'image/jpeg', jpeg:'image/jpeg', png:'image/png', gif:'image/gif', webp:'image/webp', heic:'image/heic', mp4:'video/mp4', mov:'video/quicktime', mp3:'audio/mpeg', m4a:'audio/mp4', wav:'audio/wav', pdf:'application/pdf', txt:'text/plain', md:'text/markdown', json:'application/json', csv:'text/csv', html:'text/html', zip:'application/zip' })[e] || 'application/octet-stream';
}
const folderSvg = '<svg viewBox="0 0 64 52"><path d="M4 8a6 6 0 0 1 6-6h14l6 6h24a6 6 0 0 1 6 6v30a6 6 0 0 1-6 6H10a6 6 0 0 1-6-6z" fill="#64b5ff"/><path d="M4 16h56v28a6 6 0 0 1-6 6H10a6 6 0 0 1-6-6z" fill="#3a9bff"/></svg>';
function thumbFor(it) {
  const m = it.meta;
  if (m.kind === 'folder') return h('div', { class: 'thumb', html: '<div style="width:62%">' + folderSvg + '</div>' });
  if (m.p) return h('div', { class: 'thumb' }, h('img', { src: 'data:image/jpeg;base64,' + m.p, alt: '', draggable: 'false' }));
  const [, col, tag] = kindOf(m);
  return h('div', { class: 'thumb' }, h('div', { class: 'ic', style: 'background:' + col, text: tag }));
}

async function refresh() {
  const r = await pxFiles();
  used = r.used; quota = r.quota;
  items = r.items.filter((i) => i.done && !i.meta.h);
  render();
}
function byId(id) { return items.find((i) => i.id === id); }
function inFolder(f) {
  const known = new Set(items.filter((i) => i.meta.kind === 'folder').map((i) => i.id));
  return items.filter((i) => i.meta.f === f || (!f && i.meta.f && !known.has(i.meta.f)));
}
function shown() {
  let list = query ? items.filter((i) => i.meta.n.toLowerCase().includes(query.toLowerCase())) : inFolder(folder);
  return list.sort((a, b) => (a.meta.kind === 'folder') !== (b.meta.kind === 'folder') ? (a.meta.kind === 'folder' ? -1 : 1) : a.meta.kind === 'folder' ? a.meta.n.localeCompare(b.meta.n) : (b.meta.t || 0) - (a.meta.t || 0));
}
function path() { const out = []; let cur = folder; for (let n = 0; cur && n < 50; n++) { const f = byId(cur); if (!f) break; out.unshift(f); cur = f.meta.f; } return out; }

function render() {
  app.innerHTML = '';
  const list = shown();
  const pct = quota ? Math.min(100, used / quota * 100) : 0;
  const side = h('div', { class: 'side' }, [
    h('div', { class: 'brand' }, [h('i', { text: '☁' }), 'PeerX Cloud']),
    h('div', { class: 'navs' }, sectionsAllowed().map(([k, t, ic]) => h('button', { class: 'nav' + (section === k ? ' on' : ''), html: (ICONS[ic] || ICONS.grid) + t, onclick: () => { section = k; sideOpen = false; history.replaceState(null, '', k === 'files' ? location.pathname : '#' + k); if (k === 'files') { query = ''; folder = ''; sel.clear(); } render(); } }))),
    h('div', { class: 'meter' }, [h('small', { text: 'Storage' }), h('div', { class: 'bar', html: '<i style="width:' + pct + '%"></i>' }), h('small', { text: size(used) + ' of ' + size(quota) })]),
    h('div', { class: 'who' }, [h('div', {}, [h('div', { style: 'font-weight:600;font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:150px', title: pxSession.id, text: pxSession.id }), h('div', { class: 'ends', id: 'ends', text: endsText(pxSession.until) })]),
      h('button', { class: 'icon', title: 'Sign out', html: ICONS.out, onclick: () => signOut(KIND, true) })]),
  ]);
  if (section !== 'files') {
    app.append(h('div', { class: 'app' + (sideOpen ? ' side-open' : '') }, [side, mobileBar(), sectionMain(section)]));
    return;
  }
  const crumbs = h('div', { class: 'crumbs' });
  if (query) crumbs.append(h('button', { text: 'Search' }));
  else {
    crumbs.append(h('button', { text: 'All files', onclick: () => go('') }));
    for (const f of path()) { crumbs.append(h('span', { text: '›' })); crumbs.append(h('button', { text: f.meta.n, onclick: () => go(f.id) })); }
  }
  const search = h('label', { class: 'search', html: ICONS.search }, h('input', { placeholder: 'Search', value: query, oninput: (e) => { query = e.target.value; sel.clear(); renderBody(); } }));
  const top = h('div', { class: 'top' }, [
    crumbs, search,
    h('button', { class: 'icon', title: mode === 'grid' ? 'List' : 'Icons', html: mode === 'grid' ? ICONS.list : ICONS.grid, onclick: () => { mode = mode === 'grid' ? 'list' : 'grid'; localStorage.setItem('px-view', mode); render(); } }),
    h('button', { class: 'icon', title: 'New folder', html: ICONS.folderPlus, onclick: newFolder }),
    h('button', { class: 'icon', title: 'New shared folder', html: ICONS.people, onclick: newShared }),
    h('button', { class: 'btn blue', html: ICONS.up.replace('<svg', '<svg width="16" height="16"') + 'Upload', onclick: pick }),
  ]);
  const main = h('div', { class: 'main', id: 'main' }, [top, h('div', { id: 'selbar' }), h('div', { class: 'body', id: 'body' })]);
  app.append(h('div', { class: 'app' + (sideOpen ? ' side-open' : '') }, [side, mobileBar(), main]));
  renderBody();
  dropZone(main);
}
/** Phones: a bar with the menu (the sidebar slides in). */
function mobileBar() {
  const t = (SECTIONS.find((x) => x[0] === section) || SECTIONS[0])[1];
  return h('div', { class: 'mbar' }, [h('button', { class: 'icon', html: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 7h16M4 12h16M4 17h16"/></svg>', onclick: () => { sideOpen = !sideOpen; render(); } }), h('b', { text: t })]);
}
function renderBody() {
  const body = $('body');
  if (!body) return;
  body.innerHTML = '';
  const list = shown();
  renderSel();
  if (!list.length) {
    body.append(h('div', { class: 'empty', html: (query ? ICONS.search : folderSvg) + '<div>' + (query ? 'Nothing found' : 'Drop files here') + '</div>' }));
    return;
  }
  if (mode === 'grid') {
    const g = h('div', { class: 'grid' });
    for (const it of list) {
      const t = h('div', { class: 'tile' + (sel.has(it.id) ? ' sel' : ''), 'data-id': it.id }, [
        thumbFor(it),
        h('div', { class: 'nm', title: it.meta.n, text: it.meta.n }),
        h('div', { class: 'sz', text: it.meta.kind === 'folder' ? (it.meta.sh ? 'Shared' : inFolder(it.id).length + ' items') : size(it.meta.s) }),
        it.meta.sh ? h('div', { class: 'badge', text: 'Shared' }) : null,
      ]);
      wire(t, it);
      g.append(t);
    }
    body.append(g);
  } else {
    const r = h('div', { class: 'rows' }, h('div', { class: 'row head' }, [h('span'), h('span', { text: 'Name' }), h('span', { style: 'text-align:right', text: 'Size' }), h('span', { style: 'text-align:right', text: 'Added' })]));
    for (const it of list) {
      const row = h('div', { class: 'row' + (sel.has(it.id) ? ' sel' : '') }, [thumbFor(it), h('div', { class: 'nm', text: it.meta.n }), h('small', { text: it.meta.kind === 'folder' ? '' : size(it.meta.s) }), h('small', { text: it.meta.t ? when(it.meta.t) : '' })]);
      wire(row, it);
      r.append(row);
    }
    body.append(r);
  }
}
function renderSel() {
  const bar = $('selbar');
  if (!bar) return;
  bar.innerHTML = '';
  bar.className = sel.size ? 'selbar' : '';
  if (!sel.size) return;
  const files = [...sel].map(byId).filter(Boolean);
  bar.append(h('b', { text: sel.size + ' selected' }), h('span', { style: 'flex:1' }));
  if (files.every((f) => f.meta.kind !== 'folder')) bar.append(h('button', { class: 'btn', html: ICONS.down.replace('<svg', '<svg width="16" height="16"') + 'Download', onclick: () => files.forEach((f) => download(f)) }));
  bar.append(h('button', { class: 'btn', text: 'Move', onclick: () => moveTo(files) }));
  bar.append(h('button', { class: 'btn red', text: 'Delete', onclick: () => del(files) }));
  bar.append(h('button', { class: 'btn', text: 'Done', onclick: () => { sel.clear(); renderBody(); } }));
}
function wire(el, it) {
  el.addEventListener('click', (e) => {
    if (e.metaKey || e.ctrlKey || e.shiftKey || sel.size) { sel.has(it.id) ? sel.delete(it.id) : sel.add(it.id); renderBody(); return; }
    open(it);
  });
  el.addEventListener('contextmenu', (e) => { e.preventDefault(); menuFor(it, e.clientX, e.clientY); });
}
function go(f) { folder = f; query = ''; sel.clear(); render(); }
function open(it) {
  if (it.meta.kind === 'folder') {
    if (it.meta.sh) { openShared(it); return; }
    go(it.id); return;
  }
  view(it);
}

// ── Menus and dialogs ──
let menuEl = null;
function closeMenu() { if (menuEl) { menuEl.remove(); menuEl = null; } }
let menuAt = 0;
// A click that opened a menu doesn't also close it.
document.addEventListener('click', () => { if (performance.now() - menuAt > 80) closeMenu(); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape') { closeMenu(); closeView(); } });
function menu(x, y, entries) {
  closeMenu();
  menuAt = performance.now();
  menuEl = h('div', { class: 'menu' }, entries.map((e) => e === '-' ? h('hr') : h('button', { class: e.red ? 'red' : '', text: e.t, onclick: (ev) => { ev.stopPropagation(); closeMenu(); e.f(); } })));
  document.body.append(menuEl);
  const r = menuEl.getBoundingClientRect();
  menuEl.style.left = Math.min(x, innerWidth - r.width - 8) + 'px';
  menuEl.style.top = Math.min(y, innerHeight - r.height - 8) + 'px';
}
function menuFor(it, x, y) {
  const files = sel.has(it.id) && sel.size > 1 ? [...sel].map(byId).filter(Boolean) : [it];
  const one = files.length === 1;
  menu(x, y, [
    one ? { t: 'Open', f: () => open(it) } : null,
    files.every((f) => f.meta.kind !== 'folder') ? { t: 'Download', f: () => files.forEach((f) => download(f)) } : null,
    one && it.meta.kind !== 'folder' ? { t: 'Get link', f: () => linkDialog(it) } : null,
    one ? { t: 'Rename', f: () => rename(it) } : null,
    { t: 'Move to…', f: () => moveTo(files) },
    '-',
    { t: 'Delete', red: true, f: () => del(files) },
  ].filter(Boolean));
}
function ask(title, value, ok) {
  return new Promise((done) => {
    const input = h('input', { type: 'text', value: value || '' });
    const close = (v) => { bg.remove(); done(v); };
    const bg = h('div', { class: 'sheetbg', onclick: (e) => { if (e.target === bg) close(null); } }, h('div', { class: 'sheet' }, [
      h('h3', { text: title }), input,
      h('div', { class: 'row' }, [h('button', { class: 'btn', text: 'Cancel', onclick: () => close(null) }), h('button', { class: 'btn blue', text: ok, onclick: () => close(input.value.trim() || null) })]),
    ]));
    input.addEventListener('keydown', (e) => { if (e.key === 'Enter') close(input.value.trim() || null); if (e.key === 'Escape') close(null); });
    document.body.append(bg);
    setTimeout(() => { input.focus(); const dot = input.value.lastIndexOf('.'); input.setSelectionRange(0, dot > 0 ? dot : input.value.length); }, 30);
  });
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
function freeName(name, f) {
  const names = new Set(inFolder(f).map((i) => i.meta.n.toLowerCase()));
  if (!names.has(name.toLowerCase())) return name;
  const dot = name.lastIndexOf('.');
  const base = dot > 0 ? name.slice(0, dot) : name, ext = dot > 0 ? name.slice(dot) : '';
  for (let i = 2; ; i++) { const n = base + ' (' + i + ')' + ext; if (!names.has(n.toLowerCase())) return n; }
}
async function newFolder() {
  const n = await ask('New folder', '', 'Create');
  if (!n) return;
  try {
    await pxJson('POST', '/cloud/files', { size: 0, chunks: 0, meta: await pxSealMeta(pxSession.fk, { v: 1, kind: 'folder', n: freeName(n, folder), m: '', s: 0, f: folder, t: Date.now() }) });
    await refresh();
  } catch (e) { toast(e.message); }
}
async function rename(it) {
  const n = await ask('Rename', it.meta.n, 'Rename');
  if (!n || n === it.meta.n) return;
  try { await pxJson('POST', '/cloud/files/' + it.id + '/meta', { meta: await pxSealMeta(pxSession.fk, Object.assign({}, it.meta, { n })) }); await refresh(); } catch (e) { toast(e.message); }
}
function inside(f, parent) { let cur = f; for (let n = 0; cur && n < 100; n++) { if (cur === parent) return true; const x = byId(cur); cur = x ? x.meta.f : ''; } return false; }
async function moveTo(files) {
  const folders = items.filter((i) => i.meta.kind === 'folder' && !i.meta.sh && !files.some((f) => f.id === i.id || inside(i.id, f.id)));
  const pathOf = (i) => { const out = [i.meta.n]; let cur = i.meta.f; for (let n = 0; cur && n < 20; n++) { const p = byId(cur); if (!p) break; out.unshift(p.meta.n); cur = p.meta.f; } return out.join(' › '); };
  const r = document.querySelector('.top').getBoundingClientRect();
  menu(r.right - 260, r.bottom, [{ t: 'All files', f: () => doMove(files, '') }].concat(folders.map((f) => ({ t: pathOf(f), f: () => doMove(files, f.id) }))));
}
async function doMove(files, to) {
  try {
    for (const f of files) if (f.meta.f !== to) await pxJson('POST', '/cloud/files/' + f.id + '/meta', { meta: await pxSealMeta(pxSession.fk, Object.assign({}, f.meta, { f: to })) });
    sel.clear();
    await refresh();
    toast('Moved');
  } catch (e) { toast(e.message); }
}
async function del(files) {
  const ok = await confirmBox(files.length === 1 ? 'Delete "' + files[0].meta.n + '"?' : 'Delete ' + files.length + ' items?', 'Delete');
  if (!ok) return;
  const all = new Set();
  const add = (i) => { if (all.has(i.id)) return; all.add(i.id); if (i.meta.kind === 'folder') items.filter((x) => x.meta.f === i.id).forEach(add); };
  files.forEach(add);
  try {
    // A shared folder goes for everyone in it, with all that's in it.
    for (const id of all) { const x = byId(id); if (x && x.meta.sh) { try { await pxJson('POST', '/cloud/shares/' + x.meta.sh + '/delete', {}); } catch (e) { if (e.status !== 404) throw e; } } }
    for (const id of all) await pxJson('POST', '/cloud/files/' + id + '/delete', {});
    sel.clear(); await refresh(); toast('Deleted');
  } catch (e) { toast(e.message); }
}

// ── Opening and downloading ──
const cache = new Map();
async function bytesOf(it, onp) { if (cache.has(it.id)) return cache.get(it.id); const b = await pxDownload(it, onp); if (b.length < 200 * 1048576) cache.set(it.id, b); return b; }
async function download(it) {
  try {
    const b = await bytesOf(it);
    const url = URL.createObjectURL(new Blob([b], { type: it.meta.m || 'application/octet-stream' }));
    const a = h('a', { href: url, download: it.meta.n });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  } catch (e) { toast(e.message || "Couldn't download that"); }
}
let viewEl = null, viewUrl = null;
function closeView() { if (viewEl) { viewEl.remove(); viewEl = null; } if (viewUrl) { URL.revokeObjectURL(viewUrl); viewUrl = null; } }
async function view(it) {
  closeView();
  const list = shown().filter((x) => x.meta.kind !== 'folder');
  const idx = list.findIndex((x) => x.id === it.id);
  const bar = h('div', { class: 'loadbar' }, h('i', { style: 'width:0%' }));
  const vb = h('div', { class: 'vb' }, bar);
  viewEl = h('div', { class: 'view' }, [
    h('div', { class: 'vt' }, [h('button', { class: 'icon', html: ICONS.close, onclick: closeView }), h('div', { class: 'nm', text: it.meta.n }), h('span', { style: 'opacity:.7;font-size:13px', text: size(it.meta.s) }), h('button', { class: 'icon', title: 'Download', html: ICONS.down, onclick: () => download(it) })]),
    vb,
  ]);
  if (idx > 0) vb.append(h('button', { class: 'nav2', style: 'left:12px', html: ICONS.back, onclick: () => view(list[idx - 1]) }));
  if (idx >= 0 && idx < list.length - 1) vb.append(h('button', { class: 'nav2', style: 'right:12px;transform:translateY(-50%) scaleX(-1)', html: ICONS.back, onclick: () => view(list[idx + 1]) }));
  document.body.append(viewEl);
  const mine = viewEl;
  const m = it.meta, t = m.m || guessType(m.n);
  const canShow = t.startsWith('image/') || t.startsWith('video/') || t.startsWith('audio/') || t === 'application/pdf' || t.startsWith('text/') || /json|xml|javascript/.test(t);
  if (!canShow || m.s > 300 * 1048576) {
    bar.replaceWith(h('div', { class: 'card2' }, [thumbFor(it), h('b', { text: m.n }), h('span', { class: 'muted', text: size(m.s) }), h('button', { class: 'btn blue', text: 'Download', onclick: () => download(it) })]));
    return;
  }
  let b;
  try { b = await bytesOf(it, (p) => { bar.firstChild.style.width = Math.round(p * 100) + '%'; }); }
  catch (e) { if (viewEl === mine) bar.replaceWith(h('div', { class: 'card2', text: e.message || "Couldn't open that" })); return; }
  if (viewEl !== mine) return;
  let el;
  if (t.startsWith('text/') || /json|xml|javascript/.test(t)) el = h('pre', { text: pxDec.decode(b.subarray(0, 2 * 1048576)) });
  else {
    viewUrl = URL.createObjectURL(new Blob([b], { type: t }));
    if (t.startsWith('image/')) el = h('img', { src: viewUrl, alt: m.n });
    else if (t.startsWith('video/')) el = h('video', { src: viewUrl, controls: true, autoplay: true });
    else if (t.startsWith('audio/')) el = h('audio', { src: viewUrl, controls: true, autoplay: true });
    else {
      // PDFs: drawn here page by page (works in every browser, phones too),
      // plus a new tab with the browser's own viewer.
      const pages = h('div', { class: 'pdfp' }, h('span', { class: 'spin' }));
      el = h('div', { style: 'width:100%;height:100%;display:flex;flex-direction:column;gap:10px;min-height:0' }, [
        pages,
        h('div', { style: 'text-align:center' }, h('a', { class: 'btn', href: viewUrl, target: '_blank', rel: 'noopener', text: 'Open in new tab', style: 'color:#fff;background:rgba(255,255,255,.16);text-decoration:none' })),
      ]);
      drawPdf(pages, b, () => viewEl === mine).catch(() => { if (viewEl === mine) pages.replaceChildren(h('iframe', { src: viewUrl, title: m.n, style: 'width:100%;height:100%;border:0' })); });
    }
  }
  bar.replaceWith(el);
}
let pdfLib = null;
async function drawPdf(box, bytes, still) {
  if (!pdfLib) {
    pdfLib = await import('/pdfjs/pdf.min.mjs');
    pdfLib.GlobalWorkerOptions.workerSrc = '/pdfjs/pdf.worker.min.mjs';
  }
  const doc = await pdfLib.getDocument({ data: bytes.slice(), isEvalSupported: false, enableXfa: false }).promise;
  box.replaceChildren();
  const width = Math.min(box.clientWidth || innerWidth, 1100) - 8;
  const ratio = Math.min(devicePixelRatio || 1, 2);
  // Pages drawn as they come into view.
  const io = new IntersectionObserver((es) => {
    for (const e of es) {
      if (!e.isIntersecting || e.target.dataset.done) continue;
      e.target.dataset.done = '1';
      const n = +e.target.dataset.n;
      doc.getPage(n).then((page) => {
        if (!still()) return;
        const v0 = page.getViewport({ scale: 1 });
        const scale = width / v0.width;
        const v = page.getViewport({ scale: scale * ratio });
        const c = e.target.querySelector('canvas');
        c.width = Math.floor(v.width); c.height = Math.floor(v.height);
        return page.render({ canvasContext: c.getContext('2d'), viewport: v }).promise;
      }).catch(() => {});
    }
  }, { root: box, rootMargin: '600px 0px' });
  for (let n = 1; n <= doc.numPages; n++) {
    const first = await (n === 1 ? doc.getPage(1) : Promise.resolve(null));
    const v0 = first ? first.getViewport({ scale: 1 }) : null;
    const pg = h('div', { class: 'pdfpg' }, h('canvas', {}));
    pg.dataset.n = String(n);
    pg.style.aspectRatio = v0 ? v0.width + ' / ' + v0.height : '1 / 1.414';
    pg.style.width = width + 'px';
    box.append(pg);
    io.observe(pg);
  }
}
document.addEventListener('keydown', (e) => {
  if (!viewEl) return;
  const btns = viewEl.querySelectorAll('.nav2');
  if (e.key === 'ArrowLeft' && btns[0] && btns[0].style.left) btns[0].click();
  if (e.key === 'ArrowRight') { const r = [...btns].find((b) => b.style.right); if (r) r.click(); }
});

// ── Uploading ──
const ups = [];
function renderUps() {
  let box = $('ups');
  const live = ups.filter((u) => !u.done || Date.now() - u.done < 4000);
  if (!live.length) { if (box) box.remove(); return; }
  if (!box) { box = h('div', { class: 'ups', id: 'ups' }); document.body.append(box); }
  box.innerHTML = '';
  const left = live.filter((u) => !u.done).length;
  box.append(h('div', { class: 't' }, [h('span', { text: left ? 'Uploading ' + left : 'Uploaded' }), h('span', { class: 'muted', style: 'font-weight:400', text: '' })]));
  for (const u of live.slice(-6)) box.append(h('div', { class: 'up' + (u.err ? ' err' : '') }, [h('div', { class: 'n', text: u.err ? u.name + ' · ' + u.err : u.name }), h('div', { class: 'bar', html: '<i style="width:' + Math.round(u.p * 100) + '%"></i>' })]));
}
setInterval(renderUps, 1000);
let upQueue = Promise.resolve();
function pick() {
  const inp = h('input', { type: 'file', multiple: true, style: 'display:none' });
  inp.addEventListener('change', () => { uploadAll([...inp.files]); inp.remove(); });
  document.body.append(inp); inp.click();
}
function uploadAll(files) {
  const into = folder;
  for (const f of files) {
    const u = { name: f.name, p: 0, done: 0, err: '' };
    ups.push(u);
    upQueue = upQueue.then(() => uploadOne(f, into, u));
  }
  renderUps();
}
async function preview(file, type) {
  if (!type.startsWith('image/') || file.size > 60 * 1048576) return null;
  try {
    const bmp = await createImageBitmap(file);
    const s = Math.min(1, 240 / Math.max(bmp.width, bmp.height));
    const c = document.createElement('canvas');
    c.width = Math.max(1, Math.round(bmp.width * s)); c.height = Math.max(1, Math.round(bmp.height * s));
    c.getContext('2d').drawImage(bmp, 0, 0, c.width, c.height);
    for (const q of [0.72, 0.55, 0.4]) {
      const blob = await new Promise((ok) => c.toBlob(ok, 'image/jpeg', q));
      if (blob && blob.size <= 48 * 1024) return pxB64(new Uint8Array(await blob.arrayBuffer()));
    }
  } catch (e) {}
  return null;
}
async function uploadOne(file, into, u) {
  try {
    const type = file.type || guessType(file.name);
    const raw = pxRand(32);
    const key = await pxAesKey(raw);
    const lay = pxLayout(file.size);
    const meta = { v: 1, kind: 'file', n: freeName(file.name, into), m: type, s: file.size, f: into, t: Date.now(), k: pxB64(raw) };
    const p = await preview(file, type);
    if (p) meta.p = p;
    const j = await pxJson('POST', '/cloud/files', { size: lay.size, chunks: lay.chunks, meta: await pxSealMeta(pxSession.fk, meta) });
    for (let i = 0; i < lay.chunks; i++) {
      const plain = new Uint8Array(await file.slice(i * PX_CHUNK, Math.min(file.size, (i + 1) * PX_CHUNK)).arrayBuffer());
      const piece = await pxSealPiece(key, plain);
      for (let a = 0; ; a++) { try { await pxJson('PUT', '/cloud/files/' + j.id + '/c/' + i, piece); break; } catch (e) { if (a >= 3 || e.gone || e.status === 507 || e.status === 413) throw e; await new Promise((ok) => setTimeout(ok, 1500 * (a + 1))); } }
      u.p = (i + 1) / lay.chunks;
    }
    await pxJson('POST', '/cloud/files/' + j.id + '/done', {});
    u.done = Date.now();
    await refresh();
  } catch (e) { u.err = e.message || 'Failed'; u.done = Date.now(); }
  renderUps();
}
function dropZone(main) {
  let n = 0, ov = null;
  main.addEventListener('dragenter', (e) => { if (!e.dataTransfer.types.includes('Files')) return; e.preventDefault(); n++; if (!ov) { ov = h('div', { class: 'drop', text: 'Drop to upload' }); main.append(ov); } });
  main.addEventListener('dragover', (e) => { if (e.dataTransfer.types.includes('Files')) e.preventDefault(); });
  main.addEventListener('dragleave', () => { if (--n <= 0 && ov) { ov.remove(); ov = null; n = 0; } });
  main.addEventListener('drop', (e) => { e.preventDefault(); n = 0; if (ov) { ov.remove(); ov = null; } const f = [...e.dataTransfer.files]; if (f.length) uploadAll(f); });
}

// ── Start ──
(async () => {
  pxOnGone = () => { toast('Signed out'); setTimeout(() => signOut(KIND, false), 800); };
  let s = await loadSession(KIND);
  if (!s) s = await signIn(KIND, app, 'PeerX Cloud', '<li>Open <b>PeerX</b> on your phone</li><li>Go to <b>Cloud</b> › <b>⚙</b> › <b>Sign in on a computer</b></li><li>Point your phone at this code</li>');
  pxSession = s;
  // Opened at a section (peerx.win's Notes, Calendar or Passwords buttons).
  const byHost = { '/notes': 'notes', '/calendar': 'cal', '/passwords': 'pw' }[location.pathname.replace(/\/$/, '')];
  const want = location.hash.slice(1) || byHost || '';
  if (sectionsAllowed().some(([k]) => k === want)) section = want;
  else if (want === 'pw' || want === 'auth') setTimeout(() => toast('Passwords were not included when you signed in'), 800);
  watchEnd(KIND);
  setInterval(() => { const e = $('ends'); if (e) e.textContent = endsText(pxSession.until); }, 30000);
  app.innerHTML = '<div class="sign"><span class="spin"></span></div>';
  try { await refresh(); } catch (e) { if (!e.gone) app.innerHTML = '<div class="sign"><div class="muted">' + esc(e.message) + '</div></div>'; }
  setInterval(() => { if (!document.hidden && !viewEl && !$('ups')) refresh().catch(() => {}); }, 60000);
})();
`;
