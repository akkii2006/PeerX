// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Shared Types
// ─────────────────────────────────────────────────────────────────────────────

export type EnvelopeType =
  | "handshake"
  | "message"
  | "ack"
  | "ping"
  | "pong"
  | "presence"
  | "add_request"
  | "add_response"
  | "key_sync"       // server → client: here is a peer's public key
  | "key_request"    // client → server: give me this peer's public key
  | "challenge"      // server → client: prove you own your key (sent on connect)
  | "privacy"        // client → server: hide (payload "hide") or show my online status
  | "receipt"        // client → server: I stored this message, stop tracking it
  | "schedule"       // client → server: hold this message and send it at time `at`
  | "unschedule"     // client → server: cancel a message I scheduled
  | "sched_fired"    // server → client: a message I scheduled has been sent
  | "migrate"        // server → client: signed notice, this server is moving or has a backup
  | "map_token"      // client → server: a short-lived Apple Maps token, please
  | "error";

export type Envelope = {
  type:        EnvelopeType;
  from:        string;
  to?:         string;
  payload?:    string;
  messageId:   string;
  sentAt:      number;
  requestId?:  string;
  note?:       string;
  accepted?:   boolean;
  queued?:     boolean;
  pushToken?:  string;
  voipToken?:  string;  // handshake: iPhone call-push token (PushKit)
  publicKey?:  string;  // sender's X25519 public key (base64)
  peerId?:     string;  // used in key_sync: whose key this is
  proof?:      string;  // handshake: HMAC proving possession of the private key
  platform?:   string;  // handshake: "ios" | "android" (shapes the push payload)
  ring?:       boolean; // message: a call offer; push right away and let it expire fast
  ringId?:     string;  // message: the call's random ID, so every push for one call matches
  ringEnd?:    string;  // message: the caller gave up on this call before it was answered
  live?:       boolean; // message: deliver only if the recipient is connected right now, never queue or push
  quiet?:      boolean; // message: queued normally but never push-notified
  pv?:         string;  // message: a short preview, encrypted like the message, for when the message is too big to ride in a push
  nudge?:      boolean; // message: "someone is waiting", push even if the phone looks connected but is not answering
  silent?:     boolean; // message: never push-notify; a newer one from the same sender replaces it in the queue
  displayName?: string; // add_request / add_response: sender's chosen name
  at?:         number;  // schedule: when to send, ms since epoch
  sendOnly?:   boolean; // handshake: a short background connection that only sends (no queue, no presence, no push token)
};

export type PresenceEvent = {
  type:      "presence";
  peerId:    string;
  online:    boolean;
  publicKey?: string;
  timestamp: number;
};

// Sent server → client whenever a peer's key is available/updated
export type KeySyncEvent = {
  type:      "key_sync";
  peerId:    string;
  publicKey: string;
  timestamp: number;
  messageId: string;
  sentAt:    number;
  from:      "server";
};

export type QueuedMessage = {
  envelope: Envelope;
  queuedAt: number;
};

export type ConnectedPeer = {
  deviceId:     string;
  connectedAt:  number;
  messageCount: number;
  windowStart:  number;
  authed?:      boolean;  // true once the handshake proof has been verified
  pingSentAt?:  number;   // when the outstanding heartbeat ping was sent, if unanswered
  pingBacklog?: number;   // bytes already queued to this client ahead of that ping
  nonce?:       string;   // outstanding challenge nonce (single use)
  sendOnly?:    boolean;  // a background sender: never registered, never handed the queue
  wire?:        boolean;  // the v2 encrypted wire is on for this connection
  viaEdge?:     boolean;  // came in through Cloudflare (which unlocks TLS)
};

export type ErrorCode =
  | "INVALID_ENVELOPE"
  | "RATE_LIMITED"
  | "RECIPIENT_UNKNOWN"
  | "PAYLOAD_TOO_LARGE"
  | "MISSING_DEVICE_ID"
  | "KEY_NOT_FOUND"
  | "UNAUTHORIZED"
  | "QUEUE_FULL"
  | "KEY_MISMATCH"
  | "INTERNAL_ERROR";

export type ErrorEnvelope = {
  type:       "error";
  code:       ErrorCode;
  message:    string;
  messageId?: string;
};