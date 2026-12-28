// ─────────────────────────────────────────────────────────────────────────────
// PeerX Cloud records: notes, calendar events, passwords and authenticator
// codes. Each record is sealed on the phone or in the browser before it gets
// here; this server keeps opaque blobs, sizes and a change counter, and
// counts them toward the account's Cloud storage.
//
//   GET  /cloud/r/<kind>?since=<v>   changes after v (and the new cursor)
//   POST /cloud/r/<kind>             { id, ct }   put one (ct: base64)
//   POST /cloud/r/<kind>/delete      { id }       remove one (kept as a
//                                                 tombstone for 90 days so
//                                                 other devices hear of it)
// ─────────────────────────────────────────────────────────────────────────────

import { createHash } from "crypto";
import fs from "fs";
import { IncomingMessage, ServerResponse } from "http";
import path from "path";

export const RECORD_KINDS = ["notes", "cal", "pw", "auth"] as const;
export type RecordKind = (typeof RECORD_KINDS)[number];
type Rec = { ct: string; v: number; at: number; del?: true };
type Book = { v: number; kinds: Partial<Record<RecordKind, Record<string, Rec>>> };

export type RecordOpts = {
  root: string;
  who(req: IncomingMessage): string | null;
  online(): boolean;
  /** Adds (or, negative, frees) storage for an account; throws if it won't fit. */
  charge(id: string, delta: number): void;
  now?: () => number;
};

const MAX_CT = 512 * 1024;
const MAX_PER_KIND = 20_000;
const TOMBSTONE_MS = 90 * 86400_000;
const ID_RE = /^[A-Za-z0-9_-]{8,64}$/;

class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}

export function createRecords(opts: RecordOpts) {
  const now = opts.now ?? Date.now;
  const dir = path.join(opts.root, "records");
  const cache = new Map<string, Book>();
  const dirty = new Set<string>();
  const fileOf = (owner: string) => path.join(dir, createHash("sha256").update(owner).digest("hex").slice(0, 40) + ".json");

  function book(owner: string): Book {
    let b = cache.get(owner);
    if (b) return b;
    try {
      b = JSON.parse(fs.readFileSync(fileOf(owner), "utf8")) as Book;
    } catch (e: any) {
      if (e?.code !== "ENOENT") throw new Fail(503, "PeerX Cloud is offline right now");
      b = { v: 0, kinds: {} };
    }
    cache.set(owner, b);
    return b;
  }
  function flush() {
    for (const owner of dirty) {
      const b = cache.get(owner);
      if (!b) continue;
      try {
        fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
        const f = fileOf(owner);
        fs.writeFileSync(f + ".tmp", JSON.stringify(b), { mode: 0o600 });
        fs.renameSync(f + ".tmp", f);
      } catch {}
    }
    dirty.clear();
  }
  const timer = setInterval(flush, 1500);
  timer.unref();

  const sizeOf = (r?: Rec) => (r && !r.del ? r.ct.length : 0);

  function list(owner: string, kind: RecordKind, since: number) {
    const b = book(owner);
    const all = b.kinds[kind] ?? {};
    const t = now();
    const items: { id: string; ct?: string; v: number; del?: true }[] = [];
    for (const [id, r] of Object.entries(all)) {
      if (r.del && t - r.at > TOMBSTONE_MS) { delete all[id]; dirty.add(owner); continue; }
      if (r.v > since) items.push(r.del ? { id, v: r.v, del: true } : { id, ct: r.ct, v: r.v });
    }
    items.sort((a, b2) => a.v - b2.v);
    return { items, cursor: b.v };
  }

  function put(owner: string, kind: RecordKind, body: any) {
    const id = typeof body.id === "string" ? body.id : "";
    const ct = typeof body.ct === "string" ? body.ct : "";
    if (!ID_RE.test(id) || !ct || ct.length > MAX_CT || !/^[A-Za-z0-9+/=]+$/.test(ct)) throw new Fail(400, "Bad request");
    const b = book(owner);
    const all = (b.kinds[kind] ??= {});
    const old = all[id];
    if (!old && Object.keys(all).length >= MAX_PER_KIND) throw new Fail(403, "Too many");
    opts.charge(owner, ct.length - sizeOf(old));
    b.v++;
    all[id] = { ct, v: b.v, at: now() };
    dirty.add(owner);
    return { v: b.v };
  }

  function remove(owner: string, kind: RecordKind, body: any) {
    const id = typeof body.id === "string" ? body.id : "";
    if (!ID_RE.test(id)) throw new Fail(400, "Bad request");
    const b = book(owner);
    const all = (b.kinds[kind] ??= {});
    const old = all[id];
    if (old && !old.del) opts.charge(owner, -sizeOf(old));
    b.v++;
    all[id] = { ct: "", v: b.v, at: now(), del: true };
    dirty.add(owner);
    return { v: b.v };
  }

  function readBody(req: IncomingMessage): Promise<any> {
    return new Promise((resolve, reject) => {
      const chunks: Buffer[] = [];
      let n = 0;
      req.on("data", (c: Buffer) => {
        n += c.length;
        if (n > MAX_CT + 4096) { reject(new Fail(413, "Too big")); req.destroy(); return; }
        chunks.push(c);
      });
      req.on("end", () => { try { resolve(n ? JSON.parse(Buffer.concat(chunks).toString("utf8")) : {}); } catch { reject(new Fail(400, "Bad request")); } });
      req.on("error", reject);
    });
  }

  function handle(req: IncomingMessage, res: ServerResponse): boolean {
    const raw = req.url ?? "/";
    if (!raw.startsWith("/cloud/r/")) return false;
    const url = new URL(raw, "http://x");
    const parts = url.pathname.split("/").filter(Boolean); // ["cloud","r",kind,...]
    const send = (status: number, body: object) => {
      if (res.headersSent) return;
      res.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
      res.end(JSON.stringify(body));
    };
    const run = async () => {
      if (!opts.online()) { req.resume(); return send(503, { error: "PeerX Cloud is offline right now" }); }
      const me = opts.who(req);
      if (!me) { req.resume(); return send(401, { error: "Log in again" }); }
      const kind = parts[2] as RecordKind;
      if (!RECORD_KINDS.includes(kind)) { req.resume(); return send(404, { error: "Not found" }); }
      if (parts.length === 3 && req.method === "GET") return send(200, list(me, kind, Number(url.searchParams.get("since") ?? 0) || 0));
      if (parts.length === 3 && req.method === "POST") return send(200, put(me, kind, await readBody(req)));
      if (parts.length === 4 && parts[3] === "delete" && req.method === "POST") return send(200, remove(me, kind, await readBody(req)));
      req.resume();
      send(404, { error: "Not found" });
    };
    run().catch((e) => send(e instanceof Fail ? e.status : (e?.status ?? 500), { error: e instanceof Fail || e?.status ? e.message : "Something went wrong" }));
    return true;
  }

  return {
    handle,
    flush,
    /** An account was deleted: its records go too. */
    accountGone(owner: string) {
      cache.delete(owner);
      dirty.delete(owner);
      try { fs.rmSync(fileOf(owner), { force: true }); } catch {}
    },
    close() { clearInterval(timer); flush(); },
  };
}
