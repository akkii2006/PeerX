// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Long-term Identity
//
// An Ed25519 key that stays the same across restarts. Phones remember its
// public half the first time they connect (over TLS) and use it to check
// signed notices from this server, such as "I am moving to a new address".
// The private half never leaves this file (mode 600).
// ─────────────────────────────────────────────────────────────────────────────

import {
  createPrivateKey,
  createPublicKey,
  generateKeyPairSync,
  KeyObject,
  sign,
} from "crypto";
import fs from "fs";
import path from "path";

// DER prefix for an Ed25519 SubjectPublicKeyInfo; the 32 raw key bytes follow.
const SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");

export const dataDir = path.dirname(process.env.STATE_FILE ?? "./data/state.json");
const FILE = process.env.IDENTITY_FILE ?? path.join(dataDir, "relay_identity.json");

function load(): { priv: KeyObject; pub: KeyObject } {
  try {
    const saved = JSON.parse(fs.readFileSync(FILE, "utf8")) as { priv: string };
    const priv = createPrivateKey({ key: Buffer.from(saved.priv, "base64"), format: "der", type: "pkcs8" });
    return { priv, pub: createPublicKey(priv) };
  } catch (err: any) {
  }
  const pair = generateKeyPairSync("ed25519");
  const der = pair.privateKey.export({ format: "der", type: "pkcs8" }) as Buffer;
  fs.mkdirSync(path.dirname(FILE), { recursive: true });
  const tmp = `${FILE}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify({ priv: der.toString("base64") }), { mode: 0o600 });
  fs.renameSync(tmp, FILE);
  return { priv: pair.privateKey, pub: pair.publicKey };
}

const keys = load();

/** This server's public identity (raw 32 bytes, base64). */
export const serverId: string = (keys.pub.export({ format: "der", type: "spki" }) as Buffer)
  .subarray(SPKI_PREFIX.length)
  .toString("base64");

export function signText(text: string): string {
  return sign(null, Buffer.from(text, "utf8"), keys.priv).toString("base64");
}
