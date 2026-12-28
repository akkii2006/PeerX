// Sharing in PeerX Cloud on a computer: public links to files, short links,
// and shared folders. Sealed here in the browser exactly like the app does
// (lib/core/cloud/cloud_crypto.dart cloudLinkSecrets, short_link.dart,
// cloud_shares.dart), so the Pi still sees nothing it can read.

export const shareCss = String.raw`
.lk{display:flex;align-items:center;gap:10px;padding:12px 4px;border-bottom:.5px solid var(--sep)}
.lk .t{flex:1;min-width:0}
.lk .t b{display:block;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.lk .t small{color:var(--label2);font-size:12.5px;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.links{padding:22px 30px 60px;max-width:760px}
.links h2{font-size:18px;margin:22px 0 6px}
.links .mk{display:flex;gap:8px;flex-wrap:wrap;margin:8px 0}
.links .mk input{flex:1;min-width:200px;height:36px;border-radius:9px;border:1px solid var(--sep);background:var(--bg);padding:0 10px;font:inherit;color:inherit;outline:none}
.links .mk input:focus{border-color:var(--accent)}
.linkout{display:flex;gap:8px;align-items:center;margin-top:6px}
.linkout code{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;background:var(--fill);padding:8px 10px;border-radius:8px;font-size:13px}
.sel2{height:36px;border-radius:9px;border:1px solid var(--sep);background:var(--bg);padding:0 8px;font:inherit;color:inherit}
@media (max-width:760px){.links{padding:16px 16px 60px}}
`;

export const shareScript = String.raw`
// ── Sealing, like the app ──
const SHARE_ROUNDS = 100000;
async function pxPbkdf(passBytes, salt, bits) {
  const k = await crypto.subtle.importKey('raw', passBytes, 'PBKDF2', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations: SHARE_ROUNDS }, k, bits));
}
async function sealRaw(raw, plain) { return pxSealPiece(await pxAesKey(raw), plain); }
async function openRaw(raw, blob) { return pxOpenPiece(await pxAesKey(raw), blob); }

// What this browser remembers of links it made (the server can't read them).
let linkFrags = null, shortList = null;
async function loadLinkStore() {
  if (linkFrags === null) linkFrags = (await pxShared('links')) || {};
  if (shortList === null) shortList = (await pxShared('shorts')) || [];
  const mine = (o) => o && o.owner === pxSession.id;
  if (!mine(linkFrags)) linkFrags = { owner: pxSession.id, m: {} };
  if (!Array.isArray(shortList) || (shortList[0] && shortList[0].owner && shortList[0].owner !== pxSession.id)) shortList = [];
}

function expiryPicker() {
  return h('select', { class: 'sel2' }, [['0', 'Never ends'], ['1', '1 day'], ['7', '7 days'], ['30', '30 days']].map(([v, t]) => h('option', { value: v, text: t })));
}
function expiryOf(sel) { const d = +sel.value; return d ? Date.now() + d * 86400000 : 0; }

function showLink(title, url) {
  const bg = h('div', { class: 'sheetbg', onclick: (e) => { if (e.target === bg) bg.remove(); } }, h('div', { class: 'sheet' }, [
    h('h3', { text: title }),
    h('div', { class: 'linkout' }, [h('code', { text: url }), h('button', { class: 'btn blue', text: 'Copy', onclick: () => { navigator.clipboard.writeText(url).then(() => toast('Copied')); } })]),
    h('div', { class: 'row' }, h('button', { class: 'btn', text: 'Done', onclick: () => bg.remove() })),
  ]));
  document.body.append(bg);
}

// ── Public links to a file ──
async function linkDialog(it) {
  const exp = expiryPicker();
  const pw = h('input', { type: 'password', placeholder: 'Password (optional)', autocomplete: 'new-password' });
  const max = h('select', { class: 'sel2' }, [['0', 'Any number of downloads'], ['1', '1 download'], ['10', '10 downloads']].map(([v, t]) => h('option', { value: v, text: t })));
  const go = h('button', { class: 'btn blue', text: 'Make link' });
  const bg = h('div', { class: 'sheetbg', onclick: (e) => { if (e.target === bg) bg.remove(); } }, h('div', { class: 'sheet' }, [
    h('h3', { text: 'Link to ' + it.meta.n }), exp, max, pw,
    h('div', { class: 'row' }, [h('button', { class: 'btn', text: 'Cancel', onclick: () => bg.remove() }), go]),
  ]));
  go.onclick = async () => {
    go.disabled = true; go.textContent = 'Making…';
    try {
      const url = await makeLink(it, expiryOf(exp), +max.value, pw.value);
      bg.remove();
      showLink('Link ready', url);
    } catch (e) { toast(e.message); go.disabled = false; go.textContent = 'Make link'; }
  };
  document.body.append(bg);
}
async function makeLink(it, expires, maxDl, password) {
  const fileKey = pxUnB64(it.meta.k);
  const lmeta = pxB64(await sealRaw(fileKey, pxEnc.encode(JSON.stringify({ n: it.meta.n, m: it.meta.m || '', s: it.meta.s || 0 }))));
  let frag = 'k=' + pxB64u(fileKey);
  if (password) {
    const salt = pxRand(16);
    const wrap = await pxPbkdf(pxEnc.encode(password), salt, 256);
    frag = 'p=' + pxB64u(salt) + '.' + pxB64u(await sealRaw(wrap, fileKey));
  }
  const j = await pxJson('POST', '/cloud/links', { file: it.id, expires, max: maxDl, lmeta });
  await loadLinkStore();
  linkFrags.m[j.id] = frag;
  await pxSharedPut('links', linkFrags);
  return 'https://public.peerx.win/s/' + j.id + '#' + frag;
}

// ── Short links ──
const SHORT_ABC = 'abcdefghijkmnpqrstuvwxyz23456789';
const SHORT_RESERVED = ['relay', 'cloud', 'admin', 'login', 'proxy', 'media', 'files', 'share', 'stats', 'store', 'staff', 'pzapp', 'peerx', 'peerz', 'notes'];
function newShortCode() {
  for (;;) { const r = pxRand(5); let c = ''; for (const b of r) c += SHORT_ABC[b % SHORT_ABC.length]; if (!SHORT_RESERVED.includes(c)) return c; }
}
function cleanUrl(t) {
  t = (t || '').trim();
  if (!t) return null;
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(t)) t = 'https://' + t;
  try { const u = new URL(t); if ((u.protocol !== 'http:' && u.protocol !== 'https:') || !u.hostname.includes('.') || t.length > 3000) return null; } catch (e) { return null; }
  return t;
}
async function makeShort(url, password, expires) {
  for (let tries = 0; ; tries++) {
    const code = newShortCode();
    const d = await pxPbkdf(pxEnc.encode(code), pxEnc.encode('peerx-short-v1'), 512);
    const tag = pxB64u(d.subarray(0, 16));
    const key = password ? await pxPbkdf(pxEnc.encode(code + '|' + password), d.subarray(16, 32), 256) : d.subarray(32, 64);
    const ct = pxB64(await sealRaw(key, pxEnc.encode(url)));
    try { await pxJson('POST', '/cloud/short', { tag, ct, expires, pw: !!password }); }
    catch (e) { if (tries < 3 && e.message === 'Taken') continue; throw e; }
    await loadLinkStore();
    shortList.unshift({ owner: pxSession.id, c: code, u: url, g: tag, t: Date.now(), e: expires, p: !!password });
    await pxSharedPut('shorts', shortList);
    return 'https://' + code + '.peerx.win';
  }
}

// ── Links page ──
let linksData = null;
function linksMain() {
  const main = h('div', { class: 'main' });
  const box = h('div', { class: 'links' });
  main.append(h('div', { class: 'top' }, [h('div', { class: 'crumbs', text: 'Links' })]), h('div', { class: 'body' }, box));
  // Make a short link.
  const url = h('input', { placeholder: 'Address to shorten', inputmode: 'url' });
  const pw = h('input', { type: 'password', placeholder: 'Password (optional)', autocomplete: 'new-password', style: 'max-width:220px' });
  const exp = expiryPicker();
  const make = h('button', { class: 'btn blue', text: 'Shorten' });
  make.onclick = async () => {
    const u = cleanUrl(url.value);
    if (!u) { toast("That doesn't look like a web address"); return; }
    make.disabled = true; make.textContent = 'Making…';
    try { const s = await makeShort(u, pw.value, expiryOf(exp)); showLink('Short link ready', s); render(); }
    catch (e) { toast(e.message); }
    make.disabled = false; make.textContent = 'Shorten';
  };
  box.append(h('h2', { text: 'Short links' }), h('div', { class: 'mk' }, [url, pw, exp, make]));
  const shorts = h('div');
  const pub = h('div', {}, h('div', { class: 'empty', html: '<span class="spin"></span>' }));
  box.append(shorts, h('h2', { text: 'Shared files' }), pub);
  (async () => {
    await loadLinkStore();
    const now = Date.now();
    const live = shortList.filter((s) => !s.e || s.e > now);
    if (!live.length) shorts.append(h('div', { class: 'muted', style: 'padding:8px 4px', text: 'None made here yet' }));
    for (const s of live) {
      const link = 'https://' + s.c + '.peerx.win';
      shorts.append(h('div', { class: 'lk' }, [
        h('div', { class: 't' }, [h('b', { text: link.replace('https://', '') }), h('small', { text: s.u })]),
        h('button', { class: 'btn', text: 'Copy', onclick: () => navigator.clipboard.writeText(link).then(() => toast('Copied')) }),
        h('button', { class: 'btn red', text: 'Delete', onclick: async () => {
          if (!(await confirmBox('Delete this short link?', 'Delete'))) return;
          try { await pxJson('POST', '/cloud/short/' + s.g + '/delete', {}); } catch (e) { if (e.status !== 404) { toast(e.message); return; } }
          shortList = shortList.filter((x) => x.g !== s.g); await pxSharedPut('shorts', shortList); render();
        } }),
      ]));
    }
    try {
      const j = await pxJson('GET', '/cloud/links');
      pub.innerHTML = '';
      const list = (j.links || []).sort((a, b) => b.at - a.at);
      if (!list.length) pub.append(h('div', { class: 'muted', style: 'padding:8px 4px', text: 'None' }));
      for (const l of list) {
        const f = byId(l.file);
        const frag = linkFrags.m[l.id];
        const link = frag ? 'https://public.peerx.win/s/' + l.id + '#' + frag : '';
        const bits = [l.downloads + ' download' + (l.downloads === 1 ? '' : 's')];
        if (l.expires) bits.push('ends ' + when(l.expires));
        if (!frag) bits.push('made on another device');
        pub.append(h('div', { class: 'lk' }, [
          h('div', { class: 't' }, [h('b', { text: f ? f.meta.n : 'A file' }), h('small', { text: bits.join(' · ') })]),
          link ? h('button', { class: 'btn', text: 'Copy', onclick: () => navigator.clipboard.writeText(link).then(() => toast('Copied')) }) : null,
          h('button', { class: 'btn red', text: 'Stop sharing', onclick: async () => {
            try { await pxJson('POST', '/cloud/links/' + l.id + '/delete', {}); delete linkFrags.m[l.id]; await pxSharedPut('links', linkFrags); render(); } catch (e) { toast(e.message); }
          } }),
        ]));
      }
    } catch (e) { pub.innerHTML = '<div class="muted">' + esc(e.message) + '</div>'; }
  })();
  return main;
}

// ── Shared folders ──
let sf = null; // { it, raw, key, items, folder, people }
function myName() { return pxSession.dn || 'Owner'; }
async function newShared() {
  const n = await ask('New shared folder', '', 'Create');
  if (!n) return;
  try {
    const raw = pxRand(32);
    const card = pxB64(await sealRaw(raw, pxEnc.encode(JSON.stringify({ n, o: myName() }))));
    const j = await pxJson('POST', '/cloud/shares', { meta: card });
    await pxJson('POST', '/cloud/files', { size: 0, chunks: 0, meta: await pxSealMeta(pxSession.fk, { v: 1, kind: 'folder', n, m: '', s: 0, f: folder, t: Date.now(), sh: j.id, sk: pxB64(raw) }) });
    await refresh();
    toast('Shared folder made');
  } catch (e) { toast(e.message); }
}
async function openShared(it) {
  if (!it.meta.sk) { toast("This shared folder can't be opened here"); return; }
  const raw = pxUnB64(it.meta.sk);
  sf = { it, raw, key: await pxAesKey(raw), items: null, folder: '' };
  section = 'sf';
  render();
  await sfLoad();
}
async function sfLoad() {
  if (!sf) return;
  try {
    const j = await pxJson('GET', '/pub/f/' + sf.it.meta.sh);
    const out = [];
    for (const x of j.files || []) {
      if (!x.done) continue;
      const m = await pxOpenMeta(sf.key, x.meta || '');
      if (m) out.push({ id: x.id, size: x.size, chunks: x.chunks, at: x.at, mine: !!x.mine, meta: m });
    }
    sf.items = out;
  } catch (e) { sf.items = []; toast(e.message); }
  if (section === 'sf') render();
}
function sfMain() {
  const main = h('div', { class: 'main' });
  if (!sf) { section = 'files'; return main; }
  const here = (sf.items || []).filter((i) => (i.meta.f || '') === sf.folder).sort((a, b) => (a.meta.kind === 'folder') !== (b.meta.kind === 'folder') ? (a.meta.kind === 'folder' ? -1 : 1) : a.meta.n.localeCompare(b.meta.n));
  const crumbs = h('div', { class: 'crumbs' }, [h('button', { text: 'All files', onclick: () => { sf = null; section = 'files'; render(); } }), h('span', { text: '›' }), h('button', { text: sf.it.meta.n, onclick: () => { sf.folder = ''; render(); } })]);
  const up = h('input', { type: 'file', multiple: true, style: 'display:none' });
  up.addEventListener('change', () => { sfUpload([...up.files]); up.value = ''; });
  main.append(h('div', { class: 'top' }, [
    crumbs, h('span', { style: 'flex:1' }), up,
    h('button', { class: 'btn', text: 'Invite', onclick: sfInvite }),
    h('button', { class: 'btn', text: 'People', onclick: sfPeople }),
    h('button', { class: 'icon', title: 'New folder', html: ICONS.folderPlus, onclick: async () => {
      const n = await ask('New folder', '', 'Create'); if (!n) return;
      try { await pxJson('POST', '/pub/f/' + sf.it.meta.sh + '/files', { size: 0, chunks: 0, meta: await pxSealMeta(sf.key, { v: 1, kind: 'folder', n, m: '', s: 0, f: sf.folder, t: Date.now(), by: myName() }) }); await sfLoad(); } catch (e) { toast(e.message); }
    } }),
    h('button', { class: 'btn blue', html: ICONS.up.replace('<svg', '<svg width="16" height="16"') + 'Upload', onclick: () => up.click() }),
  ]));
  const body = h('div', { class: 'body' });
  main.append(body);
  if (sf.items === null) { body.append(h('div', { class: 'empty', html: '<span class="spin"></span>' })); return main; }
  if (!here.length) { body.append(h('div', { class: 'empty', html: folderSvg + '<div>Nothing here yet</div>' })); return main; }
  const r = h('div', { class: 'rows' }, h('div', { class: 'row head' }, [h('span'), h('span', { text: 'Name' }), h('span', { style: 'text-align:right', text: 'Size' }), h('span', { style: 'text-align:right', text: 'Added by' })]));
  for (const it of here) {
    const row = h('div', { class: 'row' }, [thumbFor(it), h('div', { class: 'nm', text: it.meta.n }), h('small', { text: it.meta.kind === 'folder' ? '' : size(it.meta.s) }), h('small', { text: it.meta.by || '' })]);
    row.addEventListener('click', () => { if (it.meta.kind === 'folder') { sf.folder = it.id; render(); } else sfDownload(it); });
    row.addEventListener('contextmenu', (e) => {
      e.preventDefault();
      menu(e.clientX, e.clientY, [
        it.meta.kind === 'folder' ? null : { t: 'Download', f: () => sfDownload(it) },
        { t: 'Delete', red: true, f: () => sfDelete(it) },
      ].filter(Boolean));
    });
    r.append(row);
  }
  body.append(r);
  return main;
}
async function sfUpload(files) {
  for (const file of files) {
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      const raw = pxRand(32), key = await pxAesKey(raw);
      const lay = pxLayout(bytes.length);
      const m = { v: 1, kind: 'file', n: file.name, m: file.type || guessType(file.name), s: bytes.length, f: sf.folder, t: Date.now(), k: pxB64(raw), by: myName() };
      const base = '/pub/f/' + sf.it.meta.sh + '/files';
      const j = await pxJson('POST', base, { size: lay.size, chunks: lay.chunks, meta: await pxSealMeta(sf.key, m) });
      toast('Uploading ' + file.name);
      for (let i = 0; i < lay.chunks; i++) {
        const piece = await pxSealPiece(key, bytes.subarray(i * PX_CHUNK, Math.min(bytes.length, (i + 1) * PX_CHUNK)));
        await pxJson('PUT', base + '/' + j.id + '/c/' + i, piece);
      }
      await pxJson('POST', base + '/' + j.id + '/done', {});
    } catch (e) { toast(e.message); }
  }
  await sfLoad();
}
async function sfDownload(it) {
  try {
    toast('Downloading ' + it.meta.n);
    const key = await pxAesKey(pxUnB64(it.meta.k));
    const parts = [];
    for (let i = 0; i < it.chunks; i++) parts.push(await pxOpenPiece(key, await pxBytes('GET', '/pub/f/' + sf.it.meta.sh + '/files/' + it.id + '/c/' + i)));
    const url = URL.createObjectURL(new Blob(parts, { type: it.meta.m || 'application/octet-stream' }));
    const a = h('a', { href: url, download: it.meta.n });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  } catch (e) { toast(e.message); }
}
async function sfDelete(it) {
  if (!(await confirmBox('Delete ' + it.meta.n + '?', 'Delete'))) return;
  const ids = new Set();
  const add = (x) => { if (ids.has(x.id)) return; ids.add(x.id); for (const c of sf.items.filter((y) => (y.meta.f || '') === x.id)) add(c); };
  add(it);
  for (const id of ids) { try { await pxJson('POST', '/pub/f/' + sf.it.meta.sh + '/files/' + id + '/delete', {}); } catch (e) { if (id === it.id) { toast(e.message); return; } } }
  await sfLoad();
}
async function sfInvite() {
  const exp = h('select', { class: 'sel2' }, [['1', 'For 1 day'], ['7', 'For 7 days'], ['30', 'For 30 days']].map(([v, t]) => h('option', { value: v, text: t, selected: v === '7' })));
  const max = h('select', { class: 'sel2' }, [['1', '1 person'], ['5', 'Up to 5 people'], ['20', 'Up to 20 people']].map(([v, t]) => h('option', { value: v, text: t })));
  const go = h('button', { class: 'btn blue', text: 'Make invite' });
  const bg = h('div', { class: 'sheetbg', onclick: (e) => { if (e.target === bg) bg.remove(); } }, h('div', { class: 'sheet' }, [
    h('h3', { text: 'Invite to ' + sf.it.meta.n }), max, exp,
    h('div', { class: 'row' }, [h('button', { class: 'btn', text: 'Cancel', onclick: () => bg.remove() }), go]),
  ]));
  go.onclick = async () => {
    go.disabled = true;
    try {
      const j = await pxJson('POST', '/cloud/shares/' + sf.it.meta.sh + '/invite', { expires: Date.now() + +exp.value * 86400000, max: +max.value });
      bg.remove();
      showLink('Invite link', 'https://cloud.peerx.win/f/' + j.id + '#k=' + pxB64u(sf.raw));
    } catch (e) { toast(e.message); go.disabled = false; }
  };
  document.body.append(bg);
}
async function sfPeople() {
  let j;
  try { j = await pxJson('GET', '/cloud/shares/' + sf.it.meta.sh + '/people'); } catch (e) { toast(e.message); return; }
  const list = h('div');
  const bg = h('div', { class: 'sheetbg', onclick: (e) => { if (e.target === bg) bg.remove(); } }, h('div', { class: 'sheet', style: 'min-width:min(440px,90vw)' }, [
    h('h3', { text: 'People' }), list, h('div', { class: 'row' }, h('button', { class: 'btn', text: 'Done', onclick: () => bg.remove() })),
  ]));
  const members = j.members || [], invites = (j.invites || []).filter((i) => i.expires > Date.now() && i.joined < i.max);
  if (!members.length && !invites.length) list.append(h('div', { class: 'muted', text: 'Nobody yet' }));
  members.forEach((m, i) => list.append(h('div', { class: 'lk' }, [
    h('div', { class: 't' }, [h('b', { text: 'Person ' + (i + 1) }), h('small', { text: 'Joined ' + when(m.at) })]),
    h('button', { class: 'btn red', text: 'Remove', onclick: async () => { try { await pxJson('POST', '/cloud/shares/' + sf.it.meta.sh + '/remove', { member: m.id }); bg.remove(); sfPeople(); } catch (e) { toast(e.message); } } }),
  ])));
  for (const v of invites) list.append(h('div', { class: 'lk' }, [
    h('div', { class: 't' }, [h('b', { text: 'Invite' }), h('small', { text: v.joined + ' of ' + v.max + ' joined · ends ' + when(v.expires) })]),
    h('button', { class: 'btn', text: 'Cancel', onclick: async () => { try { await pxJson('POST', '/cloud/shares/' + sf.it.meta.sh + '/uninvite', { invite: v.id }); bg.remove(); sfPeople(); } catch (e) { toast(e.message); } } }),
  ]));
  document.body.append(bg);
}
`;
