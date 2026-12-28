// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Entry Point (ws package)
// ─────────────────────────────────────────────────────────────────────────────

import http from "http";
import https from "https";
import fs from "fs";
import path from "path";
import { WebSocketServer, WebSocket } from "ws";
import { purgeExpiredQueue, purgeDeliveredIds } from "./presence";
import { purgeStaleEntries } from "./rateLimit";
import { flushNow } from "./persist";
import { ConnectedPeer } from "./types";
import { onOpen, onMessage, onClose, warmFcm, sendNotice, sendFcm, broadcastAll, initNews, pushAppUpdate } from "./router";
import { createChatLinks } from "./chatlink";
import { chatPage } from "./chatWeb";
import { sendPage, shortPage } from "./cloudWeb";
import { dataDir } from "./identity";
import { edgeAllows } from "./edge";
import { refreshAlias, refreshNotice } from "./migration";
import { handlePeerz, flushPeerz, peerzEnabled } from "./peerz";
import { createCloud, cloudEnabled } from "./cloud";
import { createMail } from "./mail";
import { randomBytes } from "crypto";
import { handleAppUpdate } from "./app_update";
import { IncomingMessage } from "http";
import { startWire, wantsWire } from "./wire";
import { createWeb, Inner } from "./web";
import { createRecords } from "./records";
import { createDrop } from "./drop";
import { createShield } from "./shield";
import { createVpn } from "./vpn";
import { serverId, signText } from "./identity";
import { webPageHtml } from "./webCore";
import { cloudCss, cloudScript } from "./webCloud";
import { cloudAppsCss, cloudAppsScript } from "./webCloudApps";
import { homePage, notFoundPage, SITE_CSP, vaultPage } from "./webSite";
import { shareCss, shareScript } from "./webShare";
import { mailCss, mailScript } from "./webMail";
import { Readable, Writable } from "stream";

// ─── Config ───────────────────────────────────────────────────────────────────

const PORT         = parseInt(process.env.PORT ?? "9001", 10);
const USE_TLS      = process.env.USE_TLS === "true";
const TLS_CERT     = process.env.TLS_CERT_PATH ?? "./certs/cert.pem";
const TLS_KEY      = process.env.TLS_KEY_PATH  ?? "./certs/key.pem";

const CLEANUP_INTERVAL_MS   = 5 * 60 * 1000; // 5 minutes
const HEARTBEAT_INTERVAL_MS = 5_000; // 5 seconds
// A phone behind a mobile link or tunnel can stall for several seconds without
// being gone, and a reconnect costs far more than waiting. Only drop a socket
// after a ping has gone unanswered this long...
const SILENCE_LIMIT_MS      = 10_000;
// ...plus extra time in proportion to what was already queued to it ahead of
// that ping. While a big file is being sent over a slow link, the ping waits
// behind the data, so its reply can't come back until the data has drained.
// This assumes the link manages at least ~50 KB/s, capped at 5 extra minutes.
const MIN_DRAIN_BYTES_PER_MS = 50;
const MAX_EXTRA_WAIT_MS      = 5 * 60_000;

// ─── Notice and description ───────────────────────────────────────────────────
// Two optional messages for all users, kept in text files so they can be set
// or removed from the Pi's terminal without restarting anything (see the
// `peerx` command):
//   notice.txt  a short banner on the Chats page, e.g. "Upgrade tonight"
//   desc.txt    a longer description shown in Settings

const MESSAGE_DIR = path.dirname(process.env.STATE_FILE ?? "./data/state.json");
const NOTICE_FILE = process.env.NOTICE_FILE ?? path.join(MESSAGE_DIR, "notice.txt");
const DESC_FILE   = process.env.DESC_FILE   ?? path.join(MESSAGE_DIR, "desc.txt");

function readMessage(file: string, maxLength: number, keepNewlines: boolean): string | null {
  try {
    let text = fs.readFileSync(file, "utf8").replace(/\r\n?/g, "\n");
    // Strip control characters; line breaks survive only where allowed.
    text = keepNewlines
      ? text.replace(/[\u0000-\u0009\u000B-\u001F]+/g, " ")
      : text.replace(/[\u0000-\u001F]+/g, " ");
    text = text.trim().slice(0, maxLength);
    return text.length > 0 ? text : null;
  } catch {
    return null;
  }
}

// ─── HTTP Server ──────────────────────────────────────────────────────────────

function createHttpServer() {
  if (USE_TLS) {
    return https.createServer({
      cert: fs.readFileSync(TLS_CERT),
      key:  fs.readFileSync(TLS_KEY),
    });
  }
  return http.createServer();
}

const server = createHttpServer();
initNews();

// Cloud Storage lives on its own drive. Unless told otherwise it works only
// when that drive is really mounted, so files never land on the SD card.
// Chat links: browsers chatting with a PeerX person through a link.
const chatLinks = createChatLinks({
  file: process.env.CHATLINK_FILE ?? path.join(dataDir, "chatlinks.json"),
  push: (topic, l) => {
    void sendFcm({
      token: `topic:${topic}`,
      notification: { title: "PeerX", body: "New web chat message" },
      data: { msgType: "clink", l },
      apns: { headers: { "apns-priority": "10", "apns-push-type": "alert" }, payload: { aps: { sound: "default" } } },
      android: { priority: "high", ttl: "86400s", notification: { channel_id: "messages" } },
    });
  },
});

// Made just below; Cloud asks it for counts and tells it when an account goes.
let mail: ReturnType<typeof createMail> | null = null;
let vpn: ReturnType<typeof createVpn> | null = null;

const cloud = cloudEnabled
  ? createCloud({
      extraStats: () => ({ ...chatLinks.stats(), ...(mail?.ipStatus() ?? {}), notice: readMessage(NOTICE_FILE, 280, false) ?? "", desc: readMessage(DESC_FILE, 2000, true) ?? "" }),
      setChatLinksOff: chatLinks.setOff,
      setServerText: (notice: string, desc: string) => {
        fs.mkdirSync(MESSAGE_DIR, { recursive: true });
        fs.writeFileSync(NOTICE_FILE, notice.slice(0, 280));
        fs.writeFileSync(DESC_FILE, desc.slice(0, 2000));
      },
      broadcast: broadcastAll,
      pushUpdate: pushAppUpdate,
      mailStats: (id: string) => mail?.stats(id) ?? {},
      vpnOf: (id: string) => vpn?.vpnOf(id) ?? {},
      onAccountGone: (id: string) => { mail?.accountGone(id); web?.accountGone(id); records?.accountGone(id); },
      root: process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud",
      requireMount: process.env.CLOUD_REQUIRE_MOUNT !== "0",
      adminId: process.env.CLOUD_ADMIN_ID || undefined,
      ...(process.env.CLOUD_CAPACITY_MB ? { capacity: Number(process.env.CLOUD_CAPACITY_MB) * 1024 * 1024, reserve: 0 } : {}),
    })
  : null;

// ─── PeerX Mail ───────────────────────────────────────────────────────────────
//
// Lives on the Cloud drive, next to Cloud. The secret the Cloudflare Worker
// sends is made here once (mail/in.secret); the signing key is the DKIM key
// published as px1._domainkey.

const CLOUD_ROOT = process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud";
const MAIL_ROOT = path.join(CLOUD_ROOT, "mail");
function mailSecret(): string | undefined {
  if (!cloud?.online()) return undefined;
  const f = path.join(MAIL_ROOT, "in.secret");
  try {
    return fs.readFileSync(f, "utf8").trim();
  } catch {
    fs.mkdirSync(MAIL_ROOT, { recursive: true, mode: 0o700 });
    const s = randomBytes(24).toString("base64url");
    fs.writeFileSync(f, s, { mode: 0o600 });
    return s;
  }
}
function readDkim(): string | undefined {
  try { return fs.readFileSync(process.env.MAIL_DKIM_KEY ?? "/var/lib/peerx-relay/mail/dkim.pem", "utf8"); } catch { return undefined; }
}
mail = cloud && (process.env.MAIL ?? "on").toLowerCase() !== "off"
  ? createMail({
      root: MAIL_ROOT,
      who: (req: IncomingMessage) => cloud.who(req),
      isAdmin: (id: string) => cloud.isAdmin(id),
      accountOk: (id: string) => cloud.mailOk(id),
      online: () => cloud.online(),
      get inSecret() { return mailSecret(); },
      dkimKey: readDkim(),
      dkimSelector: "px1",
      confirmBase: "https://cloud.peerx.win",
      dnsToken: process.env.CF_DNS_TOKEN || undefined,
      // Tests: outgoing mail into a folder instead of the internet, no IP check.
      ...(process.env.MAIL_TEST_SINK ? {
        deliver: async (from: string, to: string[], raw: Buffer) => {
          fs.mkdirSync(process.env.MAIL_TEST_SINK!, { recursive: true });
          fs.writeFileSync(path.join(process.env.MAIL_TEST_SINK!, `${Date.now()}-${randomBytes(4).toString("hex")}.json`), JSON.stringify({ from, to, raw: raw.toString("utf8") }));
          return { ok: true as const };
        },
        publicIp: async () => null,
      } : {}),
      // Each Mail account's own channel: never the phone's PeerX push token.
      push: (topic: string, data: Record<string, string>, alert: boolean) => void sendFcm(alert
        ? {
            topic, data,
            android: { priority: "high", ttl: "86400s" },
            apns: { headers: { "apns-priority": "10", "apns-push-type": "alert" }, payload: { aps: { alert: { title: "PeerX Mail", body: "New mail" }, "mutable-content": 1, sound: "default" } } },
          }
        : {
            topic, data,
            android: { priority: "high", ttl: "86400s" },
            apns: { headers: { "apns-priority": "5", "apns-push-type": "background" }, payload: { aps: { "content-available": 1 } } },
          }),
    } as any)
  : null;
// Made now, so it can be copied into the Cloudflare Worker before any mail comes.
if (mail) { try { mailSecret(); } catch {} }

// ─── PeerX Shield (private DNS that blocks ads, trackers, scams) ─────────────

const shield = cloud && (process.env.SHIELD ?? "on").toLowerCase() !== "off"
  ? createShield({
      root: process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud",
      who: (req: IncomingMessage) => cloud.who(req),
      isAdmin: (id: string) => cloud.isAdmin(id),
      allowed: (id: string) => cloud.shieldOk(id),
      signText,
      ...(process.env.SHIELD_TEST_LISTS ? {
        lists: async () => process.env.SHIELD_TEST_LISTS!.split(","),
        upstream: async (q: Buffer) => { const r = Buffer.from(q); r[2] |= 0x80; r[3] = 0x80; return r; },
      } : {}),
    })
  : null;

// ─── PeerX VPN (the list of locations, and tickets for them) ─────────────────

vpn = cloud && (process.env.VPN ?? "on").toLowerCase() !== "off"
  ? createVpn({
      root: process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud",
      who: (req: IncomingMessage) => cloud.who(req),
      isAdmin: (id: string) => cloud.isAdmin(id),
      exists: (id: string) => cloud.exists(id),
      shieldOk: (id: string) => cloud.shieldOk(id) && (shield?.isOn() ?? false),
      shieldAllow: () => shield?.allowList() ?? [],
      signText,
      serverKey: serverId,
    })
  : null;

// ─── Moving the authenticator to a new phone (in memory, minutes) ───────────

const drop = createDrop();

// ─── Cloud records (notes, calendar, passwords, authenticator) ──────────────

const records = cloud
  ? createRecords({
      root: process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud",
      who: (req: IncomingMessage) => cloud.who(req),
      online: () => cloud.online(),
      charge: (id: string, delta: number) => cloud.charge(id, delta),
    })
  : null;

// ─── PeerX Cloud and Mail on a computer ──────────────────────────────────────

/** Runs a Cloud or Mail request here, as if it came in (for /web/x). */
const inner: Inner = (method, p, headers, body) => new Promise((resolve) => {
  const req = Readable.from(body.length ? [body] : []) as any;
  req.method = method;
  req.url = p;
  req.headers = { ...headers, "content-length": String(body.length) };
  req.socket = { remoteAddress: "web" };
  const chunks: Buffer[] = [];
  let status = 200, type = "application/json", done = false;
  const res = new Writable({ write(c, _e, cb) { chunks.push(Buffer.from(c)); cb(); } }) as any;
  res.headersSent = false;
  res.statusCode = 200;
  res.writeHead = (s: number, h?: Record<string, unknown>) => {
    status = s;
    const ct = h && (h["Content-Type"] ?? h["content-type"]);
    if (ct) type = String(ct);
    res.headersSent = true;
    return res;
  };
  res.setHeader = (k: string, v: unknown) => { if (k.toLowerCase() === "content-type") type = String(v); };
  const finish = (r: { status: number; type: string; body: Buffer }) => { if (!done) { done = true; resolve(r); } };
  res.on("finish", () => finish({ status, type, body: Buffer.concat(chunks) }));
  const timer = setTimeout(() => finish({ status: 504, type: "application/json", body: Buffer.from('{"error":"Took too long"}') }), 120_000);
  res.on("finish", () => clearTimeout(timer));
  if (!(records?.handle(req, res)) && !(cloud?.handle(req, res)) && !(mail?.handle(req, res))) { clearTimeout(timer); finish({ status: 404, type: "application/json", body: Buffer.from('{"error":"Not found"}') }); }
});

const web = cloud
  ? createWeb({
      root: process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud",
      who: (req: IncomingMessage) => cloud.who(req),
      tokenFor: (id: string) => cloud.tokenFor(id),
      inner,
    })
  : null;

/** The two web apps. Each gets its own nonce so only its own script runs. */
function sendWebApp(res: http.ServerResponse, which: "cloud" | "mail", local: boolean) {
  const nonce = randomBytes(18).toString("base64");
  const vault = "";
  const { html, csp } = which === "cloud"
    ? webPageHtml("PeerX Cloud", cloudCss + cloudAppsCss + shareCss, cloudAppsScript + shareScript + cloudScript, nonce, "blob: data:", vault)
    : webPageHtml("PeerX Mail", mailCss, mailScript, nonce, "blob: data: https:", vault);
  res.writeHead(200, {
    "Content-Type": "text/html; charset=utf-8",
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Cross-Origin-Opener-Policy": "same-origin",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
    "Content-Security-Policy": csp,
  });
  res.end(html);
}
const SITE_HOSTS = new Set(["peerx.win", "www.peerx.win", "cloud.peerx.win", "mail.peerx.win", "status.peerx.win", "notes.peerx.win", "calendar.peerx.win", "passwords.peerx.win"]);
const hostOf = (req: IncomingMessage) => String(req.headers.host ?? "").toLowerCase().replace(/:\d+$/, "");
/** A page of the website (home, not found), with its own strict rules. */
function sendSite(res: http.ServerResponse, status: number, html: string) {
  res.writeHead(status, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": status === 200 ? "public, max-age=300" : "no-store", "Referrer-Policy": "no-referrer", "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY", "Content-Security-Policy": SITE_CSP });
  res.end(html);
}
/** Not found: the site's own page for a browser, plain otherwise. */
function notFound(req: IncomingMessage, res: http.ServerResponse) {
  if (req.method === "GET" && SITE_HOSTS.has(hostOf(req)) && String(req.headers.accept ?? "").includes("text/html")) return sendSite(res, 404, notFoundPage);
  res.writeHead(404);
  res.end("not found");
}

function webAppFor(req: IncomingMessage): "cloud" | "mail" | null {
  const q = (req.url ?? "").split("?")[1] ?? "";
  if (!req.headers["cf-ray"] && /(^|&)app=cloud(&|$)/.test(q)) return "cloud";
  if (!req.headers["cf-ray"] && /(^|&)app=mail(&|$)/.test(q)) return "mail";
  return null;
}
/** The web apps all live on peerx.win (one site: one sign-in in a browser). */
const APP_PATHS: Record<string, "cloud" | "mail"> = { "/cloud": "cloud", "/notes": "cloud", "/calendar": "cloud", "/passwords": "cloud", "/mail": "mail" };
/** Their old names send you there. */
const OLD_APP_HOSTS: Record<string, string> = { "cloud.peerx.win": "/cloud", "mail.peerx.win": "/mail", "notes.peerx.win": "/notes", "calendar.peerx.win": "/calendar", "passwords.peerx.win": "/passwords" };

// ─── HTTP Request Handler ─────────────────────────────────────────────────────

server.on("request", (req, res) => {
  const url = req.url ?? "/";

  if (req.headers["cf-ray"]) {
    const allow = edgeAllows(String(req.headers.host ?? ""), url);
    if (allow === "no") { req.resume(); notFound(req, res); return; }
    if (allow === "short") { sendPage(res, shortPage); return; }
  }
  if (url.startsWith("/c/") && req.method === "GET") { sendPage(res, chatPage, "'self'"); return; }
  if ((url === "/" || url.startsWith("/?")) && req.method === "GET") {
    const host = hostOf(req);
    if (host === "www.peerx.win") { res.writeHead(301, { Location: "https://peerx.win/" }); res.end(); return; }
    if (host === "peerx.win" || (!req.headers["cf-ray"] && /[?&]app=home(&|$)/.test(url))) { sendSite(res, 200, homePage); return; }
    if (OLD_APP_HOSTS[host]) { res.writeHead(301, { Location: "https://peerx.win" + OLD_APP_HOSTS[host], "Cache-Control": "no-store" }); res.end(); return; }
    const which = webAppFor(req);
    if (which && web) { sendWebApp(res, which, !req.headers["cf-ray"]); return; }
  }
  {
    const p = url.split("?")[0].replace(/\/$/, "");
    const host = hostOf(req);
    if (APP_PATHS[p] && req.method === "GET" && web && (host === "peerx.win" || !req.headers["cf-ray"])) { sendWebApp(res, APP_PATHS[p], !req.headers["cf-ray"]); return; }
  }
  // The PDF drawer for the web apps (served from here: nothing from outside).
  if ((url === "/pdfjs/pdf.min.mjs" || url === "/pdfjs/pdf.worker.min.mjs") && req.method === "GET") {
    try {
      const f = require.resolve("pdfjs-dist/legacy/build/" + url.slice(7));
      res.writeHead(200, { "Content-Type": "text/javascript; charset=utf-8", "Cache-Control": "public, max-age=86400", "X-Content-Type-Options": "nosniff" });
      fs.createReadStream(f).pipe(res);
    } catch { res.writeHead(404); res.end(); }
    return;
  }
  if ((url === "/vault" || url.startsWith("/vault?")) && req.method === "GET" && web) {
    const local = !req.headers["cf-ray"];
    if (!local && hostOf(req) !== "peerx.win") { notFound(req, res); return; }
    const nonce = randomBytes(18).toString("base64");
    const { html, csp } = vaultPage(nonce, local);
    res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer", "X-Content-Type-Options": "nosniff", "Content-Security-Policy": csp });
    res.end(html);
    return;
  }
  if (web?.handle(req, res)) return;
  if (shield?.handle(req, res)) return;
  if (vpn?.handle(req, res)) return;

  // Through Cloudflare (which unlocks TLS) only what is public anyway: shared
  // Cloud links and their page, health, app downloads. PeerZ and Cloud
  // accounts go through the private address.
  if (req.headers["cf-ray"] && (url.startsWith("/pz/") || (url.startsWith("/cloud/") && !url.startsWith("/cloud/l/")) || (url.startsWith("/mail/") && !url.startsWith("/mail/in") && !url.startsWith("/mail/confirm/")))) {
    res.writeHead(403, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "Use the private address" }));
    return;
  }
  if (handlePeerz(req, res)) return;
  if (handleAppUpdate(req, res)) return;
  if (drop.handle(req, res)) return;
  if (records?.handle(req, res)) return;
  if (cloud?.handle(req, res)) return;
  if (mail?.handle(req, res)) return;

  // GET /status: what's running, in a word each (for the web pages and
  // status.peerx.win). Nothing about anyone.
  if (url === "/status" && req.method === "GET") {
    res.writeHead(200, { "Content-Type": "application/json", "Cache-Control": "no-store", "Access-Control-Allow-Origin": "*" });
    res.end(JSON.stringify({
      chat: true,
      cloud: !!cloud?.online(),
      mail: !!mail && !!cloud?.online(),
      shield: !!shield,
      notice: readMessage(NOTICE_FILE, 280, false) ?? "",
      ts: Date.now(),
    }));
    return;
  }

  // GET /health
  if (url === "/health" && req.method === "GET") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({
      ok:       true,
      ts:       Date.now(),
      uptime:   Math.round(process.uptime()),
      location: process.env.SERVER_LOCATION ?? null,
      notice:   readMessage(NOTICE_FILE, 280, false),
      desc:     readMessage(DESC_FILE, 2000, true),
      pz:       peerzEnabled,
    }));
    return;
  }

  // 404
  notFound(req, res);
});

// ─── WebSocket Server ─────────────────────────────────────────────────────────

// Refuse oversized frames before they are buffered (the largest legitimate
// message is one ~350 KB piece of an attachment).
export const wss = new WebSocketServer({ server, maxPayload: 2 * 1024 * 1024 });

wss.on("connection", (ws: WebSocket, req: IncomingMessage) => {
  if (req.headers["cf-ray"] && edgeAllows(String(req.headers.host ?? ""), req.url ?? "/", true) === "no") {
    ws.close(4404, "not here");
    return;
  }
  if ((req.url ?? "").split("?")[0] === "/pub/c/ws") {
    ws.on("error", () => {});
    chatLinks.connect(ws, req);
    return;
  }
  const clientE = wantsWire(req);
  const wire = clientE ? startWire(ws, clientE) : null;
  (ws as any).peerData = {
    deviceId:     "",
    connectedAt:  Date.now(),
    messageCount: 0,
    windowStart:  Date.now(),
    wire:         !!wire,
    viaEdge:      !!req.headers["cf-ray"],
  } as ConnectedPeer;

  onOpen(ws);

  ws.on("message", (data: Buffer, isBinary: boolean) => {
    // Any traffic from the client proves it is alive, even if a pong is late.
    const p = (ws as any).peerData;
    if (p) p.pingSentAt = undefined;
    if (wire) {
      // Encrypted wire: every frame must open, in order, or the link ends.
      const plain = isBinary ? wire.open(data) : null;
      if (!plain) {
        ws.close(4400, "bad frame");
        return;
      }
      onMessage(ws, plain);
      return;
    }
    onMessage(ws, data);
  });

  ws.on("close", (code: number) => {
    onClose(ws, code);
  });

  // A broken connection is just dropped; nothing is recorded.
  ws.on("error", () => {});

  ws.on("pong", () => {
    (ws as any).peerData.pingSentAt = undefined;
  });
});

// ─── Heartbeat ────────────────────────────────────────────────────────────────

const heartbeat = setInterval(() => {
  const now = Date.now();
  wss.clients.forEach((ws) => {
    const peer = (ws as any).peerData as ConnectedPeer;
    if (!peer) return;

    // A ping is already out: give it the time its place in the queue needs.
    if (peer.pingSentAt !== undefined) {
      const extra = Math.min((peer.pingBacklog ?? 0) / MIN_DRAIN_BYTES_PER_MS, MAX_EXTRA_WAIT_MS);
      if (now - peer.pingSentAt > SILENCE_LIMIT_MS + extra) {
        ws.terminate();
      }
      return;
    }

    peer.pingSentAt  = now;
    peer.pingBacklog = ws.bufferedAmount;
    ws.ping();
  });
}, HEARTBEAT_INTERVAL_MS);

wss.on("close", () => clearInterval(heartbeat));

// A move notice saved by `migrate` goes out to everyone connected, within seconds.
refreshNotice();
refreshAlias();
setInterval(() => {
  const a = refreshAlias();
  if (!refreshNotice() && !a) return;
  wss.clients.forEach((ws) => {
    const peer = (ws as any).peerData as ConnectedPeer | undefined;
    if (peer?.authed && ws.readyState === ws.OPEN) sendNotice(ws);
  });
}, 10_000).unref();

// ─── Listen ───────────────────────────────────────────────────────────────────

server.listen(PORT, () => {
  void warmFcm();
  setInterval(() => void warmFcm(), 45 * 60 * 1000).unref();
});

// ─── Periodic Cleanup ─────────────────────────────────────────────────────────

setInterval(() => {
  purgeExpiredQueue();
  purgeStaleEntries();
  purgeDeliveredIds();
}, CLEANUP_INTERVAL_MS);

// ─── Graceful Shutdown ────────────────────────────────────────────────────────

process.on("SIGINT",  () => shutdown("SIGINT"));
process.on("SIGTERM", () => shutdown("SIGTERM"));

function shutdown(_signal: string): void {
  clearInterval(heartbeat);
  flushNow();
  flushPeerz();
  cloud?.close();
  vpn?.close();
  mail?.close();
  chatLinks.close();
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3_000).unref();
}
