// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Apple call pushes (PushKit / VoIP)
//
// Lets a closed iPhone ring with the full-screen call screen. Sent straight to
// Apple (FCM can't send call pushes). The push carries only the sender's ID
// and the still-encrypted call note; the phone decrypts it itself.
//
// Needs, in the service's environment:
//   APNS_KEY_PATH   path to the .p8 key from developer.apple.com > Keys
//   APNS_KEY_ID     the key's 10-character ID
//   APNS_TEAM_ID    your team ID
//   APNS_BUNDLE_ID  the app's bundle ID (default com.mistyozai.peerx)
// ─────────────────────────────────────────────────────────────────────────────

import crypto from "crypto";
import fs from "fs";
import http2 from "http2";

const HOSTS = {
  production: "https://api.push.apple.com",
  sandbox:    "https://api.sandbox.push.apple.com",
} as const;
type Env = keyof typeof HOSTS;

let key: crypto.KeyObject | null | undefined;
let jwt: { token: string; at: number } | null = null;
const sessions = new Map<Env, http2.ClientHttp2Session>();
// Which Apple server each token belongs to (development builds use sandbox).
const tokenEnv = new Map<string, Env>();

function signingKey(): crypto.KeyObject | null {
  if (key !== undefined) return key;
  const p = process.env.APNS_KEY_PATH;
  if (!p || !process.env.APNS_KEY_ID || !process.env.APNS_TEAM_ID) {
    key = null;
    return key;
  }
  try {
    key = crypto.createPrivateKey(fs.readFileSync(p, "utf8"));
  } catch (err: any) {
    key = null;
  }
  return key;
}

export function apnsReady(): boolean {
  return signingKey() !== null;
}

function bearer(): string | null {
  const k = signingKey();
  if (!k) return null;
  // Apple wants a fresh token at most every 60 minutes and at least every 20.
  if (jwt && Date.now() - jwt.at < 40 * 60_000) return jwt.token;
  const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = b64({ alg: "ES256", kid: process.env.APNS_KEY_ID });
  const body = b64({ iss: process.env.APNS_TEAM_ID, iat: Math.floor(Date.now() / 1000) });
  const sig = crypto.sign("sha256", Buffer.from(`${head}.${body}`), { key: k, dsaEncoding: "ieee-p1363" });
  jwt = { token: `${head}.${body}.${sig.toString("base64url")}`, at: Date.now() };
  return jwt.token;
}

function session(env: Env): http2.ClientHttp2Session {
  const s = sessions.get(env);
  if (s && !s.closed && !s.destroyed) return s;
  const fresh = http2.connect(HOSTS[env]);
  fresh.on("error", () => {});
  fresh.on("close", () => sessions.delete(env));
  fresh.setTimeout(10 * 60_000, () => fresh.close());
  sessions.set(env, fresh);
  return fresh;
}

function post(env: Env, token: string, body: string): Promise<{ status: number; reason?: string }> {
  return new Promise((resolve) => {
    const auth = bearer();
    if (!auth) return resolve({ status: 0, reason: "no key" });
    let req: http2.ClientHttp2Stream;
    try {
      req = session(env).request({
        ":method": "POST",
        ":path": `/3/device/${token}`,
        "authorization": `bearer ${auth}`,
        "apns-topic": `${process.env.APNS_BUNDLE_ID ?? "com.mistyozai.peerx"}.voip`,
        "apns-push-type": "voip",
        "apns-priority": "10",
        "apns-expiration": String(Math.floor(Date.now() / 1000) + 45),
        "content-type": "application/json",
      });
    } catch (e: any) {
      return resolve({ status: 0, reason: e?.message });
    }
    let status = 0;
    let data = "";
    req.setTimeout(8000, () => {
      req.close();
      resolve({ status: 0, reason: "timeout" });
    });
    req.on("response", (h) => { status = Number(h[":status"] ?? 0); });
    req.on("data", (c) => { data += c; });
    req.on("end", () => {
      let reason: string | undefined;
      try { reason = JSON.parse(data).reason; } catch {}
      resolve({ status, reason });
    });
    req.on("error", (e) => resolve({ status: 0, reason: e.message }));
    req.end(body);
  });
}

/** Rings a closed iPhone. Resolves true if Apple accepted the push. */
export async function sendCallPush(
  token: string,
  sender: string,
  ciphertext: string | undefined,
  messageId: string,
  callId?: string,
  cancel = false,
): Promise<boolean> {
  if (!apnsReady()) return false;
  const body = JSON.stringify({
    sender,
    messageId,
    ...(callId ? { callId } : {}),
    ...(cancel ? { cancel: true } : {}),
    ...(!cancel && ciphertext && ciphertext.length <= 3500 ? { ciphertext } : {}),
  });
  const first: Env = tokenEnv.get(token) ?? "production";
  let res = await post(first, token, body);
  if (res.status !== 200 && (res.reason === "BadDeviceToken" || res.reason === "BadEnvironmentKeyInToken")) {
    // Development builds get sandbox tokens, store builds production ones.
    const other: Env = first === "production" ? "sandbox" : "production";
    res = await post(other, token, body);
    if (res.status === 200) tokenEnv.set(token, other);
  } else if (res.status === 200) {
    tokenEnv.set(token, first);
  }
  if (res.status === 200) {
    return true;
  }
  return false;
}
