// ─────────────────────────────────────────────────────────────────────────────
// PeerX Relay Server, PeerZ
//
// Usernames, following, and an end-to-end encrypted feed: stories, posts,
// blogs and their likes and comments. Everything people write or upload arrives
// already encrypted by their phone and is stored as it came; this server never
// holds a key that opens it. What it does know is who follows whom, who liked
// what, and the public profile (username, name, bio, avatar).
//
// Set PEERZ=off to run a plain relay without any of this.
// ─────────────────────────────────────────────────────────────────────────────

import { createHmac, randomBytes, timingSafeEqual } from "crypto";
import fs from "fs";
import path from "path";
import { IncomingMessage, ServerResponse } from "http";
import { getPublicKey, getPushToken, removePushToken } from "./presence";
import { dataDir } from "./identity";

export const peerzEnabled = (process.env.PEERZ ?? "on").toLowerCase() !== "off";

const DIR       = process.env.PZ_DIR ?? path.join(dataDir, "peerz");
const BLOB_DIR  = path.join(DIR, "blobs");
const FILE      = path.join(DIR, "peerz.json");

const num = (v: string | undefined, d: number) => (v && Number.isFinite(Number(v)) ? Number(v) : d);
const MB = 1024 * 1024;

const MAX_USERS        = num(process.env.PZ_MAX_USERS, 200);
const USER_QUOTA       = num(process.env.PZ_USER_MB, 500) * MB;
const TOTAL_QUOTA      = num(process.env.PZ_TOTAL_MB, 8192) * MB;
const MAX_BLOB         = num(process.env.PZ_MAX_BLOB_MB, 150) * MB;
const MIN_FREE_DISK    = num(process.env.PZ_MIN_FREE_MB, 1024) * MB;
const STORY_MS         = 24 * 3600 * 1000;
const MAX_ITEMS        = 2000;   // per person
const MAX_COMMENTS     = 500;    // per item
const MAX_META         = 16 * 1024;
const MAX_JSON         = 512 * 1024;
const TOKEN_MS         = 12 * 3600 * 1000;

type User = {
  username: string; name: string; bio: string; avatar: string;
  following: Record<string, "req" | "ok">;
  blocked: string[];
};
type Comment = { id: string; by: string; at: number; data: string; parent: string; likes: string[] };
type Item = {
  id: string; owner: string; kind: "story" | "post" | "blog"; at: number; kv: number;
  meta: string; blobs: string[]; edited?: boolean;
  likes: string[]; comments: Comment[];
  views: string[]; reacts: Record<string, string>;
};
type Blob = { owner: string; size: number; at: number; expires: number; to: string[] | null; item?: string };
type State = {
  users: Record<string, User>;
  items: Record<string, Item>;
  blobs: Record<string, Blob>;
  keys: Record<string, Record<string, string>>;   // owner -> follower -> wrapped keys
  /** Deleted accounts, so their friends' phones clear them too. */
  gone: Record<string, { at: number; to: string[] }>;
};

let state: State = { users: {}, items: {}, blobs: {}, keys: {}, gone: {} };
let dirty = false;

function load(): void {
  if (!peerzEnabled) return;
  fs.mkdirSync(BLOB_DIR, { recursive: true });
  try {
    state = { ...state, ...JSON.parse(fs.readFileSync(FILE, "utf8")) };
  } catch (err: any) {
    // A damaged file must not be overwritten by an empty one.
    if (err?.code !== "ENOENT") throw new Error(`PeerZ data is unreadable: ${FILE}`);
  }
  setInterval(flushPeerz, 3_000).unref();
  setInterval(purge, 10 * 60_000).unref();
  purge();
  makeFriends();
  // Data older versions kept and this one doesn't.
  delete (state as any).reports;
  for (const u of Object.values(state.users)) delete (u as any).created;
  for (const id of Object.keys(state.users)) forgetPhoneToken(id);
  changed();
}

export const isPeerzUser = (id: string): boolean => Object.prototype.hasOwnProperty.call(state.users, id);

/** Drops a notification token that is the phone's own (and so also PeerX's). */
function forgetPhoneToken(id: string): void {
  const t = getPushToken(id);
  if (t && !t.startsWith("topic:")) removePushToken(id);
}

export function flushPeerz(): void {
  if (!dirty) return;
  dirty = false;
  try {
    fs.mkdirSync(DIR, { recursive: true });
    const tmp = `${FILE}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(state), { mode: 0o600 });
    fs.renameSync(tmp, FILE);
  } catch {
    dirty = true;
  }
}

const changed = () => { dirty = true; };

function dropBlob(id: string): void {
  if (!state.blobs[id]) return;
  delete state.blobs[id];
  try { fs.unlinkSync(path.join(BLOB_DIR, id)); } catch {}
  changed();
}

function dropItem(id: string): void {
  const it = state.items[id];
  if (!it) return;
  for (const b of it.blobs) dropBlob(b);
  delete state.items[id];
  changed();
}

function purge(): void {
  const now = Date.now();
  for (const [id, g] of Object.entries(state.gone)) {
    if (now - g.at > 90 * 24 * 3600 * 1000) { delete state.gone[id]; changed(); }
  }
  for (const it of Object.values(state.items)) {
    if (it.kind === "story" && now - it.at > STORY_MS) dropItem(it.id);
  }
  for (const [id, b] of Object.entries(state.blobs)) {
    // Chat files run out; a file never attached to anything goes after a day.
    if ((b.expires && now > b.expires) || (b.to === null && !b.item && now - b.at > STORY_MS)) dropBlob(id);
  }
  // Files on disk that nothing knows about (an upload cut off by a restart).
  try {
    for (const f of fs.readdirSync(BLOB_DIR)) {
      if (state.blobs[f]) continue;
      const p = path.join(BLOB_DIR, f);
      if (now - fs.statSync(p).mtimeMs > 3600_000) fs.unlinkSync(p);
    }
  } catch {}
}

// ─── Tokens ──────────────────────────────────────────────────────────────────
// Given to a phone after it has proved its key on the WebSocket, and used on
// the HTTP requests below. A restart makes a new secret; phones just get a new
// token when they reconnect.

const secret = randomBytes(32);
const sign = (text: string) => createHmac("sha256", secret).update(text).digest("base64url");

export function peerzToken(deviceId: string): string {
  const body = `${Buffer.from(deviceId).toString("base64url")}.${Date.now() + TOKEN_MS}`;
  return `${body}.${sign(body)}`;
}

export function who(req: IncomingMessage): string | null {
  const h = req.headers.authorization ?? "";
  if (!h.startsWith("Bearer ")) return null;
  const [id, exp, mac] = h.slice(7).split(".");
  if (!id || !exp || !mac) return null;
  const want = Buffer.from(sign(`${id}.${exp}`));
  const got = Buffer.from(mac);
  if (want.length !== got.length || !timingSafeEqual(want, got) || Number(exp) < Date.now()) return null;
  return Buffer.from(id, "base64url").toString("utf8");
}

// ─── Small helpers ───────────────────────────────────────────────────────────

const hits = new Map<string, { n: number; from: number }>();
function limited(key: string, max: number): boolean {
  const now = Date.now();
  const h = hits.get(key);
  if (!h || now - h.from > 60_000) { hits.set(key, { n: 1, from: now }); return false; }
  h.n++;
  return h.n > max;
}

class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}

const str = (v: unknown, max: number): string => (typeof v === "string" ? v.slice(0, max) : "");
const ID = /^[A-Za-z0-9_\-]{6,64}$/;
const USERNAME = /^[a-z0-9_.]{3,20}$/;
const RESERVED = new Set(["admin", "administrator", "peerx", "peerz", "peery", "support", "help", "official", "system", "root", "server", "moderator", "mistyoz", "security", "staff", "team"]);

const user = (id: string): User | undefined => (Object.prototype.hasOwnProperty.call(state.users, id) ? state.users[id] : undefined);
const item = (id: string): Item | undefined => (Object.prototype.hasOwnProperty.call(state.items, id) ? state.items[id] : undefined);

const blockedEither = (a: string, b: string) => !!(user(a)?.blocked.includes(b) || user(b)?.blocked.includes(a));
const follows = (a: string, b: string) => user(a)?.following[b] === "ok" && !blockedEither(a, b);
const canSee = (viewer: string, owner: string) => viewer === owner || follows(viewer, owner);

function followersOf(id: string): string[] {
  return Object.keys(state.users).filter((u) => state.users[u].following[id] === "ok");
}
const followingOf = (id: string) => Object.entries(user(id)?.following ?? {}).filter(([, s]) => s === "ok").map(([k]) => k);
const requestsTo = (id: string) => Object.keys(state.users).filter((u) => state.users[u].following[id] === "req");

function usedBy(id: string): number {
  let n = 0;
  for (const b of Object.values(state.blobs)) if (b.owner === id) n += b.size;
  return n;
}
function usedTotal(): number {
  let n = 0;
  for (const b of Object.values(state.blobs)) n += b.size;
  return n;
}

/** What anyone may know about a person. */
function card(id: string, viewer: string) {
  const u = user(id);
  if (!u) return null;
  return {
    id, username: u.username, name: u.name, bio: u.bio, avatar: u.avatar, key: getPublicKey(id) ?? "",
    followers: followersOf(id).length, following: followingOf(id).length,
    posts: Object.values(state.items).filter((i) => i.owner === id && i.kind === "post").length,
    mine: user(viewer)?.following[id] ?? "",     // do I follow them
    theirs: u.following[viewer] ?? "",           // do they follow me
  };
}

function cards(ids: Iterable<string>, viewer: string) {
  const out: Record<string, unknown> = {};
  for (const id of new Set(ids)) {
    const c = card(id, viewer);
    if (c) out[id] = c;
  }
  return out;
}

function befriend(a: string, b: string): void {
  const x = user(a), y = user(b);
  if (!x || !y) return;
  x.following[b] = "ok";
  y.following[a] = "ok";
}

/** Follows from before PeerZ was friends: anyone already connected one way (or
 *  asking both ways) is connected both ways. Safe to run every start. */
function makeFriends(): void {
  for (const [id, u] of Object.entries(state.users)) {
    for (const [other, how] of Object.entries(u.following)) {
      const t = user(other);
      if (!t || blockedEither(id, other)) continue;
      if (how === "ok" || t.following[id] === "ok" || t.following[id] === "req") befriend(id, other);
    }
  }
}

// ─── What a person can do ────────────────────────────────────────────────────

function saveProfile(me: string, body: any): object {
  const username = str(body.username, 40).trim().toLowerCase();
  let u = user(me);
  if (!u && Object.keys(state.users).length >= MAX_USERS) throw new Fail(403, "PeerZ is full on this server");
  if (username && username !== u?.username) {
    if (!USERNAME.test(username)) throw new Fail(400, "Use 3 to 20 letters, numbers, dots or underscores");
    if (RESERVED.has(username)) throw new Fail(409, "That name is taken");
    if (Object.entries(state.users).some(([id, x]) => id !== me && x.username === username)) throw new Fail(409, "That name is taken");
  }
  if (!u) {
    if (!username) throw new Fail(400, "Pick a username");
    u = state.users[me] = { username, name: "", bio: "", avatar: "", following: {}, blocked: [] };
    delete state.gone[me];
    forgetPhoneToken(me);
  }
  if (username) u.username = username;
  if (typeof body.name === "string") u.name = str(body.name, 24).trim();
  if (typeof body.bio === "string") u.bio = str(body.bio, 150).trim();
  if (typeof body.avatar === "string") u.avatar = str(body.avatar, 600);
  changed();
  return { me: card(me, me) };
}

function myself(me: string): object {
  const u = user(me);
  if (!u) return { me: null };
  const followers = followersOf(me), following = followingOf(me), requests = requestsTo(me);
  const sent = Object.entries(u.following).filter(([, s]) => s === "req").map(([k]) => k);
  const keys: Record<string, string> = {};
  for (const id of [me, ...following]) {
    const k = state.keys[id]?.[me];
    if (k) keys[id] = k;
  }
  return {
    me: card(me, me), followers, following, requests, sent, blocked: u.blocked, keys,
    // Followers who have no key from me yet (approved while I was away).
    needKeys: followers.filter((f) => !state.keys[me]?.[f]),
    used: usedBy(me), quota: USER_QUOTA,
    gone: Object.entries(state.gone).filter(([, g]) => g.to.includes(me)).map(([id]) => id),
    people: cards([...followers, ...following, ...requests, ...sent, ...u.blocked], me),
  };
}

function act(me: string, body: any): object {
  const a = str(body.a, 16), id = str(body.id, 64);
  const u = user(me);
  if (!u) throw new Fail(403, "Set up PeerZ first");
  const t = user(id);
  if (!t || id === me) throw new Fail(404, "Nobody there");
  switch (a) {
    // PeerZ is friends: one asks ("follow"), the other accepts, and both are
    // connected. The words on the wire are the old ones so older apps keep working.
    case "follow":
      if (blockedEither(me, id)) throw new Fail(404, "Nobody there");
      if (limited(`follow:${me}`, 30)) throw new Fail(429, "Slow down a little");
      if (t.following[me] === "req" || t.following[me] === "ok") befriend(me, id); // they had asked already
      else if (u.following[id] !== "ok") u.following[id] = "req";
      break;
    case "approve":
      if (t.following[me] === "ok") break;
      if (t.following[me] !== "req") throw new Fail(409, "No request from them");
      befriend(me, id);
      break;
    case "decline":
      if (t.following[me] === "req") delete t.following[me];
      break;
    case "unfollow":
    case "remove": {
      // Ending a friendship ends it both ways; otherwise only a request goes.
      if (u.following[id] === "ok" || t.following[me] === "ok") {
        delete u.following[id];
        delete t.following[me];
        delete state.keys[id]?.[me];
        delete state.keys[me]?.[id];
      } else if (a === "unfollow") {
        delete u.following[id];
      } else {
        delete t.following[me];
      }
      break;
    }
    case "block":
      if (!u.blocked.includes(id)) u.blocked.push(id);
      delete u.following[id];
      delete t.following[me];
      delete state.keys[me]?.[id];
      delete state.keys[id]?.[me];
      break;
    case "unblock":
      u.blocked = u.blocked.filter((x) => x !== id);
      break;
    case "report":
      // Kept nowhere: this server collects nothing it doesn't need.
      break;
    default:
      throw new Fail(400, "Unknown action");
  }
  changed();
  return { person: card(id, me) };
}

/** Everyone, filtered by what has been typed, fifty at a time. */
function search(me: string, q: string, offset: number): object {
  if (limited(`search:${me}`, 120)) throw new Fail(429, "Slow down a little");
  const s = q.trim().toLowerCase().replace(/^@/, "").slice(0, 40);
  const from = Number.isInteger(offset) && offset > 0 ? offset : 0;
  const found = Object.entries(state.users)
    .filter(([id, u]) => id !== me && u.username && !blockedEither(me, id) && (!s || u.username.includes(s) || u.name.toLowerCase().includes(s)))
    .sort(([, a], [, b]) => (s ? Number(b.username.startsWith(s)) - Number(a.username.startsWith(s)) : 0) || a.username.localeCompare(b.username));
  return { people: found.slice(from, from + 50).map(([id]) => card(id, me)), more: found.length > from + 50 };
}

/** People followed by people I follow. */
function suggest(me: string): object {
  const u = user(me);
  if (!u) return { people: [] };
  const via = new Map<string, string[]>();
  for (const f of followingOf(me)) {
    for (const g of followingOf(f)) {
      if (g === me || u.following[g] || blockedEither(me, g)) continue;
      via.set(g, [...(via.get(g) ?? []), f]);
    }
  }
  const top = [...via.entries()].sort((a, b) => b[1].length - a[1].length).slice(0, 15);
  return { people: top.map(([id, by]) => ({ ...card(id, me)!, via: by.slice(0, 3).map((x) => user(x)?.username ?? "") })) };
}

function person(me: string, id: string): object {
  const c = card(id, me);
  if (!c || blockedEither(me, id) && !user(me)?.blocked.includes(id)) throw new Fail(404, "Nobody there");
  if (!canSee(me, id)) return { person: c };
  const followers = followersOf(id), following = followingOf(id);
  return { person: c, followers, following, people: cards([...followers, ...following], me) };
}

function setKeys(me: string, body: any): object {
  if (!user(me)) throw new Fail(403, "Set up PeerZ first");
  const bundles = body.bundles ?? {};
  const mine = (state.keys[me] ??= {});
  for (const [follower, data] of Object.entries(bundles)) {
    // Followers, and myself: my own copy lets a new phone read what I put up.
    if ((follower === me || follows(follower, me)) && typeof data === "string" && data.length <= 8192) mine[follower] = data;
  }
  changed();
  return { ok: true };
}

function putItem(me: string, body: any): object {
  if (!user(me)) throw new Fail(403, "Set up PeerZ first");
  const id = str(body.id, 64), kind = str(body.kind, 8), meta = str(body.meta, MAX_META + 1);
  if (!ID.test(id) || !["story", "post", "blog"].includes(kind) || !meta || meta.length > MAX_META) throw new Fail(400, "Bad item");
  const old = item(id);
  if (old) {
    // Editing the words of something already up.
    if (old.owner !== me) throw new Fail(403, "Not yours");
    old.meta = meta;
    old.kv = Math.max(1, Math.floor(Number(body.kv) || old.kv));
    old.edited = true;
    changed();
    return { ok: true };
  }
  if (Object.values(state.items).filter((i) => i.owner === me).length >= MAX_ITEMS) throw new Fail(403, "Too many posts");
  const blobs: string[] = Array.isArray(body.blobs) ? body.blobs.slice(0, 10).map(String) : [];
  for (const b of blobs) {
    const blob = state.blobs[b];
    if (!blob || blob.owner !== me || blob.to !== null || blob.item) throw new Fail(400, "Unknown file");
  }
  for (const b of blobs) {
    state.blobs[b].item = id;
    state.blobs[b].expires = kind === "story" ? Date.now() + STORY_MS : 0;
  }
  state.items[id] = {
    id, owner: me, kind: kind as Item["kind"], at: Date.now(), kv: Math.max(1, Math.floor(Number(body.kv) || 1)),
    meta, blobs, likes: [], comments: [], views: [], reacts: {},
  };
  changed();
  return { ok: true, at: state.items[id].at };
}

function deleteItem(me: string, body: any): object {
  const it = item(str(body.id, 64));
  if (it && it.owner === me) dropItem(it.id);
  return { ok: true };
}

/** An item as [viewer] may see it: viewers of a story are the owner's to know. */
function view(it: Item, viewer: string) {
  const own = it.owner === viewer;
  const hide = (id: string) => blockedEither(viewer, id);
  return {
    ...it,
    likes: it.likes.filter((x) => !hide(x)),
    comments: it.comments.filter((c) => !hide(c.by)).map((c) => ({ ...c, likes: c.likes.filter((x) => !hide(x)) })),
    views: own ? it.views : it.views.filter((x) => x === viewer),
    reacts: own ? it.reacts : (it.reacts[viewer] ? { [viewer]: it.reacts[viewer] } : {}),
  };
}

function feed(me: string): object {
  if (!user(me)) return { items: [] };
  purge();
  const items = Object.values(state.items).filter((i) => canSee(me, i.owner)).map((i) => view(i, me));
  const seen = new Set<string>();
  for (const i of items) {
    seen.add(i.owner);
    for (const x of i.likes) seen.add(x);
    for (const c of i.comments) seen.add(c.by);
    for (const x of i.views) seen.add(x);
  }
  return { items, people: cards(seen, me) };
}

function op(me: string, body: any): object {
  if (!user(me)) throw new Fail(403, "Set up PeerZ first");
  const it = item(str(body.item, 64));
  if (!it || !canSee(me, it.owner)) throw new Fail(404, "That's gone");
  const kind = str(body.op, 12), cid = str(body.cid, 64);
  const set = (list: string[], on: boolean) => {
    const i = list.indexOf(me);
    if (on && i < 0) list.push(me);
    if (!on && i >= 0) list.splice(i, 1);
  };
  switch (kind) {
    case "like":    set(it.likes, true); break;
    case "unlike":  set(it.likes, false); break;
    case "view":    if (it.owner !== me) set(it.views, true); break;
    case "react": {
      if (it.owner === me) break;
      const e = str(body.emoji, 8);
      if (e) { it.reacts[me] = e; set(it.views, true); } else delete it.reacts[me];
      break;
    }
    case "comment": {
      const data = str(body.data, 6000), parent = str(body.parent, 64);
      if (!ID.test(cid) || !data) throw new Fail(400, "Bad comment");
      if (limited(`comment:${me}`, 60)) throw new Fail(429, "Slow down a little");
      if (it.comments.length >= MAX_COMMENTS) throw new Fail(403, "This thread is full");
      if (!it.comments.some((c) => c.id === cid)) {
        it.comments.push({ id: cid, by: me, at: Date.now(), data, parent: it.comments.some((c) => c.id === parent) ? parent : "", likes: [] });
      }
      break;
    }
    case "uncomment": {
      const c = it.comments.find((x) => x.id === cid);
      if (!c) break;
      if (c.by !== me && it.owner !== me) throw new Fail(403, "Not yours");
      // The reply and everything under it.
      const gone = new Set([c.id]);
      for (let grew = true; grew;) {
        grew = false;
        for (const x of it.comments) if (x.parent && gone.has(x.parent) && !gone.has(x.id)) { gone.add(x.id); grew = true; }
      }
      it.comments = it.comments.filter((x) => !gone.has(x.id));
      break;
    }
    case "clike":
    case "cunlike": {
      const c = it.comments.find((x) => x.id === cid);
      if (c) set(c.likes, kind === "clike");
      break;
    }
    default:
      throw new Fail(400, "Unknown action");
  }
  changed();
  return { item: view(it, me), people: cards([it.owner, ...it.likes, ...it.comments.map((c) => c.by)], me) };
}

function deleteAccount(me: string): object {
  // Everyone who had anything to do with me is told to clear me away.
  const knew = new Set<string>(Object.keys(user(me)?.following ?? {}));
  for (const [id, u] of Object.entries(state.users)) if (u.following[me]) knew.add(id);
  knew.delete(me);
  if (user(me)) state.gone[me] = { at: Date.now(), to: [...knew] };
  removePushToken(me);
  for (const it of Object.values(state.items)) {
    if (it.owner === me) { dropItem(it.id); continue; }
    it.likes = it.likes.filter((x) => x !== me);
    it.comments = it.comments.filter((c) => c.by !== me);
    for (const c of it.comments) c.likes = c.likes.filter((x) => x !== me);
    it.views = it.views.filter((x) => x !== me);
    delete it.reacts[me];
  }
  for (const [id, b] of Object.entries(state.blobs)) if (b.owner === me) dropBlob(id);
  delete state.users[me];
  delete state.keys[me];
  for (const u of Object.values(state.users)) delete u.following[me];
  for (const k of Object.values(state.keys)) delete k[me];
  changed();
  return { ok: true };
}

// ─── Files ───────────────────────────────────────────────────────────────────

const uploading = new Map<string, number>(); // bytes on their way in, per person

function freeDisk(): number {
  try {
    const s = fs.statfsSync(BLOB_DIR);
    return s.bavail * s.bsize;
  } catch {
    return Number.MAX_SAFE_INTEGER; // an old Node without statfs: quotas still apply
  }
}

function upload(me: string, req: IncomingMessage, url: URL, res: ServerResponse): void {
  const size = Number(req.headers["content-length"] ?? "0");
  const refuse = (status: number, message: string) => {
    res.writeHead(status, { "Content-Type": "application/json", Connection: "close" });
    res.end(JSON.stringify({ error: message }), () => req.destroy());
  };
  if (!user(me)) return refuse(403, "Set up PeerZ first");
  if (!size || size > MAX_BLOB) return refuse(413, "That file is too big");
  const pending = uploading.get(me) ?? 0;
  if (usedBy(me) + pending + size > USER_QUOTA) return refuse(403, "Your PeerZ storage is full. Delete some posts");
  let inFlight = 0;
  for (const n of uploading.values()) inFlight += n;
  if (usedTotal() + inFlight + size > TOTAL_QUOTA || freeDisk() - size < MIN_FREE_DISK) return refuse(507, "The server is out of space");
  if (limited(`blob:${me}`, 120)) return refuse(429, "Slow down a little");

  const toParam = url.searchParams.get("to");
  const to = toParam ? toParam.split(",").filter((x) => ID.test(x)).slice(0, 50) : null;
  const days = Math.min(30, Math.max(1, Number(url.searchParams.get("days") ?? "7") || 7));
  const id = randomBytes(18).toString("base64url");
  const file = path.join(BLOB_DIR, id);
  const out = fs.createWriteStream(file, { mode: 0o600 });
  uploading.set(me, pending + size);
  let got = 0, done = false;
  const finish = (ok: boolean, status = 400, message = "Upload failed") => {
    if (done) return;
    done = true;
    uploading.set(me, Math.max(0, (uploading.get(me) ?? size) - size));
    if (!ok) {
      out.destroy();
      try { fs.unlinkSync(file); } catch {}
      if (!res.headersSent) refuse(status, message);
      return;
    }
    state.blobs[id] = { owner: me, size: got, at: Date.now(), expires: to ? Date.now() + days * 86400_000 : 0, to };
    changed();
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ id }));
  };
  req.on("data", (chunk: Buffer) => {
    got += chunk.length;
    if (got > size) finish(false, 413, "That file is too big");
  });
  req.on("aborted", () => finish(false));
  req.on("error", () => finish(false));
  out.on("error", () => finish(false, 507, "The server could not save that"));
  out.on("finish", () => finish(got === size));
  req.pipe(out);
}

function download(me: string, id: string, req: IncomingMessage, res: ServerResponse): void {
  const b = Object.prototype.hasOwnProperty.call(state.blobs, id) ? state.blobs[id] : undefined;
  const allowed = b && (b.owner === me || (b.to ? b.to.includes(me) && !blockedEither(me, b.owner) : follows(me, b.owner)));
  if (!allowed) { res.writeHead(404); res.end(); return; }
  const file = path.join(BLOB_DIR, id);
  const range = /^bytes=(\d+)-$/.exec(req.headers.range ?? "");
  const from = range ? Number(range[1]) : 0;
  if (from >= b!.size) { res.writeHead(416, { "Content-Range": `bytes */${b!.size}` }); res.end(); return; }
  const stream = fs.createReadStream(file, { start: from });
  stream.on("error", () => { if (!res.headersSent) res.writeHead(404); res.end(); });
  stream.on("open", () => {
    const head: Record<string, string | number> = { "Content-Type": "application/octet-stream", "Content-Length": b!.size - from, "Accept-Ranges": "bytes" };
    if (from > 0) head["Content-Range"] = `bytes ${from}-${b!.size - 1}/${b!.size}`;
    res.writeHead(from > 0 ? 206 : 200, head);
    stream.pipe(res);
  });
  res.on("close", () => stream.destroy());
}

// ─── Routing ─────────────────────────────────────────────────────────────────

function readJson(req: IncomingMessage): Promise<any> {
  return new Promise((resolve, reject) => {
    let size = 0;
    const parts: Buffer[] = [];
    req.on("data", (c: Buffer) => {
      size += c.length;
      if (size > MAX_JSON) { reject(new Fail(413, "Too big")); req.destroy(); return; }
      parts.push(c);
    });
    req.on("end", () => {
      try {
        const j = parts.length ? JSON.parse(Buffer.concat(parts).toString("utf8")) : {};
        resolve(j && typeof j === "object" ? j : {});
      } catch {
        reject(new Fail(400, "Bad request"));
      }
    });
    req.on("error", reject);
  });
}

/** Handles a request under /pz/. False if it isn't one of ours. */
export function handlePeerz(req: IncomingMessage, res: ServerResponse): boolean {
  const raw = req.url ?? "/";
  if (!peerzEnabled || !raw.startsWith("/pz/")) return false;
  const reply = (status: number, body: object) => {
    if (res.headersSent) return;
    res.writeHead(status, { "Content-Type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const me = who(req);
  if (!me) { reply(401, { error: "Sign in again" }); return true; }
  if (limited(`all:${me}`, 600)) { reply(429, { error: "Slow down a little" }); return true; }

  const url = new URL(raw, "http://x");
  const p = url.pathname;
  const q = (k: string) => url.searchParams.get(k) ?? "";
  const run = async () => {
    if (req.method === "GET") {
      if (p.startsWith("/pz/blob/")) return download(me, p.slice(9), req, res);
      if (p === "/pz/me") return reply(200, myself(me));
      if (p === "/pz/feed") return reply(200, feed(me));
      if (p === "/pz/search") return reply(200, search(me, q("q"), Number(q("o"))));
      if (p === "/pz/suggest") return reply(200, suggest(me));
      if (p === "/pz/user") return reply(200, person(me, q("id")));
      if (p === "/pz/check") {
        if (limited(`check:${me}`, 120)) throw new Fail(429, "Slow down a little");
        const name = q("u").trim().toLowerCase();
        const taken = RESERVED.has(name) || Object.entries(state.users).some(([id, u]) => id !== me && u.username === name);
        return reply(200, { valid: USERNAME.test(name), free: USERNAME.test(name) && !taken });
      }
    }
    if (req.method === "POST") {
      if (p === "/pz/blob") return upload(me, req, url, res);
      const body = await readJson(req);
      if (p === "/pz/me") return reply(200, saveProfile(me, body));
      if (p === "/pz/act") return reply(200, act(me, body));
      if (p === "/pz/keys") return reply(200, setKeys(me, body));
      if (p === "/pz/item") return reply(200, putItem(me, body));
      if (p === "/pz/item/delete") return reply(200, deleteItem(me, body));
      if (p === "/pz/op") return reply(200, op(me, body));
      if (p === "/pz/delete") return reply(200, deleteAccount(me));
    }
    reply(404, { error: "Not found" });
  };
  run().catch((err) => {
    if (err instanceof Fail) return reply(err.status, { error: err.message });
    console.error("PeerZ request failed", err);
    reply(500, { error: "The server had a problem" });
  });
  return true;
}

load();
