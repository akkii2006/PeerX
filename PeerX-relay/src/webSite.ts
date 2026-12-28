// peerx.win: the homepage, and the pages for "not found" and "something went
// wrong". Logo and buttons only. The same look is used by the Cloudflare
// Worker for "PeerX is down" (deploy/site-worker.js).

export const PEERX_LOGO = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAQAAAAEACAIAAADTED8xAAAABGdBTUEAALGPC/xhBQAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAA2mVYSWZNTQAqAAAACAAGARoABQAAAAEAAABWARsABQAAAAEAAABeASgAAwAAAAEAAgAAATEAAgAAAEQAAABmATsAAgAAAAYAAACqh2kABAAAAAEAAACwAAAAAAAAAGAAAAABAAAAYAAAAAFDYW52YSAoUmVuZGVyZXIpIGRvYz1EQUhGZFdzc24tSSB1c2VyPVVBRWs1cGZUZHNrIGJyYW5kPUJBRWs1a1UtR0ZVAEFraGlsAAADoAEAAwAAAAEAAQAAoAIABAAAAAEAAAEAoAMABAAAAAEAAAEAAAAAAHQXyJ8AAAAJcEhZcwAADsQAAA7EAZUrDhsAAASaaVRYdFhNTDpjb20uYWRvYmUueG1wAAAAAAA8eDp4bXBtZXRhIHhtbG5zOng9ImFkb2JlOm5zOm1ldGEvIiB4OnhtcHRrPSJYTVAgQ29yZSA2LjAuMCI+CiAgIDxyZGY6UkRGIHhtbG5zOnJkZj0iaHR0cDovL3d3dy53My5vcmcvMTk5OS8wMi8yMi1yZGYtc3ludGF4LW5zIyI+CiAgICAgIDxyZGY6RGVzY3JpcHRpb24gcmRmOmFib3V0PSIiCiAgICAgICAgICAgIHhtbG5zOnhtcD0iaHR0cDovL25zLmFkb2JlLmNvbS94YXAvMS4wLyIKICAgICAgICAgICAgeG1sbnM6dGlmZj0iaHR0cDovL25zLmFkb2JlLmNvbS90aWZmLzEuMC8iCiAgICAgICAgICAgIHhtbG5zOmV4aWY9Imh0dHA6Ly9ucy5hZG9iZS5jb20vZXhpZi8xLjAvIgogICAgICAgICAgICB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iPgogICAgICAgICA8eG1wOkNyZWF0b3JUb29sPkNhbnZhIChSZW5kZXJlcikgZG9jPURBSEZkV3Nzbi1JIHVzZXI9VUFFazVwZlRkc2sgYnJhbmQ9QkFFazVrVS1HRlU8L3htcDpDcmVhdG9yVG9vbD4KICAgICAgICAgPHRpZmY6UmVzb2x1dGlvblVuaXQ+MjwvdGlmZjpSZXNvbHV0aW9uVW5pdD4KICAgICAgICAgPHRpZmY6WFJlc29sdXRpb24+OTY8L3RpZmY6WFJlc29sdXRpb24+CiAgICAgICAgIDx0aWZmOllSZXNvbHV0aW9uPjk2PC90aWZmOllSZXNvbHV0aW9uPgogICAgICAgICA8ZXhpZjpQaXhlbFhEaW1lbnNpb24+NTYwPC9leGlmOlBpeGVsWERpbWVuc2lvbj4KICAgICAgICAgPGV4aWY6Q29sb3JTcGFjZT4xPC9leGlmOkNvbG9yU3BhY2U+CiAgICAgICAgIDxleGlmOlBpeGVsWURpbWVuc2lvbj41NjA8L2V4aWY6UGl4ZWxZRGltZW5zaW9uPgogICAgICAgICA8ZGM6Y3JlYXRvcj4KICAgICAgICAgICAgPHJkZjpTZXE+CiAgICAgICAgICAgICAgIDxyZGY6bGk+QWtoaWw8L3JkZjpsaT4KICAgICAgICAgICAgPC9yZGY6U2VxPgogICAgICAgICA8L2RjOmNyZWF0b3I+CiAgICAgICAgIDxkYzp0aXRsZT4KICAgICAgICAgICAgPHJkZjpBbHQ+CiAgICAgICAgICAgICAgIDxyZGY6bGkgeG1sOmxhbmc9IngtZGVmYXVsdCI+WW91ciBwYXJhZ3JhcGggdGV4dCAtIDE8L3JkZjpsaT4KICAgICAgICAgICAgPC9yZGY6QWx0PgogICAgICAgICA8L2RjOnRpdGxlPgogICAgICA8L3JkZjpEZXNjcmlwdGlvbj4KICAgPC9yZGY6UkRGPgo8L3g6eG1wbWV0YT4KDBl6KwAAGSVJREFUeAHtnWWwJLUahhd35+Lu7g5VaOFaOIu7u7uzOBQuhbu7uy/u7u7uF7lP3a7tDV8ymbTNzKHe82M33Z2kk6djnyTTr5/+REAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEREAEogSGiD4d/HDYYYcdeuihB18XD/39999//fXXn3/++ccffxRPrRR9icAII4ww5JBD8sXdQv/+++8d+/RDDTXUcMMN576d8vz6669+AVLb9F577bXyyivTgt1Mi4b/+/+/n3/++csvv/ziiy/efffdF1544b333iPgl6xo5orfOwTmnHPOE0880S3PEEMM8emnn2644Yaff/65e7+J8Kijjnr++edPNtlkeXOl9b/99tubbLLJt99+W/KNF1xwAR26iT/KNHDgwOOPP37xxRcfaaSRSpZPyXqJwDDDDHPuuef6rYVWxNjcdEnpe/6rV1111UrvPeecc/xMa7/DhLDnnntONNFElcqqxD1AYMwxx3zuuef8FrLllls2Wro11liDZbZ579FHH131pZ3pAFm5P/zww1133XWUUUapWmil7yqBBRdc8Pvvvzdt8euvv5577rkbKtc000zz8ccfmzfef//9NawsOtkBsgo8+eSTEGyIlLLtDIEddtjBNEcun3rqqTHGGKP2Aow44oh33XWXeR2CxwwzzBB5V6oQ7Gfxzjvv3HfffQg3/qPgHWKiShp++OGp/FhjjfWf//9FVoQIUjfffPMee+xxxhlnBDPUzd4ncOqppzKKrb766m5R55hjjgEDBmyxxRbuzerhvffeGzHSzQchmKXEyy+/7N4sGfZngMsvv7xkXv36oVGdZJJJ5ptvvq233vrKK6/0p628H6MdQgFV+kVK2HUCSHSvv/56/kGzAMv0/v3711i25Zdf/rfffjNvofulD9BtCuN3ABpumzTJj2G03XbbPf/886YC+eW2226bnJki9hyBJZdc8pdffsm/Zhb47LPPZpxxxlrKOvHEE7MeMfmzhK5zodVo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a7c1S/uEb8bOQJZhkfe2fYS0wzeu4mBXYwcI/vYjq7Kqw7AlF77G6Mki0xDDSQxtbDhByl3/x0Y57jglYa/FYd3MliL8T1oJtQZcdkm34Yd6WLiX81pJgcCihfx5SyvBPVgw9N+chUiDq37ULis68wpE/5SSmzic0Or7+uPygNxiYjZ3ySBl6sIlZUBwMi9NFYI5ZNPs5Bo4cKDJq09csnmU8yWZCpBx8aZiJYMbLdZElCooKDPtBFs3kUHZnYzKn19koIWxuQxJtNEKIlRwzhJ/6J1Q6qMmZyRjREfHSq9jFYe8i+zIhlJ+IYvlHCIyGz4pG2fj1CJTko/ZAsbarGiVAYi+2D+TmP3ZKBuK5lY6PjZmvqlp7jRgvjh6BTfbNr9r4kb9F4cZfVnVZI2MaqJvYcZkcKUbdLfW9EmWDRQs65kMYxQMURKfx6Kqp+5WRG8XAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQAREQARHoqwT+B5qULV36q8veAAAAAElFTkSuQmCC";
export const TESTFLIGHT = "https://testflight.apple.com/join/cjFNGEkf";

const style = `*{box-sizing:border-box}html,body{margin:0;min-height:100%;background:#fff;color:#000;font:16px -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif;-webkit-font-smoothing:antialiased}
@media (prefers-color-scheme:dark){html,body{background:#000;color:#fff}.tile{background:#1c1c1e!important}.tile:hover{background:#2c2c2e!important}}
main{min-height:100vh;min-height:100dvh;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:calc(env(safe-area-inset-top) + 32px) 20px calc(env(safe-area-inset-bottom) + 32px);gap:34px}
.logo{width:112px;height:112px;border-radius:26px;box-shadow:0 12px 40px rgba(0,0,0,.22)}
.grid{display:grid;grid-template-columns:repeat(4,128px);gap:14px}
.tile{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;height:118px;border-radius:22px;background:#f2f2f7;color:inherit;text-decoration:none;font-weight:600;font-size:15px;transition:transform .12s,background .15s}
.tile:hover{background:#e5e5ea}.tile:active{transform:scale(.96)}
.tile svg{width:34px;height:34px}
.row{display:flex;gap:12px;flex-wrap:wrap;justify-content:center}
.dl{display:inline-flex;align-items:center;gap:8px;height:48px;padding:0 22px;border-radius:24px;background:#0a84ff;color:#fff;text-decoration:none;font-weight:600}
.dl.dark{background:#000;color:#fff}
@media (prefers-color-scheme:dark){.dl.dark{background:#fff;color:#000}}
.dl svg{width:20px;height:20px}
h1{margin:0;font-size:28px;letter-spacing:-.4px}
@media (max-width:620px){.grid{grid-template-columns:repeat(2,1fr);width:100%;max-width:340px}.tile{height:104px}}`;

const icon = (d: string, col: string) => `<svg viewBox="0 0 24 24" fill="none" stroke="${col}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const I = {
  cloud: icon('<path d="M17.5 19a4.5 4.5 0 1 0-1.4-8.8A6 6 0 0 0 4.4 12.6 3.5 3.5 0 0 0 6.5 19z"/>', "#0a84ff"),
  mail: icon('<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/>', "#5e5ce6"),
  notes: icon('<path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16z"/>', "#ff9f0a"),
  cal: icon('<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>', "#ff375f"),
  pw: icon('<rect x="4" y="10" width="16" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/>', "#30d158"),
  status: icon('<path d="M3 12h4l3-8 4 16 3-8h4"/>', "#64d2ff"),
  android: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M17.6 9.48 19.44 6.3a.38.38 0 0 0-.66-.38l-1.86 3.22a11.5 11.5 0 0 0-9.84 0L5.22 5.92a.38.38 0 0 0-.66.38L6.4 9.48A10.8 10.8 0 0 0 1 18h22a10.8 10.8 0 0 0-5.4-8.52zM7 15.25a1.25 1.25 0 1 1 0-2.5 1.25 1.25 0 0 1 0 2.5zm10 0a1.25 1.25 0 1 1 0-2.5 1.25 1.25 0 0 1 0 2.5z"/></svg>',
  apple: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M16.4 12.6c0-2.6 2.1-3.8 2.2-3.9-1.2-1.8-3.1-2-3.7-2-1.6-.2-3.1.9-3.9.9-.8 0-2-.9-3.4-.9-1.7 0-3.3 1-4.2 2.6-1.8 3.1-.5 7.7 1.3 10.2.9 1.2 1.9 2.6 3.2 2.6 1.3-.1 1.8-.8 3.3-.8 1.6 0 2 .8 3.4.8 1.4 0 2.3-1.3 3.1-2.5 1-1.4 1.4-2.8 1.4-2.9 0 0-2.7-1-2.7-4.1zM13.9 4.9c.7-.9 1.2-2 1.1-3.2-1 0-2.3.7-3 1.6-.7.8-1.3 2-1.1 3.1 1.1.1 2.3-.6 3-1.5z"/></svg>',
};

const page = (title: string, body: string) => `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="referrer" content="no-referrer"><meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)"><title>${title}</title><link rel="icon" href="${PEERX_LOGO}"><style>${style}</style></head><body><main>${body}</main></body></html>`;

export const homePage = page("PeerX", `<img class="logo" src="${PEERX_LOGO}" alt="PeerX">
<div class="grid">
<a class="tile" href="/cloud">${I.cloud}Cloud</a>
<a class="tile" href="/mail">${I.mail}Mail</a>
<a class="tile" href="/notes">${I.notes}Notes</a>
<a class="tile" href="/calendar">${I.cal}Calendar</a>
<a class="tile" href="/passwords">${I.pw}Passwords</a>
<a class="tile" href="https://status.peerx.win/">${I.status}Status</a>
</div>
<div class="row"><a class="dl" href="/app/apk" download="PeerX.apk">${I.android}Android</a><a class="dl dark" href="${TESTFLIGHT}" rel="noopener">${I.apple}iPhone</a></div>`);

export const notFoundPage = page("Not found", `<img class="logo" src="${PEERX_LOGO}" alt="PeerX"><h1>Not found</h1><a class="dl" href="https://peerx.win/">Home</a>`);

export const errorPage = page("Something went wrong", `<img class="logo" src="${PEERX_LOGO}" alt="PeerX"><h1>Something went wrong</h1><a class="dl" href="">Try again</a>`);

export const downPage = page("PeerX is down", `<img class="logo" src="${PEERX_LOGO}" alt="PeerX"><h1>PeerX is down</h1><a class="dl" href="https://status.peerx.win/">Status</a>`);

export const SITE_CSP = "default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

/** The keeper of the one sign-in shared by PeerX's sites (opened hidden by
 *  them). Answers only them; keeps what they give it in this browser. */
export const VAULT_SITES = ["https://cloud.peerx.win", "https://mail.peerx.win", "https://notes.peerx.win", "https://calendar.peerx.win", "https://passwords.peerx.win"];
export function vaultPage(nonce: string, local: boolean): { html: string; csp: string } {
  const html = `<!doctype html><html><head><meta charset="utf-8"><title>PeerX</title></head><body><script nonce="${nonce}">
const OK = ${JSON.stringify(VAULT_SITES)};
const KEYS = ['session', 'links', 'shorts'];
function okOrigin(o) { return OK.includes(o) || ${local ? "o === location.origin" : "false"}; }
function db() { return new Promise((ok, no) => { const r = indexedDB.open('peerx-vault', 1); r.onupgradeneeded = () => r.result.createObjectStore('kv'); r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); }); }
const SECURE = location.protocol === 'https:' ? '; Secure' : '';
async function run(op, k, v) {
  if (!KEYS.includes(k)) return null;
  if (k === 'session' && op === 'put' && v) {
    if (v.short) {
      // Ends with the browser: a cookie that lives as long as it does.
      v.alive = Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => b.toString(16).padStart(2, '0')).join('');
      document.cookie = 'pxalive=' + v.alive + '; Path=/vault; SameSite=Strict' + SECURE;
    } else {
      try { if (navigator.storage && navigator.storage.persist) navigator.storage.persist(); } catch (x) {}
    }
  }
  if (k === 'session' && op === 'get') {
    const r = await raw('get', k);
    if (r && r.short && !document.cookie.split('; ').includes('pxalive=' + r.alive)) { await raw('del', k); return null; }
    return r;
  }
  return raw(op, k, v);
}
async function raw(op, k, v) {
  const d = await db();
  return new Promise((ok) => {
    const t = d.transaction('kv', op === 'get' ? 'readonly' : 'readwrite');
    const st = t.objectStore('kv');
    const q = op === 'get' ? st.get(k) : op === 'put' ? st.put(v, k) : st.delete(k);
    if (op === 'get') { q.onsuccess = () => ok(q.result === undefined ? null : q.result); q.onerror = () => ok(null); }
    else { t.oncomplete = () => ok(true); t.onerror = () => ok(false); }
  });
}
addEventListener('message', async (e) => {
  if (!okOrigin(e.origin) || e.source !== parent) return;
  const d = e.data || {};
  if (!d.id || !['get', 'put', 'del'].includes(d.op)) return;
  let r = null;
  try { r = await run(d.op, d.k, d.v); } catch (x) {}
  parent.postMessage({ id: d.id, r }, e.origin);
});
for (const o of OK) { try { parent.postMessage({ ready: true }, o); } catch (x) {} }
${local ? "try { parent.postMessage({ ready: true }, location.origin); } catch (x) {}" : ""}
</script></body></html>`;
  const csp = `default-src 'none'; script-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors ${VAULT_SITES.join(" ")}${local ? " 'self'" : ""}`;
  return { html, csp };
}
