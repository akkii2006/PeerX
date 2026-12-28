// Notes, Calendar, Passwords, Authenticator and Status inside PeerX Cloud on a
// computer. Records are sealed with keys the phone handed over at sign-in
// (passwords and codes only if allowed there); see records.ts and the app's
// cloud_records.dart (same format: nonce | ct | tag, AES-256-GCM, JSON).

export const cloudAppsCss = String.raw`
.navs{display:flex;flex-direction:column;gap:2px;margin-bottom:6px}
.pane2{display:grid;grid-template-columns:320px 1fr;height:100%;min-height:0}
.plist{border-right:.5px solid var(--sep);display:flex;flex-direction:column;min-height:0}
.plist .items{flex:1;overflow:auto;padding:6px 10px 30px}
.pitem{padding:10px 12px;border-radius:10px;cursor:default;margin-bottom:2px}
.pitem:hover{background:var(--fill)}
.pitem.on{background:rgba(10,132,255,.14)}
.pitem b{display:block;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pitem small{color:var(--label2);font-size:12.5px;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pdetail{overflow:auto;min-height:0;display:flex;flex-direction:column}
.nscroll{flex:1;overflow:auto;min-height:0;display:flex;flex-direction:column}
.nti{border:0;outline:none;background:transparent;color:var(--label);font:inherit;font-size:24px;font-weight:700;padding:20px 34px 4px}
.nti::placeholder{color:var(--label3)}
.ned{flex:1;outline:none;padding:8px 34px 60px;font-size:16px;line-height:1.55}
.ned img{max-width:100%;border-radius:10px;display:block;margin:6px 0}
.pitem.picked{background:rgba(10,132,255,.22)}
.pitem{user-select:none}
.nbin{margin:6px 10px 12px;padding:10px 12px;border-radius:10px;background:var(--fill);color:var(--label2);text-align:left;font-size:14px}
.ned:empty:before{content:'Note';color:var(--label3)}
.ned blockquote{margin:4px 0;border-left:3px solid var(--sep);padding-left:10px;color:var(--label2)}
.ned a{color:var(--accent)}
.ned ul.px-check{list-style:none;padding-left:2px}
.ned ul.px-check>li{position:relative;padding-left:30px;margin:4px 0}
.ned ul.px-check>li:before{content:"";position:absolute;left:0;top:3px;width:17px;height:17px;border:2px solid var(--label3);border-radius:50%;cursor:pointer}
.ned ul.px-check>li.done{color:var(--label2);text-decoration:line-through}
.ned ul.px-check>li.done:before{background:var(--accent);border-color:var(--accent);box-shadow:inset 0 0 0 3px var(--bg)}
.ntb{display:flex;align-items:center;gap:2px;padding:8px 14px;border-bottom:.5px solid var(--sep);flex-wrap:wrap}
.ntb button{min-width:32px;height:30px;border-radius:7px;display:inline-flex;align-items:center;justify-content:center;padding:0 6px}
.ntb button:hover{background:var(--fill)}
.nfiles{display:flex;gap:6px;flex-wrap:wrap;padding:0 34px 16px}
.chip2{display:inline-flex;align-items:center;gap:6px;background:var(--fill);border-radius:10px;padding:6px 10px;font-size:13px;cursor:pointer}
.chip2:hover{background:var(--fill2)}
.cal{padding:14px 18px 40px;overflow:auto}
.calh{display:flex;align-items:center;gap:8px;margin-bottom:10px}
.calh h2{margin:0;font-size:22px;flex:1}
.cgrid{display:grid;grid-template-columns:repeat(7,1fr);border-top:.5px solid var(--sep);border-left:.5px solid var(--sep)}
.cgrid .dow{padding:6px 8px;font-size:12px;color:var(--label2);font-weight:600;border-right:.5px solid var(--sep);border-bottom:.5px solid var(--sep)}
.cday{min-height:104px;padding:4px 6px;border-right:.5px solid var(--sep);border-bottom:.5px solid var(--sep);cursor:default;overflow:hidden}
.cday:hover{background:var(--fill)}
.cday .n{font-size:13px;font-weight:600;width:24px;height:24px;border-radius:12px;display:inline-flex;align-items:center;justify-content:center}
.cday.out .n{color:var(--label3)}
.cday.today .n{background:var(--red);color:#fff}
.cday.sel{background:rgba(10,132,255,.08)}
.ev{font-size:12px;border-radius:5px;padding:1px 6px;margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;cursor:pointer}
.dlist{margin-top:16px}
.form{display:grid;grid-template-columns:96px 1fr;gap:10px 12px;align-items:center;min-width:min(440px,86vw)}
.form label{color:var(--label2);font-size:14px}
.form input,.form select,.form textarea{width:100%;height:36px;border-radius:9px;border:1px solid var(--sep);background:var(--bg);padding:0 10px;font:inherit;color:inherit;outline:none}
.form textarea{height:80px;padding:8px 10px;resize:vertical}
.form input:focus,.form select:focus,.form textarea:focus{border-color:var(--accent)}
.kv{display:flex;align-items:center;gap:12px;padding:12px 0;border-bottom:.5px solid var(--sep)}
.kv .k{width:110px;color:var(--label2);font-size:14px;flex:none}
.kv .v{flex:1;min-width:0;word-break:break-all}
.codes{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:12px;padding:18px 22px}
.code{background:var(--bg2);border-radius:14px;padding:14px 16px;cursor:pointer;display:flex;align-items:center;gap:12px}
.code:hover{filter:brightness(1.05)}
.code .num{font-size:28px;font-weight:600;letter-spacing:2px;color:var(--accent);font-variant-numeric:tabular-nums}
.code.end .num{color:var(--red)}
.ring{width:34px;height:34px;flex:none}
.status{padding:30px;max-width:560px}
.srow{display:flex;justify-content:space-between;padding:14px 4px;border-bottom:.5px solid var(--sep);font-size:16px}
.srow b.ok{color:var(--green)}.srow b.down{color:var(--red)}
.plist .search{flex:none;width:auto}
.plist .top .crumbs{flex:1;min-width:0}
@media (max-width:760px){.pane2{grid-template-columns:1fr}.pane2.detail .plist{display:none}.pane2:not(.detail) .pdetail{display:none}.plist{border-right:0}.plist .top{flex-wrap:nowrap}.ned{padding:8px 18px 60px}.nti{padding:16px 18px 4px;font-size:22px}.nfiles{padding:0 18px 16px}
.cal{padding:12px 12px 40px}.calh{gap:4px}.calh h2{font-size:19px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;min-width:0}.calh .btn{white-space:nowrap;padding:0 10px}
.cday{min-height:58px;padding:3px}.cday .n{font-size:12px;width:22px;height:22px}.ev{font-size:0;height:4px;padding:0;margin-top:3px;border-left:0!important;background:var(--c)!important;border-radius:2px}
.pwd{padding:16px 18px!important}.kv .k{width:84px}.codes{padding:12px;grid-template-columns:1fr}.status{padding:18px}}
`;

export const cloudAppsScript = String.raw`
// ── Records ──
const recs = { notes: new Map(), cal: new Map(), pw: new Map(), auth: new Map() };
const recLoaded = {};
async function recLoad(kind, force) {
  if (!pxSession.rk || !pxSession.rk[kind]) return;
  if (recLoaded[kind] && !force) return;
  const j = await pxJson('GET', '/cloud/r/' + kind + '?since=0');
  const m = new Map();
  for (const it of j.items || []) {
    if (it.del || !it.ct) continue;
    try { m.set(it.id, JSON.parse(pxDec.decode(await pxOpenPiece(pxSession.rk[kind], pxUnB64(it.ct))))); } catch (e) {}
  }
  recs[kind] = m;
  recLoaded[kind] = true;
}
async function recPut(kind, obj) {
  obj.u = Date.now();
  recs[kind].set(obj.id, obj);
  const ct = pxB64(await pxSealPiece(pxSession.rk[kind], pxEnc.encode(JSON.stringify(obj))));
  await pxJson('POST', '/cloud/r/' + kind, { id: obj.id, ct });
}
async function recDel(kind, id) { recs[kind].delete(id); await pxJson('POST', '/cloud/r/' + kind + '/delete', { id }); }
function newRecId() { return pxB64u(pxRand(15)); }
let pxNarrow = innerWidth <= 760;
addEventListener('resize', () => { const n = innerWidth <= 760; if (n === pxNarrow) return; pxNarrow = n; try { if (section !== 'files') render(); } catch (e) {} });
function htmlEsc(s) { return esc(s == null ? '' : String(s)); }

function sectionMain(sec) {
  if (sec === 'notes') return notesMain();
  if (sec === 'cal') return calMain();
  if (sec === 'pw') return pwMain();
  if (sec === 'auth') return authMain();
  if (sec === 'links') return linksMain();
  if (sec === 'sf') return sfMain();
  return statusMain();
}
function loadingInto(el, kind, then) {
  el.append(h('div', { class: 'empty', html: '<span class="spin"></span>' }));
  recLoad(kind).then(() => { if (section === then) render(); }).catch((e) => { el.innerHTML = '<div class="empty">' + esc(e.message) + '</div>'; });
}

// ── Notes ──
// Same as the app: a title ('ti'), the note as HTML, photos as hidden Cloud
// files (<img data-f>), Recently Deleted ('del', 30 days), pins, locks.
let noteOpen = '', noteQuery = '', noteTimer = null, noteBin = false, notePick = null, noteSaved = '';
const noteSel = new Set();
function noteHasTitle(n) { return typeof n.ti === 'string'; }
function noteTitle(n) {
  if (noteHasTitle(n) && n.ti.trim()) return n.ti.trim();
  const t = (n.text || '').trim().split('\n').find((l) => l.trim());
  return t ? t.trim() : 'New note';
}
function notePreview(n) {
  if (n.lock) return 'Locked';
  const lines = (n.text || '').trim().split('\n').filter((l) => l.trim());
  return (noteHasTitle(n) && n.ti.trim() ? lines : lines.slice(1)).join(' ');
}
/** An older note: its first line becomes the title. */
function noteSplit(n) {
  if (noteHasTitle(n)) return { ti: n.ti, html: n.html || '' };
  const d = document.createElement('div');
  d.innerHTML = n.html || '';
  let ti = '';
  const walk = (el) => {
    for (const c of [...el.childNodes]) {
      if (ti) return;
      if (c.nodeType === 3) { if (c.textContent.trim()) { ti = c.textContent.trim(); c.remove(); } continue; }
      if (c.nodeType !== 1) continue;
      if (/^(DIV|P|H1|H2|H3|LI|BLOCKQUOTE)$/.test(c.nodeName) && c.textContent.trim() && !c.querySelector('div,p,ul,ol,li')) { ti = c.textContent.trim(); c.remove(); return; }
      walk(c);
    }
  };
  walk(d);
  while (d.firstChild && d.firstChild.nodeType === 1 && !d.firstChild.textContent.trim() && !d.firstChild.querySelector('img')) d.firstChild.remove();
  return { ti: ti.slice(0, 200), html: d.innerHTML };
}
function noteBinCleanup() {
  const cut = Date.now() - 30 * 86400000;
  for (const n of [...recs.notes.values()]) if (n.del && n.del < cut) noteErase(n).catch(() => {});
}
async function noteErase(n) {
  await recDel('notes', n.id);
  const names = new Set((n.files || []).map((f) => f.f));
  const gone = items.filter((i) => names.has(i.meta.n));
  for (const it of gone) { try { await pxJson('POST', '/cloud/files/' + it.id + '/delete', {}); } catch (e) {} }
}
function notesMain() {
  const main = h('div', { class: 'main' });
  if (!recLoaded.notes) { loadingInto(main, 'notes', 'notes'); return main; }
  noteBinCleanup();
  const all = [...recs.notes.values()];
  const binCount = all.filter((n) => n.del).length;
  if (noteBin && !binCount) noteBin = false;
  const q = noteQuery.toLowerCase();
  const list = all.filter((n) => !!n.del === noteBin)
    .filter((n) => !q || (n.lock ? noteTitle(n) : (n.ti || '') + '\n' + (n.text || '')).toLowerCase().includes(q))
    .sort((a, b) => noteBin ? (b.del - a.del) : ((!!b.pin - !!a.pin) || (b.u || 0) - (a.u || 0)));
  for (const id of [...noteSel]) if (!list.some((n) => n.id === id)) noteSel.delete(id);
  const order = list.map((n) => n.id);
  const pickTo = (id) => {
    if (notePick == null) return;
    const a = order.indexOf(notePick.from), b = order.indexOf(id);
    if (a < 0 || b < 0) return;
    noteSel.clear(); for (const x of notePick.base) noteSel.add(x);
    for (const x of order.slice(Math.min(a, b), Math.max(a, b) + 1)) noteSel.add(x);
    for (const el of document.querySelectorAll('.pitem[data-id]')) el.classList.toggle('picked', noteSel.has(el.dataset.id));
    const c = $('nselc'); if (c) c.textContent = noteSel.size + ' selected';
  };
  const items2 = h('div', { class: 'items' }, list.length ? list.map((n) => {
    const el = h('div', { class: 'pitem' + (noteOpen === n.id && !noteSel.size ? ' on' : '') + (noteSel.has(n.id) ? ' picked' : ''), 'data-id': n.id }, [
      h('b', { text: (n.pin ? '📌 ' : '') + (n.lock ? '🔒 ' : '') + noteTitle(n) }), h('small', { text: notePreview(n) || new Date(n.u || 0).toLocaleDateString() }),
    ]);
    el.addEventListener('mousedown', (e) => {
      if (e.button !== 0) return;
      // Hold and drag down the list to pick several (or Shift/Cmd-click).
      if (e.shiftKey && noteSel.size) { notePick = { from: [...noteSel][0], base: [] }; pickTo(n.id); notePick = null; render(); e.preventDefault(); return; }
      if (e.metaKey || e.ctrlKey) { noteSel.has(n.id) ? noteSel.delete(n.id) : noteSel.add(n.id); render(); e.preventDefault(); return; }
      const t0 = Date.now(), x0 = e.clientY;
      const move = (ev) => { if (notePick == null && Math.abs(ev.clientY - x0) > 8) notePick = { from: n.id, base: [...noteSel] }; if (notePick) { const it = document.elementFromPoint(ev.clientX, ev.clientY); const pi = it && it.closest && it.closest('.pitem[data-id]'); if (pi) pickTo(pi.dataset.id); ev.preventDefault(); } };
      const upf = () => { removeEventListener('mousemove', move); removeEventListener('mouseup', upf); if (notePick) { notePick = null; render(); return; } if (Date.now() - t0 < 600) openNote(n); };
      addEventListener('mousemove', move); addEventListener('mouseup', upf);
    });
    // Phones: a tap opens (a scroll doesn't).
    let ty = null;
    el.addEventListener('touchstart', (e) => { ty = e.touches[0].clientY; }, { passive: true });
    el.addEventListener('touchend', (e) => { const moved = ty === null || Math.abs((e.changedTouches[0] || {}).clientY - ty) > 10; ty = null; if (moved) return; e.preventDefault(); openNote(n); });
    return el;
  }) : h('div', { class: 'empty', text: q ? 'Nothing found' : noteBin ? 'Nothing here' : 'No notes' }));
  const selBar = noteSel.size ? h('div', { class: 'selbar', style: 'margin:0 10px 6px' }, [
    h('b', { id: 'nselc', text: noteSel.size + ' selected' }), h('span', { style: 'flex:1' }),
    noteBin ? h('button', { class: 'btn', text: 'Recover', onclick: async () => { for (const id of noteSel) { const x = recs.notes.get(id); if (x) { delete x.del; await recPut('notes', x); } } noteSel.clear(); render(); } }) : h('button', { class: 'btn', text: 'Pin', onclick: async () => { const pin = ![...noteSel].every((id) => recs.notes.get(id) && recs.notes.get(id).pin); for (const id of noteSel) { const x = recs.notes.get(id); if (x) { x.pin = pin; await recPut('notes', x); } } noteSel.clear(); render(); } }),
    h('button', { class: 'btn red', text: 'Delete', onclick: async () => {
      if (noteBin) { if (!(await confirmBox('Delete ' + noteSel.size + ' for good?', 'Delete'))) return; for (const id of noteSel) { const x = recs.notes.get(id); if (x) await noteErase(x); } }
      else for (const id of noteSel) { const x = recs.notes.get(id); if (x) { x.del = Date.now(); x.pin = false; await recPut('notes', x); } }
      if (noteSel.has(noteOpen)) noteOpen = '';
      noteSel.clear(); render();
    } }),
    h('button', { class: 'btn', text: 'Done', onclick: () => { noteSel.clear(); render(); } }),
  ]) : null;
  const lp = h('div', { class: 'plist' }, [
    h('div', { class: 'top' }, [
      h('div', { class: 'crumbs', text: noteBin ? 'Recently Deleted' : 'Notes' }),
      noteBin ? h('button', { class: 'btn', text: 'Back', onclick: () => { noteBin = false; noteSel.clear(); render(); } })
        : h('button', { class: 'icon', title: 'New note', html: ICONS.pencil, onclick: () => { const n = { id: newRecId(), ti: '', html: '', text: '', files: [] }; recs.notes.set(n.id, n); noteOpen = n.id; noteSel.clear(); render(); setTimeout(() => { const e = document.querySelector('.nti'); if (e) e.focus(); }, 30); } }),
    ]),
    h('label', { class: 'search', style: 'margin:10px', html: ICONS.search }, h('input', { placeholder: 'Search', value: noteQuery, oninput: (e) => { noteQuery = e.target.value; const p = e.target.selectionStart; render(); const i = document.querySelector('.plist .search input'); if (i) { i.focus(); i.setSelectionRange(p, p); } } })),
    selBar,
    items2,
    !noteBin && binCount ? h('button', { class: 'nbin', text: 'Recently Deleted  ' + binCount, onclick: () => { noteBin = true; noteSel.clear(); noteOpen = ''; render(); } }) : null,
  ]);
  const n = recs.notes.get(noteOpen);
  const detail = n && !n.del ? (n.lock ? h('div', { class: 'pdetail' }, h('div', { class: 'empty', html: ICONS.lock + '<div>Locked. Open it on your phone</div>' })) : noteEditor(n))
    : h('div', { class: 'pdetail' }, h('div', { class: 'empty', html: ICONS.pencil + '<div>' + (noteBin ? 'Deleted notes stay here 30 days' : 'No note open') + '</div>' }));
  main.append(h('div', { class: 'pane2' + (n && !n.del ? ' detail' : '') }, [lp, detail]));
  return main;
}
function openNote(n) {
  if (noteSel.size) { noteSel.has(n.id) ? noteSel.delete(n.id) : noteSel.add(n.id); render(); return; }
  if (n.del) {
    menu(innerWidth / 2 - 90, 160, [
      { t: 'Recover', f: async () => { delete n.del; await recPut('notes', n); render(); } },
      { t: 'Delete now', red: true, f: async () => { if (await confirmBox('Delete this note for good?', 'Delete')) { await noteErase(n); render(); } } },
    ]);
    return;
  }
  noteOpen = n.id; render();
}
/** Photos in a note are hidden Cloud files: shown from here, never stored as addresses. */
const notePhotoUrls = new Map();
async function notePhotoUrl(name) {
  if (notePhotoUrls.has(name)) return notePhotoUrls.get(name);
  let it = items.find((i) => i.meta.n === name);
  if (!it) it = (await pxFiles()).items.find((i) => i.meta.n === name);
  if (!it) return '';
  const url = URL.createObjectURL(new Blob([await pxDownload(it)], { type: it.meta.m || 'image/jpeg' }));
  notePhotoUrls.set(name, url);
  return url;
}
function noteEditor(n) {
  const split = noteSplit(n);
  const ti = h('input', { class: 'nti', placeholder: 'Title', value: split.ti, maxlength: 200 });
  const ed = h('div', { class: 'ned', contenteditable: 'true', spellcheck: 'true', 'data-ph': 'Note' });
  ed.innerHTML = split.html;
  for (const img of ed.querySelectorAll('img[data-f]')) notePhotoUrl(img.dataset.f).then((u) => { if (u) img.src = u; }).catch(() => {});
  for (const img of ed.querySelectorAll('img:not([data-f])')) img.remove();
  const status = h('span', { class: 'muted', style: 'font-size:12px;margin-right:6px', text: noteSaved });
  const bodyHtml = () => { const c = ed.cloneNode(true); for (const i of c.querySelectorAll('img')) { i.removeAttribute('src'); if (!i.dataset.f) i.remove(); } return c.innerHTML; };
  const save = () => {
    clearTimeout(noteTimer);
    status.textContent = 'Saving…';
    noteTimer = setTimeout(async () => {
      n.ti = ti.value; n.html = bodyHtml(); n.text = ed.innerText.trim();
      const inNote = new Set([...ed.querySelectorAll('img[data-f]')].map((i) => i.dataset.f));
      n.files = (n.files || []).filter((f) => !f.img || inNote.has(f.f));
      if (!n.ti.trim() && !n.text.trim() && !(n.files || []).length) { status.textContent = ''; return; }
      try { await recPut('notes', n); noteSaved = 'Saved'; status.textContent = 'Saved'; const it = document.querySelector('.pitem.on b'); if (it) it.textContent = (n.pin ? '📌 ' : '') + noteTitle(n); } catch (e) { status.textContent = ''; toast(e.message); }
    }, 700);
  };
  ti.addEventListener('input', save);
  ti.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); ed.focus(); } });
  ed.addEventListener('input', save);
  ed.addEventListener('click', (e) => { const li = e.target.closest && e.target.closest('ul.px-check>li'); if (li && e.clientX - li.getBoundingClientRect().left < 28) { li.classList.toggle('done'); save(); } });
  const cmd = (c, v) => { ed.focus(); document.execCommand('styleWithCSS', false, false); document.execCommand(c, false, v === undefined ? null : v); save(); };
  const check = () => {
    ed.focus();
    const at = getSelection().anchorNode, el = at && (at.nodeType === 1 ? at : at.parentElement);
    const ul = el && el.closest('ul');
    if (ul && ul.classList.contains('px-check')) { document.execCommand('insertUnorderedList'); save(); return; }
    if (!ul) document.execCommand('insertUnorderedList');
    const a2 = getSelection().anchorNode, el2 = a2 && (a2.nodeType === 1 ? a2 : a2.parentElement), ul2 = el2 && el2.closest('ul');
    if (ul2) ul2.classList.add('px-check');
    save();
  };
  const addPhoto = () => {
    const inp = h('input', { type: 'file', accept: 'image/*', style: 'display:none' });
    inp.addEventListener('change', async () => {
      const file = inp.files[0]; inp.remove();
      if (!file) return;
      if (file.size > 30 * 1048576) { toast('Up to 30 MB'); return; }
      const stored = 'nf-' + newRecId() + '-photo.' + ((file.name.split('.').pop() || 'jpg').toLowerCase().replace(/[^a-z0-9]/g, '') || 'jpg');
      ed.focus();
      const url = URL.createObjectURL(file);
      notePhotoUrls.set(stored, url);
      document.execCommand('insertHTML', false, '<div><img data-f="' + stored + '" src="' + url + '" alt=""></div><div><br></div>');
      n.files = (n.files || []).concat([{ n: 'Photo', f: stored, img: true }]);
      save();
      try { await pxUpload(new Uint8Array(await file.arrayBuffer()), { n: stored, m: file.type || 'image/jpeg', h: 1 }); } catch (e) { toast(e.message); }
    });
    document.body.append(inp); inp.click();
  };
  const b = (html, title, f) => h('button', { title, html, onmousedown: (e) => e.preventDefault(), onclick: f });
  const tb = h('div', { class: 'ntb' }, [
    h('button', { class: 'icon', style: 'display:none', id: 'nback', html: ICONS.back, onclick: () => { noteOpen = ''; render(); } }),
    b('<b>B</b>', 'Bold', () => cmd('bold')), b('<i>I</i>', 'Italic', () => cmd('italic')), b('<u>U</u>', 'Underline', () => cmd('underline')), b('<s>S</s>', 'Strikethrough', () => cmd('strikeThrough')),
    b('H', 'Heading', () => cmd('formatBlock', 'h2')), b('¶', 'Text', () => cmd('formatBlock', 'div')),
    b('☑', 'Checklist', check), b('•', 'Bullets', () => cmd('insertUnorderedList')), b('1.', 'Numbers', () => cmd('insertOrderedList')),
    b('🔗', 'Link', () => { const u = prompt('Link', 'https://'); if (u && u.length > 4) cmd('createLink', /:\/\//.test(u) ? u : 'https://' + u); }),
    b('🖼', 'Photo', addPhoto),
    h('span', { style: 'flex:1' }),
    status,
    b(ICONS.clip.replace('<svg', '<svg width="17" height="17"'), 'Attach', () => attachToNote(n)),
    b(ICONS.more.replace('<svg', '<svg width="17" height="17"'), 'More', (e) => {
      e.stopPropagation(); // or the same click closes the menu at once
      const r = e.currentTarget.getBoundingClientRect();
      menu(r.right - 190, r.bottom, [
        { t: n.pin ? 'Unpin' : 'Pin', f: async () => { n.pin = !n.pin; await recPut('notes', n); render(); } },
        { t: 'Copy text', f: () => navigator.clipboard.writeText([ti.value.trim(), ed.innerText.trim()].filter(Boolean).join('\n\n')).then(() => toast('Copied')) },
        { t: 'Delete note', red: true, f: async () => { n.del = Date.now(); n.pin = false; await recPut('notes', n); noteOpen = ''; render(); toast('Moved to Recently Deleted'); } },
      ]);
    }),
  ]);
  const files = h('div', { class: 'nfiles' }, (n.files || []).filter((f) => !f.img).map((f) => h('span', { class: 'chip2', title: 'Download', onclick: () => noteFile(f) }, [h('span', { html: ICONS.clip.replace('<svg', '<svg width="13" height="13"') }), f.n])));
  if (innerWidth <= 760) setTimeout(() => { const bk = $('nback'); if (bk) bk.style.display = ''; }, 0);
  noteSaved = '';
  return h('div', { class: 'pdetail' }, [tb, h('div', { class: 'nscroll' }, [ti, ed, files])]);
}
async function noteFile(f) {
  try {
    const it = items.find((i) => i.meta.n === f.f) || (await pxFiles()).items.find((i) => i.meta.n === f.f);
    if (!it) { toast('Still uploading'); return; }
    const b = await pxDownload(it);
    const url = URL.createObjectURL(new Blob([b], { type: it.meta.m || 'application/octet-stream' }));
    const a = h('a', { href: url, download: f.n }); document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  } catch (e) { toast(e.message); }
}
function attachToNote(n) {
  const inp = h('input', { type: 'file', style: 'display:none' });
  inp.addEventListener('change', async () => {
    const file = inp.files[0]; inp.remove();
    if (!file) return;
    if (file.size > 100 * 1048576) { toast('Up to 100 MB'); return; }
    toast('Adding…');
    try {
      const stored = 'nf-' + newRecId() + '-' + file.name;
      await pxUpload(new Uint8Array(await file.arrayBuffer()), { n: stored, m: file.type || guessType(file.name), h: 1 });
      n.files = (n.files || []).concat([{ n: file.name, f: stored }]);
      await recPut('notes', n);
      render();
    } catch (e) { toast(e.message); }
  });
  document.body.append(inp); inp.click();
}

// ── Calendar ──
let calMonth = new Date(new Date().getFullYear(), new Date().getMonth(), 1), calSel = new Date();
const MONTHS = ['January','February','March','April','May','June','July','August','September','October','November','December'];
function sameDay(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate(); }
function addMonths(d, n) { const y = d.getFullYear() + Math.floor((d.getMonth() + n) / 12), m = ((d.getMonth() + n) % 12 + 12) % 12; const last = new Date(y, m + 1, 0).getDate(); return new Date(y, m, Math.min(d.getDate(), last), d.getHours(), d.getMinutes()); }
function occurrences(e, from, to) {
  const out = [], start = new Date(e.start), len = Math.max(0, (e.end || e.start) - e.start), until = e.until ? new Date(e.until) : null;
  let s = new Date(start);
  const step = e.rep === 'daily' ? 1 : e.rep === 'weekly' ? 7 : 0;
  if (step && s < from) { const days = Math.floor((from - s) / 86400000 / step) * step - step; if (days > 0) s = new Date(s.getFullYear(), s.getMonth(), s.getDate() + days, s.getHours(), s.getMinutes()); }
  for (let n = 0; n < 5000; n++) {
    if (s >= to || (until && s > until)) break;
    if (s.getTime() + len > from.getTime() || s >= from) out.push(new Date(s));
    if (e.rep === 'daily') s = new Date(s.getFullYear(), s.getMonth(), s.getDate() + 1, s.getHours(), s.getMinutes());
    else if (e.rep === 'weekly') s = new Date(s.getFullYear(), s.getMonth(), s.getDate() + 7, s.getHours(), s.getMinutes());
    else if (e.rep === 'monthly') s = addMonths(start, (s.getFullYear() - start.getFullYear()) * 12 + s.getMonth() - start.getMonth() + 1);
    else if (e.rep === 'yearly') s = addMonths(start, (s.getFullYear() - start.getFullYear()) * 12 + s.getMonth() - start.getMonth() + 12);
    else break;
  }
  return out;
}
function calendars() { return [...recs.cal.values()].filter((x) => x.t === 'cal'); }
function colorOf(id) { const c = calendars().find((x) => x.id === id); return c ? '#' + (c.col >>> 0).toString(16).padStart(8, '0').slice(2) : '#0a84ff'; }
function onDay(d) {
  const from = new Date(d.getFullYear(), d.getMonth(), d.getDate()), to = new Date(from.getFullYear(), from.getMonth(), from.getDate() + 1);
  const out = [];
  for (const e of recs.cal.values()) if (e.t === 'ev') for (const s of occurrences(e, from, to)) if (s < to) out.push([e, s]);
  return out.sort((a, b) => (!!b[0].all - !!a[0].all) || a[1] - b[1]);
}
function hm(d) { return d.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' }); }
function calMain() {
  const main = h('div', { class: 'main' });
  if (!recLoaded.cal) { loadingInto(main, 'cal', 'cal'); return main; }
  const box = h('div', { class: 'cal' });
  box.append(h('div', { class: 'calh' }, [
    h('h2', { text: (innerWidth <= 760 ? MONTHS[calMonth.getMonth()].slice(0, 3) : MONTHS[calMonth.getMonth()]) + ' ' + calMonth.getFullYear() }),
    h('button', { class: 'btn', text: 'Today', onclick: () => { calSel = new Date(); calMonth = new Date(calSel.getFullYear(), calSel.getMonth(), 1); render(); } }),
    h('button', { class: 'icon', html: ICONS.back, onclick: () => { calMonth = addMonths(calMonth, -1); render(); } }),
    h('button', { class: 'icon', style: 'transform:scaleX(-1)', html: ICONS.back, onclick: () => { calMonth = addMonths(calMonth, 1); render(); } }),
    h('button', { class: 'btn blue', text: 'New event', onclick: () => eventDialog(null, calSel) }),
  ]));
  const grid = h('div', { class: 'cgrid' });
  for (const d of ['Mon','Tue','Wed','Thu','Fri','Sat','Sun']) grid.append(h('div', { class: 'dow', text: d }));
  const lead = (calMonth.getDay() + 6) % 7, daysIn = new Date(calMonth.getFullYear(), calMonth.getMonth() + 1, 0).getDate();
  const cells = Math.ceil((lead + daysIn) / 7) * 7;
  for (let i = 0; i < cells; i++) {
    const d = new Date(calMonth.getFullYear(), calMonth.getMonth(), i - lead + 1);
    const list = onDay(d);
    const cell = h('div', { class: 'cday' + (d.getMonth() !== calMonth.getMonth() ? ' out' : '') + (sameDay(d, new Date()) ? ' today' : '') + (sameDay(d, calSel) ? ' sel' : ''), onclick: () => { calSel = d; render(); }, ondblclick: () => eventDialog(null, d) }, [h('span', { class: 'n', text: String(d.getDate()) })]);
    for (const [e, s] of list.slice(0, 3)) cell.append(h('div', { class: 'ev', style: '--c:' + colorOf(e.calId) + ';background:' + colorOf(e.calId) + '33;border-left:3px solid ' + colorOf(e.calId), text: (e.all ? '' : hm(s) + ' ') + (e.title || 'Event'), onclick: (ev) => { ev.stopPropagation(); eventDialog(e); } }));
    if (list.length > 3) cell.append(h('div', { class: 'muted', style: 'font-size:11px', text: '+' + (list.length - 3) }));
    grid.append(cell);
  }
  box.append(grid);
  const day = onDay(calSel);
  box.append(h('div', { class: 'dlist' }, [h('h3', { style: 'margin:0 0 8px', text: calSel.toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' }) })].concat(
    day.length ? day.map(([e, s]) => h('div', { class: 'pitem', style: 'border-left:4px solid ' + colorOf(e.calId), onclick: () => eventDialog(e) }, [h('b', { text: e.title || 'Event' }), h('small', { text: (e.all ? 'All day' : hm(s) + ' – ' + hm(new Date(s.getTime() + Math.max(0, (e.end || e.start) - e.start)))) + (e.place ? ' · ' + e.place : '') })]))
      : [h('div', { class: 'muted', text: 'No events' })])));
  main.append(box);
  return main;
}
function localInput(d, dateOnly) { const p = (n) => String(n).padStart(2, '0'); const s = d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()); return dateOnly ? s : s + 'T' + p(d.getHours()) + ':' + p(d.getMinutes()); }
function eventDialog(e, day) {
  const isNew = !e;
  const base = day || new Date();
  e = e ? Object.assign({}, e) : { id: newRecId(), t: 'ev', title: '', start: new Date(base.getFullYear(), base.getMonth(), base.getDate(), 9).getTime(), end: new Date(base.getFullYear(), base.getMonth(), base.getDate(), 10).getTime(), calId: (calendars().find((c) => c.name === 'Personal') || calendars()[0] || { id: 'cal-personal-0001' }).id, rem: [15] };
  const f = {};
  const input = (k, attrs) => (f[k] = h('input', attrs));
  const allDay = h('input', { type: 'checkbox', checked: !!e.all, style: 'width:auto;height:auto' });
  const start = input('start', { type: e.all ? 'date' : 'datetime-local', value: localInput(new Date(e.start), e.all) });
  const end = input('end', { type: e.all ? 'date' : 'datetime-local', value: localInput(new Date(e.end || e.start), e.all) });
  allDay.addEventListener('change', () => { start.type = end.type = allDay.checked ? 'date' : 'datetime-local'; start.value = localInput(new Date(e.start), allDay.checked); end.value = localInput(new Date(e.end || e.start), allDay.checked); });
  const cal = h('select', {}, calendars().map((c) => h('option', { value: c.id, selected: c.id === e.calId, text: c.name })));
  const rep = h('select', {}, [['', 'Never'], ['daily', 'Every day'], ['weekly', 'Every week'], ['monthly', 'Every month'], ['yearly', 'Every year']].map(([v, t]) => h('option', { value: v, selected: (e.rep || '') === v, text: t })));
  const rem = h('select', {}, [[-1, 'None'], [0, 'At time of event'], [5, '5 minutes before'], [15, '15 minutes before'], [30, '30 minutes before'], [60, '1 hour before'], [1440, '1 day before']].map(([v, t]) => h('option', { value: v, selected: ((e.rem || [])[0] ?? -1) === v, text: t })));
  const notes = h('textarea', {}); notes.value = e.notes || '';
  const close = () => bg.remove();
  const bg = h('div', { class: 'sheetbg', onclick: (ev) => { if (ev.target === bg) close(); } }, h('div', { class: 'sheet' }, [
    h('h3', { text: isNew ? 'New event' : 'Event' }),
    h('div', { class: 'form' }, [
      h('label', { text: 'Title' }), input('title', { type: 'text', value: e.title || '' }),
      h('label', { text: 'Place' }), input('place', { type: 'text', value: e.place || '' }),
      h('label', { text: 'All day' }), allDay,
      h('label', { text: 'Starts' }), start, h('label', { text: 'Ends' }), end,
      h('label', { text: 'Calendar' }), cal, h('label', { text: 'Repeat' }), rep, h('label', { text: 'Alert' }), rem,
      h('label', { text: 'Notes' }), notes,
    ]),
    h('div', { class: 'row' }, [
      isNew ? null : h('button', { class: 'btn red', text: 'Delete', onclick: async () => { if (!(await confirmBox('Delete this event?', 'Delete'))) return; await recDel('cal', e.id); close(); render(); } }),
      h('span', { style: 'flex:1' }),
      h('button', { class: 'btn', text: 'Cancel', onclick: close }),
      h('button', { class: 'btn blue', text: 'Save', onclick: async () => {
        e.title = f.title.value.trim(); if (!e.title) { toast('Add a title'); return; }
        e.place = f.place.value.trim(); e.all = allDay.checked; e.notes = notes.value.trim();
        const s = allDay.checked ? new Date(start.value + 'T00:00') : new Date(start.value);
        let en = allDay.checked ? new Date(new Date(end.value + 'T00:00').getTime() + 86400000) : new Date(end.value);
        if (!(s.getTime() > 0)) { toast('Pick a start'); return; }
        if (!(en.getTime() > 0) || en < s) en = new Date(s.getTime() + (allDay.checked ? 86400000 : 3600000));
        e.start = s.getTime(); e.end = en.getTime(); e.calId = cal.value; e.rep = rep.value; e.rem = +rem.value < 0 ? [] : [+rem.value];
        if (calendars().find((c) => c.id === e.calId && c.name === 'Birthdays')) { e.rep = 'yearly'; e.all = true; }
        try { await recPut('cal', e); close(); render(); } catch (err) { toast(err.message); }
      } }),
    ]),
  ]));
  document.body.append(bg);
  setTimeout(() => f.title.focus(), 30);
}

// ── Passwords ──
let pwOpen = '', pwQuery = '', pwShow = false;
function pwTitle(l) { if ((l.title || '').trim()) return l.title.trim(); try { return new URL(/:\/\//.test(l.url) ? l.url : 'https://' + l.url).host.replace(/^www\./, ''); } catch (e) { return l.user || 'Login'; } }
let clipTimer = null;
function copySecret(v, what) {
  navigator.clipboard.writeText(v).then(() => toast(what + ' copied'));
  clearTimeout(clipTimer);
  clipTimer = setTimeout(async () => { try { if ((await navigator.clipboard.readText()) === v) await navigator.clipboard.writeText(''); } catch (e) {} }, 60000);
}
function genPassword(len) {
  const sets = ['abcdefghijkmnopqrstuvwxyz', 'ABCDEFGHJKLMNPQRSTUVWXYZ', '23456789', '!@#$%^&*-_=+?'];
  const all = sets.join(''), r = pxRand(len * 2);
  const out = sets.map((s, i) => s[r[i] % s.length]);
  for (let i = out.length; i < len; i++) out.push(all[r[i] % all.length]);
  for (let i = out.length - 1; i > 0; i--) { const j = r[len + i] % (i + 1); [out[i], out[j]] = [out[j], out[i]]; }
  return out.join('');
}
function pwMain() {
  const main = h('div', { class: 'main' });
  if (!recLoaded.pw) { loadingInto(main, 'pw', 'pw'); if (pxSession.rk.auth) recLoad('auth').catch(() => {}); return main; }
  const list = [...recs.pw.values()].filter((l) => !pwQuery || (pwTitle(l) + ' ' + (l.user || '')).toLowerCase().includes(pwQuery.toLowerCase())).sort((a, b) => pwTitle(a).localeCompare(pwTitle(b)));
  const lp = h('div', { class: 'plist' }, [
    h('div', { class: 'top' }, [h('div', { class: 'crumbs', text: 'Passwords' }), h('button', { class: 'icon', title: 'New login', html: ICONS.pencil, onclick: () => pwEdit(null) })]),
    h('label', { class: 'search', style: 'margin:10px', html: ICONS.search }, h('input', { placeholder: 'Search', value: pwQuery, oninput: (e) => { pwQuery = e.target.value; const p = e.target.selectionStart; render(); const i = document.querySelector('.plist .search input'); if (i) { i.focus(); i.setSelectionRange(p, p); } } })),
    h('div', { class: 'items' }, list.length ? list.map((l) => h('div', { class: 'pitem' + (pwOpen === l.id ? ' on' : ''), onclick: () => { pwOpen = l.id; pwShow = false; render(); } }, [h('b', { text: pwTitle(l) }), h('small', { text: l.user || ' ' })])) : h('div', { class: 'empty', text: 'No passwords' })),
  ]);
  const l = recs.pw.get(pwOpen);
  let detail;
  if (!l) detail = h('div', { class: 'pdetail' }, h('div', { class: 'empty', html: ICONS.lock + '<div>Nothing open</div>' }));
  else {
    const kv = (k, v, copy) => h('div', { class: 'kv' }, [h('div', { class: 'k', text: k }), h('div', { class: 'v' }, v), copy ? h('button', { class: 'btn', style: 'height:28px', text: 'Copy', onclick: copy }) : null]);
    const otp = l.auth && recs.auth.get(l.auth);
    const codeEl = h('span', { style: 'font-size:22px;font-weight:600;color:var(--accent)' });
    if (otp) totpNow(otp).then((c) => { codeEl.textContent = c; });
    detail = h('div', { class: 'pdetail pwd', style: 'padding:22px 30px' }, [
      h('div', { style: 'display:flex;align-items:center;gap:10px;margin-bottom:10px' }, [h('button', { class: 'icon', id: 'pback', style: innerWidth <= 760 ? '' : 'display:none', html: ICONS.back, onclick: () => { pwOpen = ''; render(); } }), h('h2', { style: 'margin:0;flex:1', text: pwTitle(l) }), h('button', { class: 'btn', text: 'Edit', onclick: () => pwEdit(l) })]),
      l.user ? kv('Username', l.user, () => copySecret(l.user, 'Username')) : null,
      kv('Password', h('span', { style: 'font-family:ui-monospace,Menlo,monospace', text: pwShow ? l.pass : '••••••••••' }), () => copySecret(l.pass || '', 'Password')),
      h('div', {}, h('button', { class: 'btn', style: 'height:28px;margin:8px 0', text: pwShow ? 'Hide' : 'Show', onclick: () => { pwShow = !pwShow; render(); } })),
      otp ? kv('Code', codeEl, async () => copySecret(await totpNow(otp), 'Code')) : null,
      l.url ? kv('Website', h('a', { href: /:\/\//.test(l.url) ? l.url : 'https://' + l.url, target: '_blank', rel: 'noopener noreferrer', text: l.url, style: 'color:var(--accent)' })) : null,
      l.notes ? kv('Notes', h('span', { style: 'white-space:pre-wrap', text: l.notes })) : null,
    ]);
  }
  main.append(h('div', { class: 'pane2' + (l ? ' detail' : '') }, [lp, detail]));
  return main;
}
function pwEdit(l) {
  const isNew = !l;
  l = l ? Object.assign({}, l) : { id: newRecId() };
  const f = {};
  const input = (k, attrs) => (f[k] = h('input', Object.assign({ type: 'text', value: l[k] || '', autocomplete: 'off', spellcheck: 'false' }, attrs || {})));
  const notes = h('textarea', {}); notes.value = l.notes || '';
  const close = () => bg.remove();
  const bg = h('div', { class: 'sheetbg', onclick: (ev) => { if (ev.target === bg) close(); } }, h('div', { class: 'sheet' }, [
    h('h3', { text: isNew ? 'New login' : 'Edit login' }),
    h('div', { class: 'form' }, [
      h('label', { text: 'Name' }), input('title'), h('label', { text: 'Website' }), input('url'), h('label', { text: 'Username' }), input('user'),
      h('label', { text: 'Password' }), h('div', { style: 'display:flex;gap:6px' }, [input('pass', { style: 'font-family:ui-monospace,Menlo,monospace' }), h('button', { class: 'btn', text: 'Make', onclick: () => { f.pass.value = genPassword(20); } })]),
      h('label', { text: 'Notes' }), notes,
    ]),
    h('div', { class: 'row' }, [
      isNew ? null : h('button', { class: 'btn red', text: 'Delete', onclick: async () => { if (!(await confirmBox('Delete this login?', 'Delete'))) return; await recDel('pw', l.id); pwOpen = ''; close(); render(); } }),
      h('span', { style: 'flex:1' }),
      h('button', { class: 'btn', text: 'Cancel', onclick: close }),
      h('button', { class: 'btn blue', text: 'Save', onclick: async () => {
        for (const k of ['title', 'url', 'user']) l[k] = f[k].value.trim();
        l.pass = f.pass.value; l.notes = notes.value.trim();
        if (!l.user && !l.pass) { toast('Add a username or password'); return; }
        try { await recPut('pw', l); pwOpen = l.id; close(); render(); } catch (e) { toast(e.message); }
      } }),
    ]),
  ]));
  document.body.append(bg);
  setTimeout(() => f.title.focus(), 30);
}

// ── Authenticator ──
const B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
function b32(s) { let buf = 0, bits = 0; const out = []; for (const ch of String(s).toUpperCase().replace(/[^A-Z2-7]/g, '')) { buf = (buf << 5) | B32.indexOf(ch); bits += 5; if (bits >= 8) { bits -= 8; out.push((buf >> bits) & 255); } buf &= (1 << bits) - 1; } return new Uint8Array(out); }
async function otpCode(secret, counter, digits, algo) {
  const key = await crypto.subtle.importKey('raw', secret, { name: 'HMAC', hash: algo === 'SHA512' ? 'SHA-512' : algo === 'SHA256' ? 'SHA-256' : 'SHA-1' }, false, ['sign']);
  const msg = new Uint8Array(8); const dv = new DataView(msg.buffer); dv.setUint32(0, Math.floor(counter / 4294967296)); dv.setUint32(4, counter >>> 0);
  const hm = new Uint8Array(await crypto.subtle.sign('HMAC', key, msg));
  const o = hm[hm.length - 1] & 15;
  const bin = ((hm[o] & 127) << 24) | (hm[o + 1] << 16) | (hm[o + 2] << 8) | hm[o + 3];
  return String(bin % Math.pow(10, digits)).padStart(digits, '0');
}
function totpNow(a) { const t = Math.floor(Date.now() / 1000); return otpCode(b32(a.sec), a.hotp ? (a.ctr || 0) : Math.floor(t / (a.pd || 30)), a.dg || 6, a.alg || 'SHA1'); }
let authTimer = null;
function authMain() {
  const main = h('div', { class: 'main' });
  if (!recLoaded.auth) { loadingInto(main, 'auth', 'auth'); return main; }
  const list = [...recs.auth.values()].sort((a, b) => (a.ord || 0) - (b.ord || 0));
  const grid = h('div', { class: 'codes' });
  const draw = async () => {
    const t = Math.floor(Date.now() / 1000);
    grid.innerHTML = '';
    for (const a of list) {
      const pd = a.pd || 30, left = pd - (t % pd), code = await totpNow(a);
      const shown = code.length === 6 ? code.slice(0, 3) + ' ' + code.slice(3) : code;
      const pct = left / pd, r = 14, cl = 2 * Math.PI * r;
      grid.append(h('div', { class: 'code' + (left <= 5 && !a.hotp ? ' end' : ''), title: 'Copy', onclick: () => copySecret(code, 'Code') }, [
        h('div', { style: 'flex:1;min-width:0' }, [h('div', { style: 'font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis', text: a.is || a.lb || 'Code' }), a.is && a.lb ? h('div', { class: 'muted', style: 'font-size:12.5px', text: a.lb }) : null, h('div', { class: 'num', text: shown })]),
        a.hotp ? null : h('div', { class: 'ring', html: '<svg viewBox="0 0 34 34"><circle cx="17" cy="17" r="14" fill="none" stroke="var(--fill2)" stroke-width="3"/><circle cx="17" cy="17" r="14" fill="none" stroke="' + (left <= 5 ? 'var(--red)' : 'var(--accent)') + '" stroke-width="3" stroke-dasharray="' + cl + '" stroke-dashoffset="' + (cl * (1 - pct)) + '" transform="rotate(-90 17 17)" stroke-linecap="round"/><text x="17" y="21" text-anchor="middle" font-size="11" fill="var(--label2)">' + left + '</text></svg>' }),
      ]));
    }
    if (!list.length) grid.append(h('div', { class: 'empty', text: 'No codes' }));
  };
  draw();
  clearInterval(authTimer);
  authTimer = setInterval(() => { if (section !== 'auth' || !document.body.contains(grid)) { clearInterval(authTimer); return; } draw(); }, 1000);
  main.append(h('div', { class: 'top' }, h('div', { class: 'crumbs', text: 'Authenticator' })), grid);
  return main;
}

// ── Status ──
function statusMain() {
  const main = h('div', { class: 'main' });
  const box = h('div', { class: 'status' }, [h('h2', { style: 'margin:0 0 10px', text: 'Status' }), h('span', { class: 'spin' })]);
  main.append(box);
  fetch('/status', { cache: 'no-store' }).then((r) => r.json()).then((s) => {
    box.innerHTML = '';
    box.append(h('h2', { style: 'margin:0 0 10px', text: 'Status' }));
    for (const [k, t] of [['chat', 'Chat'], ['cloud', 'Cloud'], ['mail', 'Mail'], ['shield', 'Shield']]) box.append(h('div', { class: 'srow' }, [h('span', { text: t }), h('b', { class: s[k] ? 'ok' : 'down', text: s[k] ? 'Running' : 'Down' })]));
    if (s.notice) box.append(h('p', { class: 'muted', text: s.notice }));
  }).catch(() => { box.innerHTML = '<h2>Status</h2><div class="srow"><span>PeerX</span><b class="down">Down</b></div>'; });
  return main;
}
`;
