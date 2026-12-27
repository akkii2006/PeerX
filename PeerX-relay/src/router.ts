// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Message Router
// ─────────────────────────────────────────────────────────────────────────────

import { PushLimiter } from "./pushLimit";
import { WebSocket } from "ws";
import { sendCallPush } from "./apns";
import { addScheduled, removeScheduled, takeDue } from "./scheduled";
import { mapToken } from "./maps";
import {
  Envelope,
  ErrorCode,
  ErrorEnvelope,
  ConnectedPeer,
  QueuedMessage,
} from "./types";
import {
  androidPushTokens,
  getSocket,
  enqueue,
  drainQueue,
  broadcastPresence,
  setHidden,
  registerPeer,
  unregisterPeer,
  subscribeToPresence,
  unsubscribeAll,
  isOnline,
  registerPushToken,
  isInflight,
  registerVoipToken,
  getVoipToken,
  removeVoipToken,
  getPushToken,
  getPushPlatform,
  trackInflight,
  confirmReceipt,
  requeueInflight,
  registerPublicKey,
  getPublicKey,
  markDelivered,
  sendKeySync,
  allDeviceIds,
} from "./presence";
import { checkRateLimit, checkByteBudget, checkPayloadSize, clearDevice, checkLiveRate } from "./rateLimit";
import { newNonce, serverPublicKeyB64, verifyProof } from "./auth";
import { serverId } from "./identity";
import { currentAlias, currentNotice } from "./migration";
import { isPeerzUser, peerzEnabled, peerzToken } from "./peerz";

// ─── FCM V1 API ───────────────────────────────────────────────────────────────

let _fcmAccessToken: string | null = null;
let _fcmTokenExpiry: number        = 0;

async function getFcmAccessToken(): Promise<string | null> {
  const now = Date.now();
  if (_fcmAccessToken && now < _fcmTokenExpiry - 60_000) {
    return _fcmAccessToken;
  }

  const clientEmail = process.env.FCM_CLIENT_EMAIL;
  const privateKey  = process.env.FCM_PRIVATE_KEY?.replace(/\\n/g, "\n");

  if (!clientEmail || !privateKey) {
    return null;
  }

  try {
    const now_s   = Math.floor(Date.now() / 1000);
    const payload = {
      iss:   clientEmail,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud:   "https://oauth2.googleapis.com/token",
      iat:   now_s,
      exp:   now_s + 3600,
    };

    const header = { alg: "RS256", typ: "JWT" };

    const base64url = (obj: object) =>
      Buffer.from(JSON.stringify(obj))
        .toString("base64")
        .replace(/=/g, "")
        .replace(/\+/g, "-")
        .replace(/\//g, "_");

    const signingInput = `${base64url(header)}.${base64url(payload)}`;

    const { createSign } = await import("crypto");
    const signer = createSign("RSA-SHA256");
    signer.update(signingInput);
    const signature = signer
      .sign(privateKey, "base64")
      .replace(/=/g, "")
      .replace(/\+/g, "-")
      .replace(/\//g, "_");

    const jwt = `${signingInput}.${signature}`;

    const res = await fetch("https://oauth2.googleapis.com/token", {
      method:  "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion:  jwt,
      }),
    });

    const data = await res.json() as any;

    if (!res.ok || !data.access_token) {
      return null;
    }

    _fcmAccessToken = data.access_token;
    _fcmTokenExpiry = Date.now() + (data.expires_in ?? 3600) * 1000;
    return _fcmAccessToken;

  } catch (err) {
    return null;
  }
}

export async function sendFcm(message: object): Promise<void> {
  const m = message as { token?: string; topic?: string };
  if (m.token?.startsWith("topic:")) {
    m.topic = m.token.slice(6);
    delete m.token;
  }
  const projectId = process.env.FCM_PROJECT_ID;
  if (!projectId) {
    return;
  }

  const accessToken = await getFcmAccessToken();
  if (!accessToken) return;

  const url = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;

  try {
    const res = await fetch(url, {
      method:  "POST",
      headers: {
        "Content-Type":  "application/json",
        "Authorization": `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ message }),
    });

    const json = await res.json() as any;

    if (!res.ok) {
      if (res.status === 401) _fcmAccessToken = null;
    } else {
    }
  } catch (err) {
  }
}

// Pre-fetches the OAuth token so the first push doesn't pay for it.
export async function warmFcm(): Promise<void> {
  await getFcmAccessToken();
}

// A file arrives as many small messages. Without this, an offline phone would
// get a notification for every piece.
// Every message gets its own push, within a flood cap (see pushLimit.ts).
const limiter = new PushLimiter<Envelope>((deviceId, env) => {
  const token = getPushToken(deviceId);
  if (!token || isOnline(deviceId)) return false;
  void sendFcm(pushForMessage(token, getPushPlatform(deviceId), env));
  return true;
});

// "I'm waiting for you" has its own, separate allowance: it is asked for by hand.
const NUDGE_COOLDOWN_MS = 15_000;
const lastNudge = new Map<string, number>();

function pushNudge(to: string, env: Envelope): void {
  const token = getPushToken(to);
  if (!token) return;
  const key = `${env.from}>${to}`;
  const now = Date.now();
  if (now - (lastNudge.get(key) ?? 0) < NUDGE_COOLDOWN_MS) return;
  if (lastNudge.size > 2000) lastNudge.clear();
  lastNudge.set(key, now);
  void sendFcm(pushForMessage(token, getPushPlatform(to), env));
}

/** Whether this message may be pushed now. Marks it pushed if so. */
function pushAllowed(deviceId: string, env: Envelope): boolean {
  return limiter.allow(deviceId, env);
}

// FCM data values must be strings, and APNs/FCM cap payloads at ~4 KB.
const MAX_PUSH_CIPHERTEXT = 2500;
const MAX_PUSH_PREVIEW = 1200;

function pushForMessage(token: string, platform: string | undefined, env: Envelope): object {
  const data: Record<string, string> = {
    msgType:   "message",
    sender:    env.from,
    messageId: env.messageId,
    sentAt:    String(env.sentAt),
  };
  if (env.to) data.to = env.to;
  const senderKey = getPublicKey(env.from);
  if (senderKey) data.spk = senderKey;
  // Still end-to-end encrypted: the app decrypts it locally to build the
  // notification. The relay and Google only ever see ciphertext.
  if (env.payload && env.payload.length <= MAX_PUSH_CIPHERTEXT) {
    data.ciphertext = env.payload;
  } else if (env.pv) {
    // Too big to include (a photo, a file, a long text): the sender's short
    // preview goes instead, still end-to-end encrypted. Marked so the phone
    // shows it but never keeps it as the message itself.
    data.ciphertext = env.pv;
    data.pv = "1";
  }
  // A call: the phone rings even when the offer is too big to include.
  if (env.ring) data.ring = "1";
  if (env.ringId) data.callId = env.ringId;

  if (platform === "android") {
    // Data-only so the app can decrypt and show the real message.
    return { token, data, android: { priority: "high", ttl: env.ring ? "45s" : "86400s" } };
  }

  // iOS (and unknown): a visible alert. No `badge`, the app owns the count.
  return {
    token,
    notification: { title: "New message", body: "Open PeerX to read it" },
    data,
    apns: {
      headers: { "apns-priority": "10", "apns-push-type": "alert" },
      // mutable-content lets the app's notification extension decrypt the
      // message on the phone and replace this generic text.
      payload: { aps: { sound: "default", "thread-id": env.from, "mutable-content": 1 } },
    },
    android: { priority: "high", ttl: "86400s", notification: { channel_id: "messages" } },
  };
}

function pushForRequest(token: string, platform: string | undefined, env: Envelope): object {
  const name = (env.displayName ?? "").slice(0, 64);
  const data: Record<string, string> = {
    msgType:   "add_request",
    sender:    env.from,
    requestId: env.requestId ?? "",
    ...(name ? { displayName: name } : {}),
  };

  if (platform === "android") {
    return { token, data, android: { priority: "high", ttl: "86400s" } };
  }

  return {
    token,
    notification: {
      title: "New peer request",
      body:  `${name || env.from.slice(0, 8).toUpperCase()} wants to connect`,
    },
    data,
    apns: {
      headers: { "apns-priority": "10", "apns-push-type": "alert" },
      payload: { aps: { sound: "default" } },
    },
    android: { priority: "high", ttl: "86400s", notification: { channel_id: "messages" } },
  };
}

// ─── Helpers ──────────────────────────────────────────────────────────────────

function getPeerData(ws: WebSocket): ConnectedPeer {
  return (ws as any).peerData as ConnectedPeer;
}

function send(ws: WebSocket, data: object): void {
  try {
    if (ws.readyState === ws.OPEN) ws.send(JSON.stringify(data));
  } catch {}
}

function sendError(
  ws: WebSocket,
  code: ErrorCode,
  message: string,
  messageId?: string,
): void {
  const err: ErrorEnvelope = { type: "error", code, message, messageId };
  send(ws, err);
}

function parseEnvelope(raw: string): Envelope | null {
  try {
    const parsed = JSON.parse(raw);
    if (
      typeof parsed.type      !== "string" ||
      typeof parsed.from      !== "string" ||
      typeof parsed.messageId !== "string" ||
      typeof parsed.sentAt    !== "number"
    ) return null;
    return parsed as Envelope;
  } catch {
    return null;
  }
}

// Every non-handshake envelope must come from an authenticated socket and
// carry that socket's own device ID in `from`; anything else is spoofing.
function requireAuth(ws: WebSocket, envelope: Envelope): ConnectedPeer | null {
  const peer = getPeerData(ws);
  if (!peer.authed || !peer.deviceId) {
    sendError(ws, "UNAUTHORIZED", "complete the handshake first", envelope.messageId);
    return null;
  }
  if (envelope.from !== peer.deviceId) {
    sendError(ws, "UNAUTHORIZED", "'from' does not match authenticated device", envelope.messageId);
    return null;
  }
  return peer;
}

function rejectHandshake(ws: WebSocket, code: ErrorCode, message: string, messageId: string): void {
  sendError(ws, code, message, messageId);
  ws.close(4401, message);
}

// ─── Key Exchange Helper ──────────────────────────────────────────────────────

function ensureKeysExchanged(
  senderWs: WebSocket,
  senderId: string,
  recipientId: string,
): void {
  const senderKey    = getPublicKey(senderId);
  const recipientKey = getPublicKey(recipientId);

  if (recipientKey) sendKeySync(senderWs, recipientId, recipientKey);

  if (senderKey) {
    const recipientWs = getSocket(recipientId);
    if (recipientWs) sendKeySync(recipientWs, senderId, senderKey);
  }
}

// ─── On Open ──────────────────────────────────────────────────────────────────

export function onOpen(ws: WebSocket): void {
  const peer = getPeerData(ws);
  peer.nonce = newNonce();
  send(ws, {
    type:      "challenge",
    from:      "server",
    messageId: `challenge-${Date.now()}`,
    sentAt:    Date.now(),
    nonce:     peer.nonce,
    serverKey: serverPublicKeyB64,
    serverId,  // long-term identity, for checking signed notices
  });
}

// ─── On Close ─────────────────────────────────────────────────────────────────

function handlePrivacy(ws: WebSocket, envelope: Envelope): void {
  const peer = getPeerData(ws);
  if (!peer?.authed || !peer.deviceId) return;
  const hide = envelope.payload === "hide";
  const was  = !isOnline(peer.deviceId);
  if (hide === was) return;
  setHidden(peer.deviceId, hide);
  broadcastPresence(peer.deviceId, !hide);
}

export function onClose(ws: WebSocket, code: number): void {
  const peer = getPeerData(ws);
  if (!peer?.deviceId) return;

  // A reconnect may already have replaced this socket; don't tear that down.
  if (getSocket(peer.deviceId) !== ws) return;

  // Messages handed to this socket that it never confirmed are back on the
  // queue. The phone didn't see them, so give it a push, one per sender.
  const back = requeueInflight(peer.deviceId);
  for (const q of back) {
    if (q.envelope.ring && Date.now() - q.queuedAt < RING_FRESH_MS) pushRing(peer.deviceId, q.envelope);
  }
  const lost = back.filter(q => q.envelope.type === "message" && !q.envelope.silent && !q.envelope.quiet && !q.envelope.ring && !q.envelope.ringEnd);
  const token = getPushToken(peer.deviceId);
  if (token && lost.length > 0) {
    const lastPerSender = new Map<string, Envelope>();
    for (const q of lost) lastPerSender.set(q.envelope.from, q.envelope);
    for (const env of [...lastPerSender.values()].slice(0, 3)) {
      if (pushAllowed(peer.deviceId, env)) void sendFcm(pushForMessage(token, getPushPlatform(peer.deviceId), env));
    }
  }
  const wasHidden = !isOnline(peer.deviceId);
  unregisterPeer(peer.deviceId);
  unsubscribeAll(peer.deviceId);
  clearDevice(peer.deviceId);
  setHidden(peer.deviceId, false);
  if (!wasHidden) broadcastPresence(peer.deviceId, false);

}

// ─── On Message ───────────────────────────────────────────────────────────────

export function onMessage(ws: WebSocket, data: Buffer): void {
  const raw = data.toString("utf8");

  if (!checkPayloadSize(raw)) {
    sendError(ws, "PAYLOAD_TOO_LARGE", "payload too large");
    return;
  }

  const envelope = parseEnvelope(raw);
  if (!envelope) {
    sendError(ws, "INVALID_ENVELOPE", "malformed envelope");
    return;
  }

  // A send-only connection may only send messages (and keep itself alive).
  if (getPeerData(ws)?.sendOnly && !["handshake", "message", "ping", "ack"].includes(envelope.type)) return;

  switch (envelope.type) {
    case "handshake":    return handleHandshake(ws, envelope);
    case "message":      return handleMessage(ws, envelope);
    case "add_request":  return handleRoute(ws, envelope);
    case "add_response": return handleRoute(ws, envelope);
    case "key_request":  return handleKeyRequest(ws, envelope);
    case "receipt":      return handleReceipt(ws, envelope);
    case "schedule":     return handleSchedule(ws, envelope);
    case "unschedule":   return handleUnschedule(ws, envelope);
    case "privacy":      return handlePrivacy(ws, envelope);
    case "map_token":    return handleMapToken(ws, envelope);
    case "ping":         return handlePing(ws, envelope);
    case "ack":          return;
    default:
      sendError(ws, "INVALID_ENVELOPE", `unknown type: ${envelope.type}`, envelope.messageId);
  }
}

// ─── Handshake ────────────────────────────────────────────────────────────────

function handleHandshake(ws: WebSocket, envelope: Envelope): void {
  const deviceId = envelope.from;

  if (!deviceId || deviceId.length < 8) {
    sendError(ws, "MISSING_DEVICE_ID", "deviceId too short", envelope.messageId);
    return;
  }

  const peer = getPeerData(ws);

  // Through Cloudflare, only the encrypted wire: otherwise they'd see who this is.
  if (peer.viaEdge && !peer.wire) {
    rejectHandshake(ws, "UNAUTHORIZED", "this address needs the encrypted connection", envelope.messageId);
    return;
  }

  if (peer.authed) {
    // Re-handshake on an authenticated socket: identity can't change.
    if (peer.deviceId !== deviceId) {
      rejectHandshake(ws, "UNAUTHORIZED", "device ID changed mid-session", envelope.messageId);
      return;
    }
  } else {
    if (
      !peer.nonce ||
      !envelope.publicKey ||
      !envelope.proof ||
      !verifyProof(peer.nonce, deviceId, envelope.publicKey, envelope.proof)
    ) {
      rejectHandshake(ws, "UNAUTHORIZED", "invalid handshake proof", envelope.messageId);
      return;
    }

    // First key seen for a device ID is bound to it; a different key for the
    // same ID is an impersonation attempt (a reinstall generates a new ID).
    const bound = getPublicKey(deviceId);
    if (bound && bound !== envelope.publicKey) {
      rejectHandshake(ws, "KEY_MISMATCH", "device ID is bound to a different key", envelope.messageId);
      return;
    }

    peer.authed = true;
    peer.nonce  = undefined;
  }

  // A send-only connection (a phone's notification extension or background
  // task passing a note on). It proves the key like any other, but is never
  // registered as the phone's socket: the queue stays put, presence and the
  // push token are untouched, and the app's own connection is not replaced.
  if (envelope.sendOnly === true || peer.sendOnly) {
    if (peer.deviceId && peer.deviceId !== deviceId) {
      rejectHandshake(ws, "UNAUTHORIZED", "device ID changed mid-session", envelope.messageId);
      return;
    }
    peer.sendOnly     = true;
    peer.deviceId     = deviceId;
    peer.connectedAt  = peer.connectedAt || Date.now();
    peer.messageCount = 0;
    peer.windowStart  = Date.now();
    send(ws, { type: "ack", messageId: envelope.messageId, sendOnly: true, sentAt: Date.now() });
    return;
  }

  const isFirstShake = !peer.deviceId || peer.deviceId !== deviceId;

  peer.deviceId     = deviceId;
  peer.connectedAt  = isFirstShake ? Date.now() : peer.connectedAt;
  peer.messageCount = 0;
  peer.windowStart  = Date.now();

  // PeerZ registers a random channel ("topic:…") instead of the phone's own
  // token, so nothing stored here ties a PeerZ ID to a PeerX one. An older app
  // offering the real token for a PeerZ account is not listened to.
  if (envelope.pushToken && !(isPeerzUser(deviceId) && !envelope.pushToken.startsWith("topic:"))) {
    registerPushToken(deviceId, envelope.pushToken, envelope.platform);
  }
  // "off": calls turned off on that phone, so never ring it. "on": back on,
  // with no iPhone call-push token (Android).
  if (envelope.voipToken === "on") {
    if (getVoipToken(deviceId) === "off") removeVoipToken(deviceId);
  } else if (envelope.voipToken && (envelope.voipToken === "off" || /^[0-9a-fA-F]{32,200}$/.test(envelope.voipToken))) {
    registerVoipToken(deviceId, envelope.voipToken);
  }

  if (envelope.publicKey) {
    registerPublicKey(deviceId, envelope.publicKey);
  }
  const ownKey = getPublicKey(deviceId);

  registerPeer(deviceId, ws);

  if (envelope.payload) {
    try {
      const contactIds: string[] = JSON.parse(envelope.payload);
      if (Array.isArray(contactIds)) {
        unsubscribeAll(deviceId);
        subscribeToPresence(deviceId, contactIds);

        for (const contactId of contactIds) {
          const contactOnline = isOnline(contactId);
          const contactKey    = getPublicKey(contactId);

          send(ws, {
            type:      "presence",
            peerId:    contactId,
            online:    contactOnline,
            publicKey: contactKey,
            timestamp: Date.now(),
            messageId: `presence-${contactId}-${Date.now()}`,
            sentAt:    Date.now(),
            from:      "server",
          });

          if (contactKey) sendKeySync(ws, contactId, contactKey);

          if (contactOnline && ownKey) {
            const contactWs = getSocket(contactId);
            if (contactWs) sendKeySync(contactWs, deviceId, ownKey);
          }
        }
      }
    } catch {}
  }

  // A reconnect means whatever the old socket never confirmed is lost on the
  // wire; put it back before draining so it goes out again right away.
  if (isFirstShake) requeueInflight(deviceId);

  const queued = drainQueue(deviceId).filter((qm) =>
    !(qm.envelope.ring && Date.now() - qm.queuedAt > RING_FRESH_MS));
  for (const qm of queued) {
    const qSenderKey = getPublicKey(qm.envelope.from);
    if (qSenderKey) sendKeySync(ws, qm.envelope.from, qSenderKey);
    send(ws, { ...qm.envelope, queued: true });
    trackInflight(deviceId, qm);
  }

  if (isFirstShake) {
    broadcastPresence(deviceId, true);
  } else if (queued.length > 0) {
  }

  send(ws, {
    type:      "ack",
    messageId: envelope.messageId,
    queued:    queued.length,
    caps:      peerzEnabled ? ["sendOnly", "pz"] : ["sendOnly"], // what this relay supports
    ...(peerzEnabled ? { pzToken: peerzToken(deviceId) } : {}),
    sentAt:    Date.now(),
  });

  sendNotice(ws);
}

/** Sends the current move notice and "also lives at" notice (if any) to one phone. */
export function sendNotice(ws: WebSocket): void {
  for (const n of [currentNotice(), currentAlias()]) {
    if (!n) continue;
    send(ws, {
      type:      "migrate",
      from:      "server",
      messageId: `migrate-${Date.now()}`,
      sentAt:    Date.now(),
      payload:   n.payload,
      sig:       n.sig,
    });
  }
}

// ─── Message Routing ──────────────────────────────────────────────────────────

function handleMessage(ws: WebSocket, envelope: Envelope): void {
  const { from, to, messageId } = envelope;

  if (!requireAuth(ws, envelope)) return;
  if (!to) {
    sendError(ws, "INVALID_ENVELOPE", "missing 'to' field", messageId);
    return;
  }
  if (!(envelope.live === true ? checkLiveRate(from) : checkRateLimit(from))) {
    sendError(ws, "RATE_LIMITED", "sending too many messages, slow down", messageId);
    return;
  }
  if (!checkByteBudget(from, envelope.payload?.length ?? 0)) {
    sendError(ws, "RATE_LIMITED", "sending too much data, slow down", messageId);
    return;
  }

  // Call IDs are short random strings; anything else is dropped.
  for (const k of ["ringId", "ringEnd"] as const) {
    const v = envelope[k];
    if (v !== undefined && (typeof v !== "string" || !/^[\w-]{1,64}$/.test(v))) delete envelope[k];
  }
  if (envelope.ring !== undefined && envelope.ring !== true) delete envelope.ring;
  if (envelope.nudge !== undefined && envelope.nudge !== true) delete envelope.nudge;
  // A preview is only for the push; a big or odd one is dropped.
  if (envelope.pv !== undefined && (typeof envelope.pv !== "string" || envelope.pv.length > MAX_PUSH_PREVIEW)) delete envelope.pv;

  ensureKeysExchanged(ws, from, to);

  const result = routeMessage(envelope);
  if (result === "full") {
    sendError(ws, "QUEUE_FULL", "recipient's queue is full", messageId);
    return;
  }
  if (result === "dropped") return; // live-only note, nobody was there to get it
  send(ws, result === "delivered"
    ? { type: "ack", messageId, delivered: true, sentAt: Date.now() }
    : { type: "ack", messageId, delivered: false, queued: true, sentAt: Date.now() });
}

// ─── Call pushes ──────────────────────────────────────────────────────────────

const UNCONFIRMED_CALL_MS = 2_500;
const RING_FRESH_MS       = 50_000;
// One ring push per call, however many times the caller re-sends the offer.
const ringPushed = new Map<string, number>(); // "<to>:<callId>" -> when

function ringKey(to: string, env: Envelope): string {
  return `${to}:${env.ringId ?? env.messageId}`;
}

function pushRing(to: string, env: Envelope): void {
  const voip = getVoipToken(to);
  if (voip === "off") return; // calls are off on that phone
  const key = ringKey(to, env);
  if (ringPushed.has(key)) return;
  const now = Date.now();
  for (const [k, t] of ringPushed) if (now - t > 2 * 60_000) ringPushed.delete(k);
  ringPushed.set(key, now);

  const token = getPushToken(to);
  const platform = getPushPlatform(to);
  if (voip && platform === "ios") {
    // An iPhone rings with the full call screen; plain push if that fails.
    void sendCallPush(voip, env.from, env.payload, env.messageId, env.ringId).then((ok) => {
      if (!ok && token) void sendFcm(pushForMessage(token, platform, env));
    });
  } else if (token) {
    void sendFcm(pushForMessage(token, platform, env));
  } else {
  }
}

/** The caller hung up before an answer: stop the ring on a phone the app can't reach. */
function pushRingEnd(to: string, env: Envelope): void {
  const key = `${to}:${env.ringEnd}`;
  if (!ringPushed.has(key)) return; // never rang by push
  ringPushed.delete(key);
  const token = getPushToken(to);
  const platform = getPushPlatform(to);
  const voip = getVoipToken(to);
  if (voip && voip !== "off" && platform === "ios") {
    void sendCallPush(voip, env.from, undefined, env.messageId, env.ringEnd, true);
  } else if (token && platform === "android") {
    void sendFcm({ token, data: { msgType: "ring_end", sender: env.from, callId: env.ringEnd! }, android: { priority: "high", ttl: "60s" } });
  }
}

/**
 * Hands a message to its recipient: straight away if they are online, else
 * into their queue (with a push when that is warranted). Used for live
 * messages and for scheduled ones when their time comes.
 */
function routeMessage(envelope: Envelope): "delivered" | "queued" | "full" | "dropped" {
  const { from, to, messageId } = envelope;
  const recipientSocket = getSocket(to!);

  if (recipientSocket) {
    send(recipientSocket, envelope);
    if (envelope.live) return "delivered"; // nothing kept to resend
    trackInflight(to!, { envelope, queuedAt: Date.now() });
    markDelivered(messageId);
    // A phone can look connected while the OS has frozen the app (an iPhone
    // in the background). If a call isn't confirmed quickly, ring it by push
    // anyway; if a cancel isn't, stop the ring by push.
    if (envelope.ring || envelope.ringEnd) {
      setTimeout(() => {
        if (!isInflight(to!, messageId)) return;
        if (envelope.ring) pushRing(to!, envelope);
        else pushRingEnd(to!, envelope);
      }, UNCONFIRMED_CALL_MS);
    }
    if (envelope.nudge) {
      // Frozen in the background: not confirmed means not seen.
      setTimeout(() => { if (isInflight(to!, messageId)) pushNudge(to!, envelope); }, UNCONFIRMED_CALL_MS);
    }
    return "delivered";
  }

  // A live-only note (like "is typing") means nothing later: never queue it.
  if (envelope.live) return "dropped";

  if (!enqueue(to!, { envelope, queuedAt: Date.now() })) return "full";

  const token = getPushToken(to!);
  if (envelope.ring) {
    pushRing(to!, envelope);
  } else if (envelope.ringEnd) {
    pushRingEnd(to!, envelope);
  } else if (envelope.nudge) {
    pushNudge(to!, envelope);
  } else if (envelope.silent || envelope.quiet) {
    // Background note between phones; never worth waking anyone for.
  } else if (token && pushAllowed(to!, envelope)) {
    void sendFcm(pushForMessage(token, getPushPlatform(to!), envelope));
  } else {
  }
  return "queued";
}

// ─── Scheduled messages ───────────────────────────────────────────────────────

function handleSchedule(ws: WebSocket, envelope: Envelope): void {
  const { from, to, messageId } = envelope;

  if (!requireAuth(ws, envelope)) return;
  if (!to || typeof envelope.payload !== "string" || typeof envelope.at !== "number") {
    sendError(ws, "INVALID_ENVELOPE", "missing 'to', 'payload' or 'at'", messageId);
    return;
  }
  if (!checkRateLimit(from)) {
    sendError(ws, "RATE_LIMITED", "sending too many messages, slow down", messageId);
    return;
  }

  // "Call me": a phone may schedule a ring, but only to itself.
  const ringId = envelope.ring === true && to === from && typeof envelope.ringId === "string" && /^[\w-]{1,64}$/.test(envelope.ringId)
    ? envelope.ringId : undefined;
  const r = addScheduled({ from, to, messageId, payload: envelope.payload, at: envelope.at, ...(ringId ? { ring: true, ringId } : {}) });
  if (r === "too_big") return sendError(ws, "PAYLOAD_TOO_LARGE", "scheduled messages are text only", messageId);
  if (r === "too_soon") return sendError(ws, "INVALID_ENVELOPE", "pick a time at least a few seconds from now", messageId);
  if (r === "too_far") return sendError(ws, "INVALID_ENVELOPE", "pick a time within 60 days", messageId);
  if (r === "limit") return sendError(ws, "QUEUE_FULL", "too many scheduled messages", messageId);

  // Make sure both phones have each other's keys before the message goes.
  if (to !== from) ensureKeysExchanged(ws, from, to);
  send(ws, { type: "ack", messageId, scheduled: true, at: envelope.at, sentAt: Date.now() });
}

/** A short-lived Apple Maps token for a signed-in phone. Nothing is kept. */
function handleMapToken(ws: WebSocket, envelope: Envelope): void {
  if (!requireAuth(ws, envelope)) return;
  const t = mapToken();
  if (!t) return sendError(ws, "INVALID_ENVELOPE", "maps are not set up on this server", envelope.messageId);
  send(ws, { type: "ack", messageId: envelope.messageId, mapToken: t.token, exp: t.exp, sentAt: Date.now() });
}

function handleUnschedule(ws: WebSocket, envelope: Envelope): void {
  const { from, messageId } = envelope;
  if (!requireAuth(ws, envelope)) return;
  const had = removeScheduled(from, messageId);
  send(ws, { type: "ack", messageId, scheduled: false, cancelled: had, sentAt: Date.now() });
}

/** Sends whatever scheduled messages have come due. */
function fireDueMessages(): void {
  for (const it of takeDue()) {
    const envelope: Envelope = {
      type:      "message",
      from:      it.from,
      to:        it.to,
      messageId: it.messageId,
      sentAt:    Date.now(),
      payload:   it.payload,
      ...(it.ring && it.ringId ? { ring: true, ringId: it.ringId } : {}),
    };
    const result = routeMessage(envelope);
    // Tell the sender, if they are connected, that it went out.
    const mine = getSocket(it.from);
    if (mine) {
      send(mine, { type: "sched_fired", messageId: it.messageId, delivered: result === "delivered", sentAt: Date.now(), from: "server" });
    }
  }
}

setInterval(fireDueMessages, 1000).unref();

// ─── Generic Route (add_request / add_response) ───────────────────────────────

function handleRoute(ws: WebSocket, envelope: Envelope): void {
  const { from, to, messageId } = envelope;

  if (!requireAuth(ws, envelope)) return;
  if (!to) {
    sendError(ws, "INVALID_ENVELOPE", "missing 'to' field", messageId);
    return;
  }
  if (!checkRateLimit(from)) {
    sendError(ws, "RATE_LIMITED", "sending too many messages, slow down", messageId);
    return;
  }

  if (envelope.type === "add_response") {
    ensureKeysExchanged(ws, from, to);
  }

  const recipientSocket = getSocket(to);

  if (recipientSocket) {
    send(recipientSocket, envelope);
    trackInflight(to, { envelope, queuedAt: Date.now() });
    send(ws, { type: "ack", messageId, delivered: true, sentAt: Date.now() });
  } else {
    enqueue(to, { envelope, queuedAt: Date.now() });
    send(ws, { type: "ack", messageId, delivered: false, queued: true, sentAt: Date.now() });

    if (envelope.type === "add_request") {
      const token = getPushToken(to);
      if (token) {
        void sendFcm(pushForRequest(token, getPushPlatform(to), envelope));
      }
    }
  }
}

// ─── Key Request ──────────────────────────────────────────────────────────────

function handleKeyRequest(ws: WebSocket, envelope: Envelope): void {
  const { from, messageId } = envelope;
  const targetPeerId = envelope.to ?? envelope.peerId;

  if (!requireAuth(ws, envelope)) return;
  if (!targetPeerId) {
    sendError(ws, "INVALID_ENVELOPE", "missing 'to' or 'peerId' field", messageId);
    return;
  }

  const publicKey = getPublicKey(targetPeerId);

  if (!publicKey) {
    sendError(ws, "KEY_NOT_FOUND", `no public key for ${targetPeerId}`, messageId);
    return;
  }

  sendKeySync(ws, targetPeerId, publicKey);
  send(ws, { type: "ack", messageId, sentAt: Date.now() });
}

// ─── Receipt ──────────────────────────────────────────────────────────────────

function handleReceipt(ws: WebSocket, envelope: Envelope): void {
  const peer = requireAuth(ws, envelope);
  if (!peer) return;
  const ids = (envelope.payload ?? envelope.requestId ?? "")
    .split(",")
    .filter(Boolean);
  for (const id of ids) confirmReceipt(peer.deviceId, id);
}

// ─── Ping ─────────────────────────────────────────────────────────────────────

function handlePing(ws: WebSocket, envelope: Envelope): void {
  send(ws, { type: "pong", messageId: envelope.messageId, sentAt: Date.now() });
}


// ─── Messages from PeerX to everyone ─────────────────────────────────────────
// The admin can send one message to every phone on this relay. It comes from
// a separate ID called "PeerX" with its own key (made here, kept in the data
// folder), sealed for each phone the same way any message is, so it lands as
// a normal chat with a normal notification.

export const PEERX_NEWS_ID = "5eed5eed5eed5eed5eed5eed5eed5eed";
let newsKey: { priv: import("crypto").KeyObject; pub: string } | null = null;

function newsKeys() {
  if (newsKey) return newsKey;
  const nodeCrypto = require("crypto") as typeof import("crypto");
  const fsm = require("fs") as typeof import("fs");
  const pathm = require("path") as typeof import("path");
  const { dataDir } = require("./identity") as typeof import("./identity");
  const file = pathm.join(dataDir, "peerx_news_key.json");
  let jwk: any;
  try {
    jwk = JSON.parse(fsm.readFileSync(file, "utf8"));
  } catch {
    const { privateKey } = nodeCrypto.generateKeyPairSync("x25519");
    jwk = privateKey.export({ format: "jwk" });
    fsm.mkdirSync(pathm.dirname(file), { recursive: true });
    fsm.writeFileSync(file, JSON.stringify(jwk), { mode: 0o600 });
  }
  const priv = nodeCrypto.createPrivateKey({ key: jwk, format: "jwk" });
  const pub = Buffer.from(jwk.x, "base64url").toString("base64");
  newsKey = { priv, pub };
  registerPublicKey(PEERX_NEWS_ID, pub);
  return newsKey;
}

/** Seals [text] for one phone: X25519 shared secret as the AES-256-GCM key, nonce|ct|tag. */
function sealNews(text: string, theirPub: string): string {
  const nodeCrypto = require("crypto") as typeof import("crypto");
  const k = newsKeys();
  const their = nodeCrypto.createPublicKey({ key: { kty: "OKP", crv: "X25519", x: Buffer.from(theirPub, "base64").toString("base64url") }, format: "jwk" });
  const key = nodeCrypto.diffieHellman({ privateKey: k.priv, publicKey: their });
  const iv = nodeCrypto.randomBytes(12);
  const c = nodeCrypto.createCipheriv("aes-256-gcm", key, iv);
  const ct = Buffer.concat([c.update(Buffer.from(text, "utf8")), c.final()]);
  return Buffer.concat([iv, ct, c.getAuthTag()]).toString("base64");
}

/** Sends [text] from "PeerX" to every phone. Returns how many it went to. */
/**
 * Asks every Android phone to download the newest PeerX now (it doesn't
 * install it: each person does that when they like). A data-only push, no
 * words: the phone wakes, fetches the APK from this server, checks it and
 * says it's ready. Returns how many phones were asked.
 */
export function pushAppUpdate(): number {
  const tokens = androidPushTokens();
  for (const token of tokens) {
    void sendFcm({ token, data: { pxupdate: "1" }, android: { priority: "HIGH", ttl: "86400s" } });
  }
  return tokens.length;
}

export function broadcastAll(text: string): number {
  const nodeCrypto = require("crypto") as typeof import("crypto");
  const k = newsKeys();
  let n = 0;
  for (const id of allDeviceIds()) {
    if (id === PEERX_NEWS_ID) continue;
    const theirs = getPublicKey(id);
    if (!theirs) continue;
    let payload: string;
    try { payload = sealNews(text, theirs); } catch { continue; }
    const env = { type: "message", from: PEERX_NEWS_ID, to: id, messageId: nodeCrypto.randomUUID(), payload, sentAt: Date.now() } as Envelope;
    // The phone needs the sender's key to open it.
    const ws = getSocket(id);
    if (ws) sendKeySync(ws, PEERX_NEWS_ID, k.pub);
    const r = routeMessage(env);
    if (r === "delivered" || r === "queued") n++;
  }
  return n;
}

/** Makes sure the PeerX key exists and is known (at start). */
export function initNews(): void {
  try { newsKeys(); } catch {}
}
