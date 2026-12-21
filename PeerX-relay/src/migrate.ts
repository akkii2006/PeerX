// Operator command: tell phones this server is moving, or add a backup.
//
//   node dist/migrate.js show-key
//   node dist/migrate.js replace wss://new.example.com [--new-key <key>]
//   node dist/migrate.js backup  wss://extra.example.com [--new-key <key>]
//   node dist/migrate.js alias   wss://other.example.com   (same server, another way in)
//   node dist/migrate.js alias-clear
//   node dist/migrate.js status
//   node dist/migrate.js clear
//
// Run it on the relay machine with the same STATE_FILE as the service, e.g.
//   STATE_FILE=/var/lib/peerx-relay/state.json node dist/migrate.js status
// --new-key is the long-term key of the NEW server (run show-key there). Leave
// it out when the new address reaches this same server.

import { serverId } from "./identity";
import { clearAlias, clearNotice, currentAlias, noticeFile, refreshAlias, refreshNotice, currentNotice, writeAlias, writeNotice } from "./migration";

const [cmd, address, ...rest] = process.argv.slice(2);

function usage(): never {
  console.log(
    "usage:\n" +
    "  migrate show-key\n" +
    "  migrate replace <wss://address> [--new-key <key>]\n" +
    "  migrate backup  <wss://address> [--new-key <key>]\n" +
    "  migrate status\n" +
    "  migrate clear",
  );
  process.exit(1);
}

switch (cmd) {
  case "alias": {
    if (!address) usage();
    try {
      const n = writeAlias(address);
      console.log(`This server also lives at ${JSON.parse(n.payload).u}. Phones learn it within about 10 seconds.`);
    } catch (err: any) {
      console.error("error:", err.message);
      process.exit(1);
    }
    break;
  }
  case "alias-clear":
    clearAlias();
    console.log("Alias notice cleared.");
    break;
  case "show-key":
    console.log(serverId);
    break;
  case "replace":
  case "backup": {
    if (!address) usage();
    const i = rest.indexOf("--new-key");
    const newKey = i >= 0 ? rest[i + 1] : undefined;
    try {
      const n = writeNotice(cmd, address, newKey);
      console.log(`${cmd === "replace" ? "Replace default with" : "Add backup"} ${JSON.parse(n.payload).u}`);
      console.log(`Saved to ${noticeFile}. The running server sends it to phones within about 10 seconds.`);
    } catch (err: any) {
      console.error("error:", err.message);
      process.exit(1);
    }
    break;
  }
  case "status": {
    refreshAlias();
    const al = currentAlias();
    if (al) console.log(`Also lives at ${JSON.parse(al.payload).u}`);
    refreshNotice();
    const n = currentNotice();
    if (!n) console.log("No notice is active.");
    else {
      const p = JSON.parse(n.payload);
      console.log(`${p.m === "replace" ? "Replace default with" : "Add backup"} ${p.u}`);
      console.log(`sent ${new Date(p.v * 1000).toISOString()}, new server key ${p.k}`);
    }
    break;
  }
  case "clear":
    clearNotice();
    console.log("Notice removed. Phones that already applied it keep the change.");
    break;
  default:
    usage();
}
