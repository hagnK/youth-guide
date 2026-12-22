// Run with `npm run test:emulator`. Needs Java; never touches a real project.
import assert from "node:assert/strict";
import test from "node:test";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import {
  AlarmError,
  ALARMS,
  clearAlarms,
  getAlarms,
  INBOX,
  MAX_ALARM_POLICIES,
  sendDueAlarms,
  setAlarm,
  fidKey,
} from "../../lib/alarms.js";
import {
  changeReview,
  createReview,
  LIMITS,
  listReviews,
  LOCK_MS,
  PAGE_SIZE,
  parseCursor,
  REVIEW_LIMITS,
  ReviewError,
  REVIEWS,
} from "../../lib/reviews.js";

const host = process.env.FIRESTORE_EMULATOR_HOST;
assert.ok(host, "Firestore 에뮬레이터에서만 실행할 수 있습니다.");
const projectId = "demo-youth-guide";
initializeApp({ projectId });
const db = getFirestore();

const rest = (path) =>
  fetch(`http://${host}/v1/projects/${projectId}/databases/(default)/documents/${path}`);

let counter = 0;
const newId = () => `review-${String(++counter).padStart(12, "0")}`;
const code = (expected) => (error) => error instanceof ReviewError && error.code === expected;
const create = (policyId, { body = "도움이 된 정책이에요", pin = "1234", uid = "u1", day = "20261210", at } = {}) =>
  createReview(db, { action: "create", id: newId(), policyId, body, pin }, uid, day, at);

test("rules keep reviews, limits and alarms away from clients", async () => {
  await create("RULES");
  for (const path of [`${REVIEWS}/any`, `${REVIEW_LIMITS}/any`, `${ALARMS}/any`]) {
    assert.equal((await rest(path)).status, 403, path);
  }
});

test("reviews are listed newest first, 20 at a time, without PIN data", async () => {
  const base = Date.UTC(2026, 10, 1);
  for (let i = 0; i < 25; i++) {
    await create("PAGED", { body: `후기 ${i}번`, uid: `pager-${i}`, day: "20261101", at: base + i * 1000 });
  }
  // Same time as the newest one: the id breaks the tie, and none is skipped.
  await create("PAGED", { body: "같은 시각 후기", uid: "pager-x", day: "20261101", at: base + 24_000 });
  await create("OTHER", { day: "20261101" });

  const first = await listReviews(db, "PAGED", null);
  assert.equal(first.reviews.length, PAGE_SIZE);
  assert.ok(first.nextCursor);
  const second = await listReviews(db, "PAGED", parseCursor(first.nextCursor));
  assert.equal(second.nextCursor, null);
  const all = [...first.reviews, ...second.reviews];
  assert.equal(new Set(all.map((review) => review.id)).size, 26);
  assert.equal(all.at(-1).body, "후기 0번");
  assert.ok(all.every((review) => review.policyId === "PAGED"));
  assert.deepEqual(Object.keys(all[0]).sort(), ["body", "createdAt", "id", "policyId", "updatedAt", "version"]);
});

test("only the PIN edits or deletes, and five wrong PINs lock for five minutes", async () => {
  const now = Date.UTC(2026, 11, 10, 3);
  const review = await create("PIN", { body: "처음 쓴 후기예요", pin: "4821", at: now });
  const stored = (await db.collection(REVIEWS).doc(review.id).get()).data();
  assert.ok(!JSON.stringify(stored).includes("4821"));

  const update = (pin, at, version = 1) =>
    changeReview(db, { action: "update", id: review.id, body: "고친 후기예요", pin, version }, at);
  for (let left = 4; left >= 1; left--) {
    await assert.rejects(
      update("0000", now),
      (error) => code("permission-denied")(error) && error.message.includes(`${left}번 더`),
    );
  }
  await assert.rejects(update("0000", now), code("resource-exhausted"));
  // While locked even the right PIN waits.
  await assert.rejects(update("4821", now + LOCK_MS - 1), code("resource-exhausted"));

  const edited = await update("4821", now + LOCK_MS + 1);
  assert.equal(edited.body, "고친 후기예요");
  assert.equal(edited.version, 2);
  assert.ok(edited.updatedAt);
  // Someone who still sees version 1 is told it changed.
  await assert.rejects(update("4821", now + LOCK_MS + 2), code("aborted"));

  const remove = (pin) => changeReview(db, { action: "delete", id: review.id, pin, version: 2 });
  await assert.rejects(remove("1111"), code("permission-denied"));
  assert.equal(await remove("4821"), null);
  await assert.rejects(remove("4821"), code("not-found"));
});

test("an id is used once, and each account has a daily limit", async () => {
  const id = newId();
  const write = (reviewId, uid = "busy", day = "20261111") =>
    createReview(db, { action: "create", id: reviewId, policyId: "DAILY", body: "하루 한도 확인", pin: "1234" }, uid, day);
  await write(id);
  await assert.rejects(write(id), code("already-exists"));
  for (let i = 1; i < LIMITS.user; i++) await write(newId());
  await assert.rejects(write(newId()), code("resource-exhausted"));
  await write(newId(), "busy", "20261112");
  await write(newId(), "someone-else");
});

const fid = (name) => `${name}-${"x".repeat(20)}`;
const valid = async (value) => !value.startsWith("bad");
const turn = (target, policyId, enabled = true) =>
  setAlarm(db, { action: "set", fid: target, policyId, enabled }, valid);
const at = (day) =>
  Date.UTC(Number(day.slice(0, 4)), Number(day.slice(4, 6)) - 1, Number(day.slice(6, 8)));

const catalog = [
  { plcyNo: "OPEN", plcyNm: "오늘 시작 정책", aplyPrdSeCd: "0057001", aplyYmd: "20261210 ~ 20261231" },
  { plcyNo: "SOON", plcyNm: "곧 마감 정책", aplyPrdSeCd: "0057001", aplyYmd: "20261201 ~ 20261213" },
  { plcyNo: "LAST", plcyNm: "오늘 마감 정책", aplyPrdSeCd: "0057001", aplyYmd: "20261201 ~ 20261210" },
  { plcyNo: "QUIET", plcyNm: "조용한 정책", aplyPrdSeCd: "0057001", aplyYmd: "20261201 ~ 20261220" },
  { plcyNo: "CLOSED", plcyNm: "마감 정책", aplyPrdSeCd: "0057003", aplyYmd: "20261201 ~ 20261231" },
];

test("alarms are turned on per policy, with a limit, and only for working FIDs", async () => {
  await assert.rejects(turn(fid("bad"), "OPEN"), AlarmError);
  assert.equal((await db.collection(ALARMS).doc(fidKey(fid("bad"))).get()).exists, false);
  // Turning off what was never on stores nothing.
  assert.deepEqual(await turn(fid("never"), "OPEN", false), []);
  assert.equal((await db.collection(ALARMS).doc(fidKey(fid("never"))).get()).exists, false);

  const many = fid("many");
  for (let i = 0; i < MAX_ALARM_POLICIES; i++) await turn(many, `P${i}`);
  await assert.rejects(turn(many, "ONE-MORE"), (error) => error.code === "resource-exhausted");
  assert.equal((await turn(many, "P0")).length, MAX_ALARM_POLICIES);
  assert.equal((await turn(many, "P0", false)).length, MAX_ALARM_POLICIES - 1);
  await clearAlarms(db, many);
  assert.deepEqual(await getAlarms(db, many), { policyIds: [], inbox: [] });
});

test("due alarms are sent once a day, retried after a failure, and cleaned up", async () => {
  const mine = fid("mine");
  const dead = fid("dead");
  const done = fid("done");
  for (const id of ["OPEN", "SOON", "LAST", "QUIET", "CLOSED", "GONE"]) await turn(mine, id);
  await turn(dead, "OPEN");
  await turn(done, "LAST");

  const sent = [];
  let failing = new Set();
  const send = async (messages) =>
    messages.map((message) => {
      sent.push(message);
      if (message.fid === dead) return { ok: false, targetGone: true };
      if (failing.has(message.data.policyId)) return { ok: false, targetGone: false };
      return { ok: true };
    });
  const run = (day, now = at(day)) =>
    sendDueAlarms(db, catalog, day, "https://example.test/app/", send, now);

  assert.deepEqual(await run("20261210"), { sent: 4, failed: 1, targetsRemoved: 1, policiesDropped: 2 });
  const types = Object.fromEntries(
    sent.filter((message) => message.fid === mine).map((message) => [message.data.policyId, message.data.type]),
  );
  assert.deepEqual(types, { OPEN: "start", SOON: "soon", LAST: "today" });
  assert.equal(sent[0].webpush.fcmOptions.link, "https://example.test/app/");
  assert.equal(sent[0].webpush.notification.icon, "https://example.test/app/icons/Icon-192.png");
  assert.equal((await db.collection(ALARMS).doc(fidKey(dead)).get()).exists, false);

  const view = await getAlarms(db, mine, at("20261210"));
  assert.deepEqual(view.policyIds, ["OPEN", "SOON", "LAST", "QUIET"]);
  assert.deepEqual(view.inbox.map((item) => item.policyId).sort(), ["LAST", "OPEN", "SOON"]);
  assert.equal(view.inbox.find((item) => item.policyId === "SOON").body, "곧 마감 정책 · 12월 13일에 신청이 마감돼요.");

  // The same day again sends nothing twice.
  assert.deepEqual(await run("20261210"), { sent: 0, failed: 0, targetsRemoved: 0, policiesDropped: 0 });

  // A failure that is not a dead FID is tried again on the next run.
  failing = new Set(["SOON"]);
  assert.deepEqual(await run("20261213"), { sent: 0, failed: 1, targetsRemoved: 0, policiesDropped: 2 });
  failing = new Set();
  assert.deepEqual(await run("20261213"), { sent: 1, failed: 0, targetsRemoved: 0, policiesDropped: 0 });

  // "done" has no policies left; its inbox is kept for 30 days, then forgotten.
  assert.equal((await db.collection(ALARMS).doc(fidKey(done)).get()).exists, true);
  await run("20270115");
  assert.equal((await db.collection(ALARMS).doc(fidKey(done)).get()).exists, false);

  await clearAlarms(db, mine);
  assert.equal((await db.collection(ALARMS).doc(fidKey(mine)).collection(INBOX).get()).size, 0);
});
