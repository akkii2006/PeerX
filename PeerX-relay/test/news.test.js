// "PeerX" messages to everyone: sealed per phone, opened with the phone's own key.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
process.env.STATE_FILE = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "news-")), "state.json");
const presence = require("../dist/presence.js");
const router = require("../dist/router.js");

test("a message from PeerX reaches every phone, readable only with that phone's key", () => {
  const { privateKey, publicKey } = crypto.generateKeyPairSync("x25519");
  const pub = Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64");
  const id = "a".repeat(32);
  presence.registerPublicKey(id, pub);
  router.initNews();
  const newsPub = presence.getPublicKey(router.PEERX_NEWS_ID);
  assert.ok(newsPub);
  assert.equal(router.broadcastAll("Hello everyone"), 1);
  const q = presence.drainQueue(id);
  assert.equal(q.length, 1);
  const env = q[0].envelope;
  assert.equal(env.from, router.PEERX_NEWS_ID);
  const theirs = crypto.createPublicKey({ key: { kty: "OKP", crv: "X25519", x: Buffer.from(newsPub, "base64").toString("base64url") }, format: "jwk" });
  const key = crypto.diffieHellman({ privateKey, publicKey: theirs });
  const raw = Buffer.from(env.payload, "base64");
  const d = crypto.createDecipheriv("aes-256-gcm", key, raw.subarray(0, 12));
  d.setAuthTag(raw.subarray(raw.length - 16));
  assert.equal(Buffer.concat([d.update(raw.subarray(12, raw.length - 16)), d.final()]).toString(), "Hello everyone");
  // Its own ID never gets one.
  assert.equal(presence.drainQueue(router.PEERX_NEWS_ID).length, 0);
});
