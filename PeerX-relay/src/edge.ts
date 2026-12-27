// Which pages each public name (through Cloudflare) may serve.

/** The public names, each serving only its own pages (through Cloudflare). */
export function edgeAllows(host: string, url: string, upgrade = false): "ok" | "short" | "no" {
  const h = host.toLowerCase().replace(/:\d+$/, "");
  const path = url.split("?")[0];
  if (h === "public.peerx.win") return !upgrade && (path.startsWith("/s/") || path.startsWith("/cloud/l/")) ? "ok" : "no";
  // The web apps: their page and the sign-in plus encrypted channel only.
  const webApp = path === "/" || path === "/web/start" || path.startsWith("/web/wait/") || path === "/web/x";
  if (h === "cloud.peerx.win") return !upgrade && (webApp || path.startsWith("/f/") || path.startsWith("/pub/f/") || path.startsWith("/mail/confirm/")) ? "ok" : "no";
  if (h === "mail.peerx.win") return !upgrade && webApp ? "ok" : "no";
  if (h === "chat.peerx.win") return (upgrade ? path === "/pub/c/ws" : path.startsWith("/c/")) ? "ok" : "no";
  if (/^[a-z0-9]{5}\.peerx\.win$/.test(h) && h !== "relay.peerx.win") {
    if (upgrade) return "no";
    if (path === "/" || path === "") return "short";
    return path.startsWith("/pub/s/") ? "ok" : "no";
  }
  return "ok"; // relay.peerx.win and anything else: the usual rules below
}
