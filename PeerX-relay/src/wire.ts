// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, Encrypted Wire (v2)
//
// An extra layer of encryption between the app and this server, inside TLS.
// It matters when a connection comes through someone else's network edge
// (Cloudflare unlocks TLS there): with this layer they see only scrambled
// frames, never who is messaging whom.
//
// The phone opens the WebSocket with ?pxw=2&e=<its one-time X25519 key>.
// This server answers, in the clear, with its own one-time key, signed by its
// long-term identity (the key phones already remember), so nobody in between
// can stand in for it. Both sides then derive two keys:
//
//   k = HKDF-SHA256(X25519(eC, eS), salt = eC | eS, info "peerx-wire-v2", 64)
//   phone -> server: k[0..32]   server -> phone: k[32..64]
//
// Every frame after that is binary: AES-256-GCM ciphertext | tag, with the
// nonce made of the direction ("C2S\0" or "S2C\0") and a frame counter that
// must go up by exactly one. A dropped, repeated or reordered frame ends the
// connection. Must match lib/core/relay/wire.dart in the app.
// ─────────────────────────────────────────────────────────────────────────────

import { createCipheriv, createDecipheriv, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync } from "crypto";
import { IncomingMessage } from "http";
import { WebSocket } from "ws";
import { serverId, signText } from "./identity";

const X25519_SPKI = Buffer.from("302a300506032b656e032100", "hex");
const C2S = Buffer.from([0x43, 0x32, 0x53, 0x00]);
const S2C = Buffer.from([0x53, 0x32, 0x43, 0x00]);

export type Wire = {
  /** Opens one frame from the phone. Null if it isn't genuine (close then). */
  open(frame: Buffer): Buffer | null;
};

function nonce(dir: Buffer, n: bigint): Buffer {
  const b = Buffer.alloc(12);
  dir.copy(b, 0);
  b.writeBigUInt64BE(n, 4);
  return b;
}

export function seal(key: Buffer, dir: Buffer, n: bigint, plain: Buffer): Buffer {
  const c = createCipheriv("aes-256-gcm", key, nonce(dir, n));
  return Buffer.concat([c.update(plain), c.final(), c.getAuthTag()]);
}

export function unseal(key: Buffer, dir: Buffer, n: bigint, frame: Buffer): Buffer | null {
  if (frame.length < 16) return null;
  try {
    const d = createDecipheriv("aes-256-gcm", key, nonce(dir, n));
    d.setAuthTag(frame.subarray(frame.length - 16));
    return Buffer.concat([d.update(frame.subarray(0, frame.length - 16)), d.final()]);
  } catch {
    return null;
  }
}

/** The phone's one-time key from the opening request, if it asked for v2. */
export function wantsWire(req: IncomingMessage): Buffer | null {
  try {
    const q = new URL(req.url ?? "/", "http://x").searchParams;
    if (q.get("pxw") !== "2") return null;
    const e = Buffer.from(q.get("e") ?? "", "base64url");
    return e.length === 32 ? e : null;
  } catch {
    return null;
  }
}

export const wireText = (eC: string, eS: string) => `peerx-wire-v2|${eC}|${eS}`;

/**
 * Sets up v2 on [ws]: sends the signed one-time key, then makes every later
 * ws.send() go out encrypted. Call before anything else is sent.
 */
export function startWire(ws: WebSocket, clientE: Buffer): Wire {
  const mine = generateKeyPairSync("x25519");
  const eS = (mine.publicKey.export({ format: "der", type: "spki" }) as Buffer).subarray(X25519_SPKI.length);
  const theirs = createPublicKey({ key: Buffer.concat([X25519_SPKI, clientE]), format: "der", type: "spki" });
  const shared = diffieHellman({ privateKey: mine.privateKey, publicKey: theirs });
  const k = Buffer.from(hkdfSync("sha256", shared, Buffer.concat([clientE, eS]), "peerx-wire-v2", 64));
  const toPhone = k.subarray(32, 64);
  const fromPhone = k.subarray(0, 32);
  const eC64 = clientE.toString("base64");
  const eS64 = eS.toString("base64");

  // In the clear, once: our one-time key and the proof that it is really us.
  ws.send(JSON.stringify({ type: "wire", e: eS64, sig: signText(wireText(eC64, eS64)), serverId }));

  let out = 0n;
  let inn = 0n;
  const plainSend = ws.send.bind(ws) as (data: any, opts?: any, cb?: any) => void;
  (ws as any).send = (data: any, a?: any, b?: any) => {
    const cb = typeof a === "function" ? a : b;
    const body = Buffer.isBuffer(data) ? data : Buffer.from(String(data), "utf8");
    plainSend(seal(toPhone, S2C, out++, body), { binary: true }, cb);
  };
  return {
    open(frame: Buffer): Buffer | null {
      const plain = unseal(fromPhone, C2S, inn, frame);
      if (plain) inn++;
      return plain;
    },
  };
}
