// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Rate Limiter
// ─────────────────────────────────────────────────────────────────────────────

// ─── Config ───────────────────────────────────────────────────────────────────

const WINDOW_MS       = 60_000; // 1 minute rolling window
// A 100 MB attachment travels as ~410 small pieces, each an ordinary message,
// so the count has to allow for that. The byte budget below is what actually
// bounds how much a device can push through.
const MAX_PER_WINDOW  = 1200;    // max messages per device per window
// Attachments are split into pieces of about 350 KB once encrypted.
const MAX_PAYLOAD_BYTES = 1024 * 1024; // 1 MB max payload
const MAX_BYTES_PER_WINDOW = 1200 * 1024 * 1024; // 1.2 GB per device per minute (a 500 MB file is ~700 MB sent)

// ─── In-Memory Store ──────────────────────────────────────────────────────────

type RateLimitEntry = {
  count: number;
  windowStart: number;
};

const store = new Map<string, RateLimitEntry>();

// ─── Core Check ───────────────────────────────────────────────────────────────

/**
 * Returns true if the device is allowed to send, false if rate limited.
 * Call this before routing every message.
 */
// Live game notes come many a second and are never stored: their own allowance.
const MAX_LIVE_PER_WINDOW = 6000;
const live = new Map<string, RateLimitEntry>();
export function checkLiveRate(deviceId: string): boolean {
  const now = Date.now();
  const e = live.get(deviceId);
  if (!e || now - e.windowStart > WINDOW_MS) {
    live.set(deviceId, { count: 1, windowStart: now });
    return true;
  }
  if (e.count >= MAX_LIVE_PER_WINDOW) return false;
  e.count++;
  return true;
}

export function checkRateLimit(deviceId: string): boolean {
  const now = Date.now();
  const entry = store.get(deviceId);

  if (!entry || now - entry.windowStart > WINDOW_MS) {
    // New window
    store.set(deviceId, { count: 1, windowStart: now });
    return true;
  }

  if (entry.count >= MAX_PER_WINDOW) {
    return false; // rate limited
  }

  entry.count++;
  return true;
}

/**
 * Returns remaining messages allowed in the current window.
 */
export function getRemainingQuota(deviceId: string): number {
  const now = Date.now();
  const entry = store.get(deviceId);

  if (!entry || now - entry.windowStart > WINDOW_MS) {
    return MAX_PER_WINDOW;
  }

  return Math.max(0, MAX_PER_WINDOW - entry.count);
}

/**
 * Returns ms until the current rate limit window resets.
 */
export function getWindowResetMs(deviceId: string): number {
  const entry = store.get(deviceId);
  if (!entry) return 0;

  const elapsed = Date.now() - entry.windowStart;
  return Math.max(0, WINDOW_MS - elapsed);
}

// ─── Bandwidth budget ─────────────────────────────────────────────────────────
// A message count alone would let a client send sixty 3 MB messages a minute.

const byteStore = new Map<string, { bytes: number; windowStart: number }>();

/** Returns true if the device still has byte budget for this message. */
export function checkByteBudget(deviceId: string, bytes: number): boolean {
  const now   = Date.now();
  const entry = byteStore.get(deviceId);
  if (!entry || now - entry.windowStart > WINDOW_MS) {
    byteStore.set(deviceId, { bytes, windowStart: now });
    return true;
  }
  if (entry.bytes + bytes > MAX_BYTES_PER_WINDOW) return false;
  entry.bytes += bytes;
  return true;
}

// ─── Payload Size Check ───────────────────────────────────────────────────────

/**
 * Returns true if the payload is within the allowed size.
 */
export function checkPayloadSize(raw: string): boolean {
  // Each JS string char is at most 2 bytes (UTF-16),
  // but we measure by byte length for accuracy.
  const bytes = Buffer.byteLength(raw, "utf8");
  return bytes <= MAX_PAYLOAD_BYTES;
}

export function getMaxPayloadBytes(): number {
  return MAX_PAYLOAD_BYTES;
}

// ─── Cleanup ──────────────────────────────────────────────────────────────────
// Removes stale entries for disconnected devices.
// Call this periodically or on disconnect.

export function clearDevice(deviceId: string): void {
  store.delete(deviceId);
  byteStore.delete(deviceId);
}

export function purgeStaleEntries(): void {
  const now = Date.now();
  let purged = 0;

  for (const [id, entry] of store.entries()) {
    if (now - entry.windowStart > WINDOW_MS * 2) {
      store.delete(id);
      purged++;
    }
  }

  if (purged > 0) {
  }
}

// ─── Stats ────────────────────────────────────────────────────────────────────

export function getRateLimitStats() {
  return {
    trackedDevices: store.size,
    windowMs:       WINDOW_MS,
    maxPerWindow:   MAX_PER_WINDOW,
    maxPayloadBytes: MAX_PAYLOAD_BYTES,
  };
}