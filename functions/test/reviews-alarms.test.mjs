import assert from "node:assert/strict";
import test from "node:test";
import {
  addDays,
  alarmDue,
  alarmFinished,
  alarmText,
  parseAlarmRequest,
  fidKey,
} from "../lib/alarms.js";
import {
  cleanBody,
  hashPin,
  parseCursor,
  parseReviewRequest,
  ReviewError,
} from "../lib/reviews.js";

const ID = "abcdefghijklmnop1234";
const FID = "fA1b2C3d4E5f6G7h8I9j0K";
const rejects = (data, code = "invalid-argument") =>
  assert.throws(
    () => parseReviewRequest(data),
    (error) => error instanceof ReviewError && error.code === code,
  );

test("review requests are checked before anything is stored", () => {
  assert.deepEqual(parseReviewRequest({ action: "list", policyId: "2025001" }), {
    action: "list",
    policyId: "2025001",
    after: null,
  });
  assert.deepEqual(
    parseReviewRequest({ action: "create", id: ID, policyId: "P1", body: "  좋아요!!  ", pin: "0123" }),
    { action: "create", id: ID, policyId: "P1", body: "좋아요!!", pin: "0123" },
  );
  assert.equal(
    parseReviewRequest({ action: "update", id: ID, body: "수정했어요", pin: "9999", version: 2 }).version,
    2,
  );
  rejects({ action: "create", id: ID, policyId: "P1", body: "좋아요", pin: "123" });
  rejects({ action: "create", id: ID, policyId: "P1", body: "좋아요", pin: "12a4" });
  rejects({ action: "create", id: ID, policyId: "P1", body: "좋아요", pin: 1234 });
  rejects({ action: "create", id: "short", policyId: "P1", body: "좋아요", pin: "1234" });
  rejects({ action: "create", id: ID, policyId: "../x", body: "좋아요", pin: "1234" });
  rejects({ action: "update", id: ID, body: "좋아요", pin: "1234", version: 0 });
  rejects({ action: "delete", id: ID, pin: "1234" });
  rejects({ action: "drop", id: ID });
  rejects(null);
});

test("review text keeps line breaks and is 3 to 1,000 characters", () => {
  assert.equal(cleanBody("첫 줄\r\n\r\n\r\n\r\n둘째\u0007 줄\t"), "첫 줄\n\n둘째 줄");
  assert.throws(() => cleanBody("좋아"), ReviewError);
  assert.throws(() => cleanBody("   \n\n "), ReviewError);
  assert.equal(cleanBody("가".repeat(1000)).length, 1000);
  assert.throws(() => cleanBody("가".repeat(1001)), ReviewError);
  // One emoji is one character, as the app's counter shows it.
  assert.equal([...cleanBody("👨‍👩‍👧".repeat(1000))].length > 1000, true);
  // But one letter carrying thousands of marks is not one small character.
  assert.throws(() => cleanBody("가나" + "a" + "́".repeat(20000)), ReviewError);
});

test("cursors carry a time and a review id", () => {
  assert.deepEqual(parseCursor(`1796000000000_${ID}`), { millis: 1796000000000, id: ID });
  assert.equal(parseCursor(undefined), null);
  assert.throws(() => parseCursor("yesterday"), ReviewError);
});

test("the same PIN and salt give the same hash, and others do not", async () => {
  const salt = Buffer.alloc(16, 7);
  const a = await hashPin("1234", salt);
  assert.equal(a.length, 32);
  assert.deepEqual(await hashPin("1234", salt), a);
  assert.notDeepEqual(await hashPin("1235", salt), a);
  assert.notDeepEqual(await hashPin("1234", Buffer.alloc(16, 8)), a);
});

test("alarm requests need an FID and a policy", () => {
  assert.deepEqual(parseAlarmRequest({ action: "get", fid: FID }), { action: "get", fid: FID });
  assert.deepEqual(
    parseAlarmRequest({ action: "set", fid: FID, policyId: "2025001", enabled: true }),
    { action: "set", fid: FID, policyId: "2025001", enabled: true },
  );
  assert.throws(() => parseAlarmRequest({ action: "get", fid: "short" }));
  assert.throws(() => parseAlarmRequest({ action: "get", token: FID }));
  assert.throws(() => parseAlarmRequest({ action: "set", fid: FID, policyId: "2025001" }));
  assert.throws(() => parseAlarmRequest({ action: "set", fid: FID, policyId: "a/b", enabled: true }));
  assert.equal(fidKey(FID), fidKey(FID));
  assert.match(fidKey(FID), /^[0-9a-f]{64}$/);
});

test("days are added in the calendar", () => {
  assert.equal(addDays("20261230", 3), "20270102");
  assert.equal(addDays("20270226", 3), "20270301");
  assert.equal(addDays("20280226", 3), "20280229");
  assert.equal(addDays("20261210", 0), "20261210");
});

test("one alarm a day: the last day, then an opening, then three days before", () => {
  const due = (aplyYmd, today, aplyPrdSeCd = "0057001") => alarmDue({ aplyYmd, aplyPrdSeCd }, today);
  assert.equal(due("20261210 ~ 20261231", "20261210"), "start");
  assert.equal(due("20261201 ~ 20261213", "20261210"), "soon");
  assert.equal(due("20261201 ~ 20261210", "20261210"), "today");
  assert.equal(due("20261201 ~ 20261220", "20261210"), null);
  // A one-day period is announced once, as the last day.
  assert.equal(due("20261210 ~ 20261210", "20261210"), "today");
  // Opening three days before the end: the opening text names the end date.
  assert.equal(due("20261210 ~ 20261213", "20261210"), "start");
  // Three days before the end of a period that has not opened yet: wait for it.
  assert.equal(due("20261212 ~ 20261213", "20261210"), null);
  // The second of two periods counts too.
  assert.equal(due("20260101 ~ 20260131, 20261210 ~ 20261230", "20261210"), "start");
  // 상시 with dates still has dates; 마감 and unknown codes never alarm.
  assert.equal(due("20261201 ~ 20261210", "20261210", "0057002"), "today");
  assert.equal(due("20261201 ~ 20261210", "20261210", "0057003"), null);
  assert.equal(due("20261201 ~ 20261210", "20261210", "0057009"), null);
});

test("finished, dateless and vanished policies stop their alarms", () => {
  const finished = (aplyYmd, aplyPrdSeCd = "0057001") =>
    alarmFinished({ aplyYmd, aplyPrdSeCd }, "20261210");
  assert.equal(finished("20261201 ~ 20261210"), false);
  assert.equal(finished("20261220 ~ 20261231"), false);
  assert.equal(finished("20261101 ~ 20261209"), true);
  assert.equal(finished(""), true);
  assert.equal(finished("", "0057002"), true);
  assert.equal(finished("20261201 ~ 20261231", "0057003"), true);
  assert.equal(alarmFinished(undefined, "20261210"), true);
});

test("alarm text names the policy and the date", () => {
  const policy = { plcyNm: "청년 월세 지원", aplyYmd: "20261210 ~ 20261231" };
  assert.deepEqual(alarmText("start", policy, "20261210"), {
    title: "모집이 시작됐어요",
    body: "청년 월세 지원 · 12월 31일까지 신청할 수 있어요.",
  });
  assert.equal(alarmText("soon", policy, "20261228").body, "청년 월세 지원 · 12월 31일에 신청이 마감돼요.");
  assert.equal(alarmText("today", policy, "20261231").title, "오늘 신청이 마감돼요");
});
