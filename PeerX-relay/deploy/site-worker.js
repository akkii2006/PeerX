// Cloudflare Worker for the PeerX website.
//
// Routes (Cloudflare › Workers › this worker › Settings › Domains & Routes):
//   status.peerx.win/*   status page: works even when the Pi is off
//   peerx.win/*          \
//   cloud.peerx.win/*     } passed straight to the Pi; if the Pi doesn't
//   mail.peerx.win/*     /  answer, PeerX's own "down" page instead of an error
//
// Nothing is kept. It never looks inside what passes through.

const PI = "https://relay.peerx.win"; // the same Pi, through the tunnel

const LOGO = "data:image/png;base64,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";

const STYLE = `*{box-sizing:border-box}html,body{margin:0;min-height:100%;background:#fff;color:#000;font:16px -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif;-webkit-font-smoothing:antialiased}
@media (prefers-color-scheme:dark){html,body{background:#000;color:#fff}.box{background:#1c1c1e!important}}
main{min-height:100vh;min-height:100dvh;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:calc(env(safe-area-inset-top) + 32px) 20px calc(env(safe-area-inset-bottom) + 32px);gap:28px}
.logo{width:96px;height:96px;border-radius:22px;box-shadow:0 12px 40px rgba(0,0,0,.22)}
h1{margin:0;font-size:28px;letter-spacing:-.4px}
.box{width:100%;max-width:420px;background:#f2f2f7;border-radius:18px;padding:6px 18px}
.r{display:flex;justify-content:space-between;padding:14px 0;font-size:17px}
.r+.r{border-top:.5px solid rgba(128,128,128,.3)}
.ok{color:#30d158;font-weight:700}.down{color:#ff3b30;font-weight:700}
p{margin:0;max-width:420px;text-align:center;opacity:.7}
a.b{display:inline-flex;align-items:center;height:46px;padding:0 22px;border-radius:23px;background:#0a84ff;color:#fff;text-decoration:none;font-weight:600}`;

const page = (title, body, status = 200) => new Response(
  `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><title>${title}</title><link rel="icon" href="${LOGO}"><style>${STYLE}</style></head><body><main>${body}</main></body></html>`,
  { status, headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store", "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'", "x-frame-options": "DENY", "referrer-policy": "no-referrer" } },
);

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

async function status() {
  let s = null;
  try {
    const r = await fetch(PI + "/status", { cf: { cacheTtl: 0 }, signal: AbortSignal.timeout(6000) });
    if (r.ok) s = await r.json();
  } catch (_) {}
  const row = (name, up) => `<div class="r"><span>${name}</span><span class="${up ? "ok" : "down"}">${up ? "Running" : "Down"}</span></div>`;
  const body = `<img class="logo" src="${LOGO}" alt="PeerX"><h1>Status</h1><div class="box">${
    row("Chat", !!s?.chat) + row("Cloud", !!s?.cloud) + row("Mail", !!s?.mail) + row("Shield", !!s?.shield)
  }</div>${s?.notice ? `<p>${esc(s.notice)}</p>` : ""}`;
  return page("PeerX Status", body);
}

const down = () => page("PeerX is down", `<img class="logo" src="${LOGO}" alt="PeerX"><h1>PeerX is down</h1><a class="b" href="https://status.peerx.win/">Status</a>`, 503);
const broken = () => page("Something went wrong", `<img class="logo" src="${LOGO}" alt="PeerX"><h1>Something went wrong</h1><a class="b" href="">Try again</a>`, 502);

export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.hostname === "status.peerx.win") {
      if (url.pathname !== "/") return Response.redirect("https://status.peerx.win/", 302);
      return status();
    }
    const wantsPage = request.method === "GET" && (request.headers.get("accept") || "").includes("text/html");
    let r;
    try {
      r = await fetch(request);
    } catch (_) {
      return wantsPage ? down() : new Response("PeerX is down", { status: 503 });
    }
    // Cloudflare's own "can't reach the origin" errors (tunnel down): ours instead.
    if (wantsPage && (r.status === 530 || r.status === 502 || r.status === 503 || r.status === 504 || r.status === 521 || r.status === 522 || r.status === 523)) return down();
    if (wantsPage && r.status >= 500) return broken();
    return r;
  },
};
