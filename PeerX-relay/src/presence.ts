// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Presence Manager
// ─────────────────────────────────────────────────────────────────────────────

import { WebSocket } from "ws";
import { ConnectedPeer, QueuedMessage, KeySyncEvent } from "./types";
import { loadState, markDirty, startPersistence } from "./persist";
import { exportScheduled } from "./scheduled";

// ─── Constants ────────────────────────────────────────────────────────────────

const QUEUE_TTL_MS        = 24 * 60 * 60 * 1000; // 24 hours
const MAX_QUEUE_PER_PEER  = 3000; // a 100 MB attachment alone is ~410 pieces
const DELIVERED_TTL_MS    = 5 * 60 * 1000;
const MAX_DELIVERED_IDS   = 2000;

// ─── In-Memory Stores ─────────────────────────────────────────────────────────

const sockets               = new Map<string, WebSocket>();
const offlineQueue          = new Map<string, QueuedMessage[]>();
const presenceSubscriptions = new Map<string, Set<string>>();
const pushTokens            = new Map<string, string>();
const pushPlatforms         = new Map<string, string>();
const voipTokens            = new Map<string, string>(); // iPhone call pushes

// Messages handed to a live socket but not yet confirmed with a `receipt`.
// If the socket dies first they go back on the offline queue, so a phone that
// vanished mid-delivery never loses a message.
const inflight = new Map<string, Map<string, QueuedMessage>>();
const MAX_INFLIGHT_PER_PEER = 600;
const MAX_INFLIGHT_BYTES    = (Number(process.env.INFLIGHT_MB) > 0 ? Number(process.env.INFLIGHT_MB) : 200) * 1024 * 1024;

// Attachments can be ~27 MB each, so queues are limited by size too.
// A small machine can lower these (QUEUE_PEER_MB, QUEUE_TOTAL_MB, INFLIGHT_MB).
const mb = (name: string, dflt: number) => {
  const v = Number(process.env[name]);
  return (Number.isFinite(v) && v > 0 ? v : dflt) * 1024 * 1024;
};
const MAX_QUEUE_BYTES_PER_PEER = mb("QUEUE_PEER_MB", 200); // one 100 MB file is ~140 MB once encrypted
const MAX_QUEUE_BYTES_TOTAL    = mb("QUEUE_TOTAL_MB", 400);
// Only small messages are written to the state file. Big ones stay in memory
// so each save doesn't rewrite tens of MB to the SD card.
const MAX_PERSISTED_PAYLOAD    = 64 * 1024;

const sizeOf = (m: QueuedMessage) => (m.envelope.payload?.length ?? 0) + 512;

// publicKeys: deviceId → base64 X25519 public key
// This is the source of truth. Re-sent by device on every handshake.
const publicKeys            = new Map<string, string>();

type DeliveredEntry = { deliveredAt: number };
const deliveredIds          = new Map<string, DeliveredEntry>();

// ─── Restore + Persist ────────────────────────────────────────────────────────

(function restore() {
  const saved = loadState();
  if (saved) {
    const now = Date.now();
    for (const [id, k] of Object.entries(saved.publicKeys ?? {})) publicKeys.set(id, k);
    for (const [id, t] of Object.entries(saved.pushTokens ?? {})) pushTokens.set(id, t);
    for (const [id, p] of Object.entries(saved.pushPlatforms ?? {})) pushPlatforms.set(id, p);
    for (const [id, t] of Object.entries(saved.voipTokens ?? {})) voipTokens.set(id, t);
    for (const [id, q] of Object.entries(saved.queue ?? {})) {
      const live = q.filter((m) => now - m.queuedAt < QUEUE_TTL_MS);
      if (live.length > 0) offlineQueue.set(id, live);
    }
  }

  startPersistence(() => ({
    publicKeys: Object.fromEntries(publicKeys),
    pushTokens: Object.fromEntries(pushTokens),
    pushPlatforms: Object.fromEntries(pushPlatforms),
    voipTokens: Object.fromEntries(voipTokens),
    scheduled:  exportScheduled(),
    queue:      Object.fromEntries(
      [...offlineQueue.entries()]
        .map(([id, q]) => [id, q.filter((m) => (m.envelope.payload?.length ?? 0) <= MAX_PERSISTED_PAYLOAD)] as const)
        .filter(([, q]) => q.length > 0)
    ),
  }));
})();

// ─── Connection ───────────────────────────────────────────────────────────────

export function registerPeer(deviceId: string, ws: WebSocket): void {
  sockets.set(deviceId, ws);
}

export function unregisterPeer(deviceId: string): void {
  sockets.delete(deviceId);
}

// ─── Push Tokens ─────────────────────────────────────────────────────────────

export function registerPushToken(deviceId: string, token: string, platform?: string): void {
  const samePlatform = !platform || pushPlatforms.get(deviceId) === platform;
  if (pushTokens.get(deviceId) === token && samePlatform) return;
  pushTokens.set(deviceId, token);
  if (platform) pushPlatforms.set(deviceId, platform);
  markDirty();
}

export function registerVoipToken(deviceId: string, token: string): void {
  if (voipTokens.get(deviceId) === token) return;
  voipTokens.set(deviceId, token);
  markDirty();
}

export function removeVoipToken(deviceId: string): void {
  if (voipTokens.delete(deviceId)) markDirty();
}

export function getVoipToken(deviceId: string): string | undefined {
  return voipTokens.get(deviceId);
}

export function getPushPlatform(deviceId: string): string | undefined {
  return pushPlatforms.get(deviceId);
}

/** Every Android phone's push token (for "download the new version now"). */
export function androidPushTokens(): string[] {
  const out: string[] = [];
  for (const [id, token] of pushTokens) {
    if (pushPlatforms.get(id) === "android" && token) out.push(token);
  }
  return out;
}

export function getPushToken(deviceId: string): string | undefined {
  return pushTokens.get(deviceId);
}

export function removePushToken(deviceId: string): void {
  pushTokens.delete(deviceId);
  pushPlatforms.delete(deviceId);
  voipTokens.delete(deviceId);
  markDirty();
}

// ─── Public Keys ──────────────────────────────────────────────────────────────

export function registerPublicKey(deviceId: string, publicKey: string): void {
  const existing = publicKeys.get(deviceId);
  if (existing === publicKey) return;
  publicKeys.set(deviceId, publicKey);
  markDirty();

  // If the key changed, notify all subscribers so they can re-derive session keys
  if (existing && existing !== publicKey) {
    broadcastKeySync(deviceId, publicKey);
  }
}

/** Every phone this relay has a key for. */
export function allDeviceIds(): string[] {
  return [...publicKeys.keys()];
}

export function getPublicKey(deviceId: string): string | undefined {
  return publicKeys.get(deviceId);
}

export function hasPublicKey(deviceId: string): boolean {
  return publicKeys.has(deviceId);
}

// ─── Key Sync Broadcast ───────────────────────────────────────────────────────
// Push a peer's public key to all their subscribers.
// Called on key rotation and can be called on demand from the router.

export function broadcastKeySync(peerId: string, publicKey: string): void {
  const subscribers = presenceSubscriptions.get(peerId);
  if (!subscribers || subscribers.size === 0) return;

  const event: KeySyncEvent = {
    type:      "key_sync",
    peerId,
    publicKey,
    timestamp: Date.now(),
    messageId: `ks-${peerId}-${Date.now()}`,
    sentAt:    Date.now(),
    from:      "server",
  };

  const raw = JSON.stringify(event);

  for (const subscriberId of subscribers) {
    const ws = sockets.get(subscriberId);
    if (ws) {
      try { ws.send(raw); } catch {}
    }
  }
}

// ─── Send Key to a Single Peer ────────────────────────────────────────────────
// Used by the router to push a key directly to one socket without broadcasting.

export function sendKeySync(
  targetWs: WebSocket,
  peerId: string,
  publicKey: string,
): void {
  const event: KeySyncEvent = {
    type:      "key_sync",
    peerId,
    publicKey,
    timestamp: Date.now(),
    messageId: `ks-${peerId}-${Date.now()}`,
    sentAt:    Date.now(),
    from:      "server",
  };
  try {
    if (targetWs.readyState === targetWs.OPEN) {
      targetWs.send(JSON.stringify(event));
    }
  } catch {}
}

// ─── Lookup ───────────────────────────────────────────────────────────────────

export function getSocket(deviceId: string): WebSocket | undefined {
  return sockets.get(deviceId);
}

// Devices that asked not to be announced. Lives only as long as the socket.
const hidden = new Set<string>();

export function setHidden(deviceId: string, value: boolean): void {
  if (value) hidden.add(deviceId); else hidden.delete(deviceId);
}

export function isOnline(deviceId: string): boolean {
  return sockets.has(deviceId) && !hidden.has(deviceId);
}

export function getOnlineCount(): number {
  return sockets.size;
}

// ─── Presence Subscriptions ───────────────────────────────────────────────────

export function subscribeToPresence(
  subscriberId: string,
  watchedPeerIds: string[]
): void {
  for (const peerId of watchedPeerIds) {
    if (!presenceSubscriptions.has(peerId)) {
      presenceSubscriptions.set(peerId, new Set());
    }
    presenceSubscriptions.get(peerId)!.add(subscriberId);
  }
}

export function unsubscribeAll(subscriberId: string): void {
  for (const subscribers of presenceSubscriptions.values()) {
    subscribers.delete(subscriberId);
  }
}

export function broadcastPresence(peerId: string, online: boolean): void {
  if (online && hidden.has(peerId)) return;
  const subscribers = presenceSubscriptions.get(peerId);
  if (!subscribers || subscribers.size === 0) return;

  const pubKey = publicKeys.get(peerId);

  const event = {
    type:      "presence",
    peerId,
    online,
    publicKey: pubKey,
    timestamp: Date.now(),
  };

  const raw = JSON.stringify(event);

  for (const subscriberId of subscribers) {
    const ws = sockets.get(subscriberId);
    if (ws) {
      try { ws.send(raw); } catch {}
    }
  }
}

// ─── Offline Queue ────────────────────────────────────────────────────────────

/** Returns false if the message could not be queued (server is out of room). */
export function enqueue(recipientId: string, message: QueuedMessage): boolean {
  // Refuse big messages when the whole server's queue is full, so one sender
  // can't exhaust memory by targeting many recipients.
  const incoming = sizeOf(message);
  if (incoming > 64 * 1024) {
    let total = 0;
    for (const q of offlineQueue.values()) for (const m of q) total += sizeOf(m);
    if (total + incoming > MAX_QUEUE_BYTES_TOTAL) {
      return false;
    }
  }

  if (!offlineQueue.has(recipientId)) {
    offlineQueue.set(recipientId, []);
  }
  let queue = offlineQueue.get(recipientId)!;
  // A silent note supersedes the previous one from the same sender, so at
  // most one waits per pair.
  if (message.envelope.silent) {
    queue = queue.filter(m => !(m.envelope.silent && m.envelope.from === message.envelope.from));
    offlineQueue.set(recipientId, queue);
  }
  if (queue.length >= MAX_QUEUE_PER_PEER) {
    queue.shift();
  }
  queue.push(message);

  // Drop the oldest messages until this recipient is within its size budget.
  let bytes = queue.reduce((n, m) => n + sizeOf(m), 0);
  while (bytes > MAX_QUEUE_BYTES_PER_PEER && queue.length > 1) {
    bytes -= sizeOf(queue.shift()!);
  }
  markDirty();
  return true;
}

export function drainQueue(recipientId: string): QueuedMessage[] {
  const queue = offlineQueue.get(recipientId);
  if (!queue || queue.length === 0) return [];

  const now   = Date.now();
  const valid = queue.filter((m) =>
    now - m.queuedAt < QUEUE_TTL_MS &&
    !deliveredIds.has(m.envelope.messageId)
  );
  offlineQueue.delete(recipientId);
  markDirty();

  if (valid.length > 0) {
  }
  return valid;
}

// ─── In-flight Tracking ───────────────────────────────────────────────────────

export function trackInflight(recipientId: string, message: QueuedMessage): void {
  let m = inflight.get(recipientId);
  if (!m) { m = new Map(); inflight.set(recipientId, m); }
  if (m.size >= MAX_INFLIGHT_PER_PEER) {
    const oldest = m.keys().next().value;
    if (oldest !== undefined) m.delete(oldest);
  }
  m.set(message.envelope.messageId, message);

  // Same idea for size: keep the newest messages within the byte budget.
  let bytes = 0;
  for (const q of m.values()) bytes += sizeOf(q);
  for (const key of m.keys()) {
    if (bytes <= MAX_INFLIGHT_BYTES || m.size <= 1) break;
    bytes -= sizeOf(m.get(key)!);
    m.delete(key);
  }
}

/** True while [messageId] was handed to [recipientId] but not confirmed. */
export function isInflight(recipientId: string, messageId: string): boolean {
  return inflight.get(recipientId)?.has(messageId) ?? false;
}

export function confirmReceipt(recipientId: string, messageId: string): void {
  const m = inflight.get(recipientId);
  if (!m) return;
  m.delete(messageId);
  if (m.size === 0) inflight.delete(recipientId);
}

// Puts unconfirmed messages back at the front of the offline queue and
// returns them, so the caller can notify the recipient.
export function requeueInflight(recipientId: string): QueuedMessage[] {
  const m = inflight.get(recipientId);
  if (!m || m.size === 0) return [];
  inflight.delete(recipientId);

  const back = [...m.values()];
  for (const q of back) deliveredIds.delete(q.envelope.messageId);

  const existing = offlineQueue.get(recipientId) ?? [];
  const merged   = [...back, ...existing].slice(-MAX_QUEUE_PER_PEER);
  offlineQueue.set(recipientId, merged);
  markDirty();
  return back;
}

// ─── Delivered ID Tracking ────────────────────────────────────────────────────

export function markDelivered(messageId: string): void {
  if (deliveredIds.size >= MAX_DELIVERED_IDS) {
    const oldest = [...deliveredIds.entries()]
      .sort((a, b) => a[1].deliveredAt - b[1].deliveredAt)
      .slice(0, 200);
    for (const [id] of oldest) deliveredIds.delete(id);
  }
  deliveredIds.set(messageId, { deliveredAt: Date.now() });
}

export function purgeDeliveredIds(): void {
  const now = Date.now();
  let purged = 0;
  for (const [id, entry] of deliveredIds.entries()) {
    if (now - entry.deliveredAt > DELIVERED_TTL_MS) {
      deliveredIds.delete(id);
      purged++;
    }
  }
}

export function getQueueSize(recipientId: string): number {
  return offlineQueue.get(recipientId)?.length ?? 0;
}

export function purgeExpiredQueue(): void {
  const now = Date.now();
  let purged = 0;
  for (const [deviceId, queue] of offlineQueue.entries()) {
    const before = queue.length;
    const valid  = queue.filter((m) => now - m.queuedAt < QUEUE_TTL_MS);
    if (valid.length !== before) {
      purged += before - valid.length;
      valid.length === 0
        ? offlineQueue.delete(deviceId)
        : offlineQueue.set(deviceId, valid);
    }
  }
  if (purged > 0) {
    markDirty();
  }
}

// ─── Stats ────────────────────────────────────────────────────────────────────

export function getStats() {
  return {
    connectedPeers:   sockets.size,
    queuedDevices:    offlineQueue.size,
    totalQueued:      [...offlineQueue.values()].reduce((s, q) => s + q.length, 0),
    presenceWatchers: presenceSubscriptions.size,
    pushTokens:       pushTokens.size,
    publicKeys:       publicKeys.size,
  };
}