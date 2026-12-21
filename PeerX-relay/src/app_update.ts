// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, app updates
//
// Hands the newest Android build to signed-in phones. Publishing is just two
// files in <state dir>/app/: latest.json and PeerX.apk (deploy/publish-app.sh
// puts them there). With neither, there is nothing to offer.
// ─────────────────────────────────────────────────────────────────────────────

import fs from "fs";
import path from "path";
import { IncomingMessage, ServerResponse } from "http";
import { dataDir } from "./identity";

const DIR = process.env.APP_DIR ?? path.join(dataDir, "app");

/** Handles a request under /app/. False if it isn't one of ours. */
export function handleAppUpdate(req: IncomingMessage, res: ServerResponse): boolean {
  const url = req.url ?? "/";
  if (!url.startsWith("/app/")) return false;
  const end = (status: number) => { res.writeHead(status); res.end(); };
  // Open to anyone: it's the app itself (its code is public) and its version,
  // nothing about anyone. Phones check it in the background, signed in or not.
  if (req.method !== "GET") { end(405); return true; }

  if (url === "/app/latest") {
    fs.readFile(path.join(DIR, "latest.json"), "utf8", (err, text) => {
      if (err) return end(404);
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(text);
    });
    return true;
  }

  if (url === "/app/apk") {
    const file = path.join(DIR, "PeerX.apk");
    fs.stat(file, (err, stat) => {
      if (err || !stat.isFile()) return end(404);
      // A dropped download carries on where it stopped.
      const range = /^bytes=(\d+)-$/.exec(req.headers.range ?? "");
      const from = range ? Number(range[1]) : 0;
      if (from >= stat.size) { res.writeHead(416, { "Content-Range": `bytes */${stat.size}` }); res.end(); return; }
      const head: Record<string, string | number> = { "Content-Type": "application/vnd.android.package-archive", "Content-Length": stat.size - from, "Accept-Ranges": "bytes" };
      if (from > 0) head["Content-Range"] = `bytes ${from}-${stat.size - 1}/${stat.size}`;
      const stream = fs.createReadStream(file, { start: from });
      stream.on("error", () => res.destroy());
      res.writeHead(from > 0 ? 206 : 200, head);
      stream.pipe(res);
      res.on("close", () => stream.destroy());
    });
    return true;
  }

  end(404);
  return true;
}
