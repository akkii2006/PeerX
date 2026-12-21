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
import { onOpen, onMessage, onClose, warmFcm, sendNotice, sendFcm, broadcastAll, initNews } from "./router";
import { createChatLinks } from "./chatlink";
import { chatPage } from "./chatWeb";
import { sendPage, shortPage } from "./cloudWeb";
import { dataDir } from "./identity";
import { edgeAllows } from "./edge";
import { refreshAlias, refreshNotice } from "./migration";
import { handlePeerz, flushPeerz, peerzEnabled } from "./peerz";
import { createCloud, cloudEnabled } from "./cloud";
import { handleAppUpdate } from "./app_update";
import { IncomingMessage } from "http";
import { startWire, wantsWire } from "./wire";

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

const cloud = cloudEnabled
  ? createCloud({
      extraStats: () => ({ ...chatLinks.stats(), notice: readMessage(NOTICE_FILE, 280, false) ?? "", desc: readMessage(DESC_FILE, 2000, true) ?? "" }),
      setChatLinksOff: chatLinks.setOff,
      setServerText: (notice: string, desc: string) => {
        fs.mkdirSync(MESSAGE_DIR, { recursive: true });
        fs.writeFileSync(NOTICE_FILE, notice.slice(0, 280));
        fs.writeFileSync(DESC_FILE, desc.slice(0, 2000));
      },
      broadcast: broadcastAll,
      root: process.env.CLOUD_ROOT ?? "/mnt/peerx-cloud",
      requireMount: process.env.CLOUD_REQUIRE_MOUNT !== "0",
      adminId: process.env.CLOUD_ADMIN_ID || undefined,
      ...(process.env.CLOUD_CAPACITY_MB ? { capacity: Number(process.env.CLOUD_CAPACITY_MB) * 1024 * 1024, reserve: 0 } : {}),
    })
  : null;

// ─── HTTP Request Handler ─────────────────────────────────────────────────────

server.on("request", (req, res) => {
  const url = req.url ?? "/";

  if (req.headers["cf-ray"]) {
    const allow = edgeAllows(String(req.headers.host ?? ""), url);
    if (allow === "no") { res.writeHead(404); res.end("not found"); return; }
    if (allow === "short") { sendPage(res, shortPage); return; }
  }
  if (url.startsWith("/c/") && req.method === "GET") { sendPage(res, chatPage, "'self'"); return; }

  // Through Cloudflare (which unlocks TLS) only what is public anyway: shared
  // Cloud links and their page, health, app downloads. PeerZ and Cloud
  // accounts go through the private address.
  if (req.headers["cf-ray"] && (url.startsWith("/pz/") || (url.startsWith("/cloud/") && !url.startsWith("/cloud/l/")))) {
    res.writeHead(403, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "Use the private address" }));
    return;
  }
  if (handlePeerz(req, res)) return;
  if (handleAppUpdate(req, res)) return;
  if (cloud?.handle(req, res)) return;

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
  res.writeHead(404);
  res.end("not found");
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
  chatLinks.close();
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3_000).unref();
}
