// ─────────────────────────────────────────────────────────────────────────────
// Apple Maps (MapKit JS) tokens for the app's map views.
//
// The MapKit private key stays on this server. A connected, signed-in phone
// asks for a short-lived token and gets one; nothing about the request (who
// asked, where they are) is kept. The phone talks to Apple directly after that.
//
// Set in /etc/peerx-relay.env:
//   MAPKIT_KEY_PATH  path to the .p8 file
//   MAPKIT_KEY_ID    the key's ID
//   MAPKIT_TEAM_ID   the team ID (falls back to APNS_TEAM_ID)
// ─────────────────────────────────────────────────────────────────────────────

import * as crypto from "crypto";
import * as fs from "fs";

const LIFETIME_S = 60 * 60; // an hour; the app asks again when it runs out

let key: crypto.KeyObject | null | undefined;
let cached: { token: string; exp: number } | null = null;

function teamId(): string | undefined {
  return process.env.MAPKIT_TEAM_ID ?? process.env.APNS_TEAM_ID;
}

function signingKey(): crypto.KeyObject | null {
  if (key !== undefined) return key;
  const p = process.env.MAPKIT_KEY_PATH;
  if (!p || !process.env.MAPKIT_KEY_ID || !teamId()) {
    key = null;
    return key;
  }
  try {
    key = crypto.createPrivateKey(fs.readFileSync(p, "utf8"));
  } catch {
    key = null;
  }
  return key;
}

export function mapsReady(): boolean {
  return signingKey() !== null;
}

/** A MapKit JS token, or null if this server has no MapKit key. */
export function mapToken(): { token: string; exp: number } | null {
  const k = signingKey();
  if (!k) return null;
  const now = Math.floor(Date.now() / 1000);
  // The same token for everyone until 10 minutes before it runs out.
  if (cached && cached.exp - now > 10 * 60) return cached;
  const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = b64({ alg: "ES256", kid: process.env.MAPKIT_KEY_ID, typ: "JWT" });
  const exp = now + LIFETIME_S;
  const body = b64({ iss: teamId(), iat: now, exp });
  const sig = crypto.sign("sha256", Buffer.from(`${head}.${body}`), { key: k, dsaEncoding: "ieee-p1363" });
  cached = { token: `${head}.${body}.${sig.toString("base64url")}`, exp };
  return cached;
}
