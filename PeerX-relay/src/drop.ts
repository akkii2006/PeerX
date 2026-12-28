// A one-time hand-off between two of someone's own phones (moving the
// authenticator to a new phone without PeerX Cloud). The new phone makes a
// one-time key and gets an id; the old phone leaves a box sealed to that key;
// the new phone picks it up once. Nothing is kept: in memory only, gone on
// pick-up or after 10 minutes. This server can't open the box.

import { randomBytes } from "crypto";
import { IncomingMessage, ServerResponse } from "http";

const TTL = 10 * 60_000;
const MAX_BOX = 384 * 1024;

export function createDrop(now: () => number = Date.now) {
  const drops = new Map<string, { until: number; box?: string; wake: Set<() => void> }>();
  const hits = new Map<string, { n: number; from: number }>();
  const limited = (key: string, max: number) => {
    const t = now();
    if (hits.size > 10_000) hits.clear();
    const h = hits.get(key);
    if (!h || t - h.from > 60_000) { hits.set(key, { n: 1, from: t }); return false; }
    return ++h.n > max;
  };
  const sweep = () => { const t = now(); for (const [id, d] of drops) if (d.until < t) { drops.delete(id); d.wake.forEach((f) => f()); } };
  const timer = setInterval(sweep, 30_000);
  timer.unref();

  function body(req: IncomingMessage): Promise<any> {
    return new Promise((ok, no) => {
      const c: Buffer[] = []; let n = 0;
      req.on("data", (x: Buffer) => { n += x.length; if (n > MAX_BOX + 1024) { no(new Error("big")); req.destroy(); return; } c.push(x); });
      req.on("end", () => { try { ok(n ? JSON.parse(Buffer.concat(c).toString("utf8")) : {}); } catch { no(new Error("bad")); } });
      req.on("error", no);
    });
  }

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const url = req.url ?? "/";
    if (!url.startsWith("/drop/")) return false;
    const send = (s: number, b: object) => { if (res.headersSent) return; res.writeHead(s, { "Content-Type": "application/json", "Cache-Control": "no-store" }); res.end(JSON.stringify(b)); };
    const ip = String(req.headers["x-forwarded-for"] ?? "").split(",")[0].trim() || req.socket.remoteAddress || "?";
    const parts = url.split("?")[0].split("/").filter(Boolean);
    (async () => {
      if (parts[1] === "start" && req.method === "POST") {
        if (limited(`s:${ip}`, 20)) return send(429, { error: "Slow down a little" });
        const b = await body(req);
        if (typeof b.pub !== "string" || Buffer.from(b.pub, "base64url").length !== 32) return send(400, { error: "Bad request" });
        if (drops.size > 2000) sweep();
        const id = randomBytes(16).toString("base64url");
        drops.set(id, { until: now() + TTL, wake: new Set() });
        return send(200, { id });
      }
      if (parts[1] === "put" && req.method === "POST") {
        if (limited(`p:${ip}`, 20)) return send(429, { error: "Slow down a little" });
        const b = await body(req);
        const d = typeof b.id === "string" ? drops.get(b.id) : undefined;
        if (!d || d.until < now() || d.box) return send(410, { error: "That code ran out. Show a new one" });
        if (typeof b.box !== "string" || !b.box || b.box.length > MAX_BOX) return send(400, { error: "Bad request" });
        d.box = b.box;
        d.wake.forEach((f) => f());
        return send(200, { ok: true });
      }
      if (parts[1] === "wait" && parts.length === 3 && req.method === "GET") {
        const id = parts[2];
        const take = () => {
          const d = drops.get(id);
          if (!d || d.until < now()) { send(410, { error: "Ran out" }); return true; }
          if (d.box) { drops.delete(id); send(200, { box: d.box }); return true; }
          return false;
        };
        if (take()) return;
        const d = drops.get(id)!;
        let done = false;
        const fire = () => { if (done) return; done = true; clearTimeout(t); d.wake.delete(fire); if (!take()) send(200, { wait: true }); };
        const t = setTimeout(fire, 25_000);
        d.wake.add(fire);
        res.on("close", () => { done = true; clearTimeout(t); d.wake.delete(fire); });
        return;
      }
      req.resume();
      send(404, { error: "Not found" });
    })().catch(() => send(400, { error: "Bad request" }));
    return true;
  }
  return { handle, close: () => clearInterval(timer) };
}
