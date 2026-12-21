// Run: npm run build && node --test test/
const test = require("node:test");
const assert = require("node:assert");
const { PushLimiter } = require("../dist/pushLimit.js");

const msg = (i, from = "alice") => ({ messageId: `m${i}-${from}`, from });

test("five quick messages get five pushes", () => {
  const l = new PushLimiter(() => true);
  let pushed = 0;
  for (let i = 0; i < 5; i++) if (l.allow("phone", msg(i))) pushed++;
  assert.equal(pushed, 5);
});

test("the same message is never pushed twice", () => {
  const l = new PushLimiter(() => true);
  assert.equal(l.allow("phone", msg(1)), true);
  assert.equal(l.allow("phone", msg(1)), false);
  assert.equal(l.allow("phone", msg(1)), false);
});

test("a flood is capped, then one catch-up push for the newest", async () => {
  const sent = [];
  const l = new PushLimiter((d, e) => { sent.push(e.messageId); return true; },
    { windowMs: 60_000, perPhone: 30, perSender: 10, catchUpMs: 50 });
  let pushed = 0;
  for (let i = 0; i < 25; i++) if (l.allow("phone", msg(i))) pushed++;
  assert.equal(pushed, 10, "one sender is capped at 10 a minute");
  // Others still get through, up to the phone's cap.
  for (let i = 0; i < 25; i++) if (l.allow("phone", msg(i, "bob"))) pushed++;
  assert.equal(pushed, 20);
  await new Promise(r => setTimeout(r, 120));
  assert.deepEqual(sent, ["m24-bob"], "one catch-up push, for the newest held back");
});

test("the cap frees up after the window", () => {
  let t = 0;
  const l = new PushLimiter(() => true, { windowMs: 1000, perPhone: 30, perSender: 2, catchUpMs: 10_000 }, () => t);
  assert.equal(l.allow("p", msg(1)), true);
  assert.equal(l.allow("p", msg(2)), true);
  assert.equal(l.allow("p", msg(3)), false);
  t = 1500;
  assert.equal(l.allow("p", msg(4)), true);
});
