// Which pages each public name (through Cloudflare) may serve.

/** The public names, each serving only its own pages (through Cloudflare). */
export function edgeAllows(host: string, url: string, upgrade = false): "ok" | "short" | "no" {
  const h = host.toLowerCase().replace(/:\d+$/, "");
  const path = url.split("?")[0];
  if (h === "public.peerx.win") return !upgrade && (path.startsWith("/s/") || path.startsWith("/cloud/l/")) ? "ok" : "no";
  // The web apps: their page and the sign-in plus encrypted channel only.
  const webApp = path === "/" || path === "/status" || path === "/web/start" || path.startsWith("/web/wait/") || path === "/web/x" || path.startsWith("/pdfjs/");
  if (h === "notes.peerx.win" || h === "calendar.peerx.win" || h === "passwords.peerx.win") return !upgrade && webApp ? "ok" : "no";
  if (h === "cloud.peerx.win") return !upgrade && (webApp || path.startsWith("/f/") || path.startsWith("/pub/f/") || path.startsWith("/mail/confirm/")) ? "ok" : "no";
  if (h === "mail.peerx.win") return !upgrade && webApp ? "ok" : "no";
  // Shield: the daily keys, swapping a pass, and lookups. Never issuing passes.
  if (h === "dns.peerx.win") return !upgrade && (path === "/shield/keys" || path === "/shield/redeem" || path === "/shield/level" || path === "/shield/q" || /^\/q\/[A-Za-z0-9_-]{20,40}$/.test(path)) ? "ok" : "no";
  if (h === "chat.peerx.win") return (upgrade ? path === "/pub/c/ws" : path.startsWith("/c/")) ? "ok" : "no";
  if (/^[a-z0-9]{5}\.peerx\.win$/.test(h) && h !== "relay.peerx.win") {
    if (upgrade) return "no";
    if (path === "/" || path === "") return "short";
    return path.startsWith("/pub/s/") ? "ok" : "no";
  }
  // The homepage: the page, the Android download, what's running.
  if (h === "peerx.win" || h === "www.peerx.win") return !upgrade && (path === "/" || path === "/app/apk" || path === "/app/latest" || path === "/status" || /^\/(cloud|mail|notes|calendar|passwords)\/?$/.test(path) || (path !== "/" && webApp)) ? "ok" : "no";
  return "ok"; // relay.peerx.win and anything else: the usual rules below
}
