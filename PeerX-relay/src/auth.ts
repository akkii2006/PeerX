// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Handshake Authentication
//
// Proves that a connecting client owns the X25519 private key for the public
// key it claims, without adding a second key type:
//
//   proof = HMAC-SHA256( X25519(clientPriv, serverPub),
//                        "peerx-auth-v1|<nonce>|<deviceId>" )
//
// The server computes the same DH from its own private key and the client's
// public key, so only the holder of clientPriv can produce a valid proof.
// ─────────────────────────────────────────────────────────────────────────────

import {
  createHmac,
  createPublicKey,
  diffieHellman,
  generateKeyPairSync,
  randomBytes,
  timingSafeEqual,
} from "crypto";

// DER prefix for an X25519 SubjectPublicKeyInfo; the 32 raw key bytes follow.
const SPKI_PREFIX = Buffer.from("302a300506032b656e032100", "hex");

const serverKeys = generateKeyPairSync("x25519");

export const serverPublicKeyB64: string = serverKeys.publicKey
  .export({ format: "der", type: "spki" })
  .subarray(SPKI_PREFIX.length)
  .toString("base64");

export function newNonce(): string {
  return randomBytes(32).toString("base64");
}

export function verifyProof(
  nonce:        string,
  deviceId:     string,
  clientPubB64: string,
  proofB64:     string,
): boolean {
  try {
    const raw = Buffer.from(clientPubB64, "base64");
    if (raw.length !== 32) return false;

    const clientPub = createPublicKey({
      key:    Buffer.concat([SPKI_PREFIX, raw]),
      format: "der",
      type:   "spki",
    });

    const dh = diffieHellman({
      privateKey: serverKeys.privateKey,
      publicKey:  clientPub,
    });

    const expected = createHmac("sha256", dh)
      .update(`peerx-auth-v1|${nonce}|${deviceId}`)
      .digest();
    const given = Buffer.from(proofB64, "base64");

    return given.length === expected.length && timingSafeEqual(given, expected);
  } catch {
    return false;
  }
}
