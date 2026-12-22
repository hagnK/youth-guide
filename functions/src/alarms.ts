import { createHash } from "node:crypto";
import { Timestamp, type DocumentReference, type Firestore } from "firebase-admin/firestore";
import { PERIOD } from "./codes.js";
import type { StoredPolicy } from "./policy.js";

/**
 * Schedule alarms for single policies, sent with Firebase Cloud Messaging.
 * The server keeps only what sending needs: the app installation's FCM id
 * (FID), the ids of the policies it asked about, and the alarms sent in the
 * last 30 days so the app's 알림함 can list them. No profile data is involved.
 *
 * policyAlarms/{sha256(fid)}                 { fid, policyIds, updatedAt }
 * policyAlarms/{sha256(fid)}/alarmInbox/{id} { policyId, policyName, type, title, body, sentAt, expireAt }
 */

export const ALARMS = "policyAlarms";
export const INBOX = "alarmInbox";
export const MAX_ALARM_POLICIES = 30;
export const INBOX_DAYS = 30;
const INBOX_LIMIT = 50;

/** Opening of applications, three days before the end, and the last day. */
export type AlarmType = "start" | "soon" | "today";

export class AlarmError extends Error {
  constructor(
    readonly code: "invalid-argument" | "resource-exhausted",
    message: string,
  ) {
    super(message);
  }
}

// FIDs are 22 characters today; the pattern leaves room for change.
const FID = /^[A-Za-z0-9:_.-]{16,512}$/;
const POLICY_ID = /^[A-Za-z0-9_-]{1,40}$/;

export type AlarmRequest =
  | { action: "get"; fid: string }
  | { action: "set"; fid: string; policyId: string; enabled: boolean }
  | { action: "clear"; fid: string };

const invalid = (message: string) => new AlarmError("invalid-argument", message);

export function parseAlarmRequest(raw: unknown): AlarmRequest {
  if (typeof raw !== "object" || raw === null) throw invalid("잘못된 요청이에요.");
  const data = raw as Record<string, unknown>;
  const fid = data.fid;
  if (typeof fid !== "string" || !FID.test(fid)) {
    throw invalid("알림 권한을 다시 허용해 주세요.");
  }
  switch (data.action) {
    case "get":
    case "clear":
      return { action: data.action, fid };
    case "set": {
      const { policyId, enabled } = data;
      if (typeof policyId !== "string" || !POLICY_ID.test(policyId)) {
        throw invalid("정책 정보를 확인할 수 없어요.");
      }
      if (typeof enabled !== "boolean") throw invalid("잘못된 요청이에요.");
      return { action: "set", fid, policyId, enabled };
    }
    default:
      throw invalid("잘못된 요청이에요.");
  }
}

/** The FID's hash is a fixed-length document id that does not show the FID. */
export const fidKey = (fid: string) => createHash("sha256").update(fid).digest("hex");

const alarmRef = (db: Firestore, fid: string) => db.collection(ALARMS).doc(fidKey(fid));

export interface InboxView {
  id: string;
  policyId: string;
  policyName: string;
  type: AlarmType;
  title: string;
  body: string;
  sentAt: string;
}

export interface AlarmView {
  policyIds: string[];
  inbox: InboxView[];
}

export async function getAlarms(db: Firestore, fid: string, now = Date.now()): Promise<AlarmView> {
  const ref = alarmRef(db, fid);
  const [doc, inbox] = await Promise.all([
    ref.get(),
    ref
      .collection(INBOX)
      .where("sentAt", ">", Timestamp.fromMillis(now - INBOX_DAYS * 24 * 60 * 60 * 1000))
      .orderBy("sentAt", "desc")
      .limit(INBOX_LIMIT)
      .get(),
  ]);
  return {
    policyIds: (doc.get("policyIds") as string[] | undefined) ?? [],
    inbox: inbox.docs.map((item) => ({
      id: item.id,
      policyId: item.get("policyId"),
      policyName: item.get("policyName"),
      type: item.get("type"),
      title: item.get("title"),
      body: item.get("body"),
      sentAt: (item.get("sentAt") as Timestamp).toDate().toISOString(),
    })),
  };
}

/**
 * Turns one policy's alarm on or off. An FID is checked with FCM (a dry run)
 * the first time it is stored, so the sender only meets FIDs that worked.
 */
export async function setAlarm(
  db: Firestore,
  request: Extract<AlarmRequest, { action: "set" }>,
  isValidFid: (fid: string) => Promise<boolean>,
  now = Date.now(),
): Promise<string[]> {
  const ref = alarmRef(db, request.fid);
  const exists = (await ref.get()).exists;
  if (!exists && request.enabled && !(await isValidFid(request.fid))) {
    throw invalid("알림 권한을 다시 허용해 주세요.");
  }
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const current = (snapshot.get("policyIds") as string[] | undefined) ?? [];
    const next = request.enabled
      ? current.includes(request.policyId)
        ? current
        : [...current, request.policyId]
      : current.filter((id) => id !== request.policyId);
    if (next.length > MAX_ALARM_POLICIES) {
      throw new AlarmError(
        "resource-exhausted",
        `일정 알림은 정책 ${MAX_ALARM_POLICIES}개까지 받을 수 있어요. 알림 설정에서 정리해 주세요.`,
      );
    }
    if (!snapshot.exists && next.length === 0) return next;
    transaction.set(ref, {
      fid: request.fid,
      policyIds: next,
      updatedAt: Timestamp.fromMillis(now),
    });
    return next;
  });
}

/** Turning every alarm off also forgets the FID and the inbox. */
export async function clearAlarms(db: Firestore, fid: string): Promise<void> {
  await db.recursiveDelete(alarmRef(db, fid));
}

const RANGE = /(\d{8})\s*~\s*(\d{8})/g;

function rangesOf(policy: Pick<StoredPolicy, "aplyPrdSeCd" | "aplyYmd">) {
  const code = policy.aplyPrdSeCd;
  if (code && code !== PERIOD.specific && code !== PERIOD.always) return [];
  return [...policy.aplyYmd.matchAll(RANGE)].map(([, start, end]) => ({ start, end }));
}

/** YYYYMMDD plus whole days, in the calendar (no time zone involved). */
export function addDays(day: string, days: number): string {
  const date = new Date(
    Date.UTC(Number(day.slice(0, 4)), Number(day.slice(4, 6)) - 1, Number(day.slice(6, 8)) + days),
  );
  return date.toISOString().slice(0, 10).replaceAll("-", "");
}

/**
 * The one alarm due today. The last day wins; then an opening, whose text
 * already names the end date; then three days before the end, sent only for
 * a period that is already open.
 */
export function alarmDue(
  policy: Pick<StoredPolicy, "aplyPrdSeCd" | "aplyYmd">,
  today: string,
): AlarmType | null {
  const ranges = rangesOf(policy);
  if (ranges.some(({ end }) => end === today)) return "today";
  if (ranges.some(({ start, end }) => start === today && today < end)) return "start";
  const inThreeDays = addDays(today, 3);
  if (ranges.some(({ start, end }) => end === inThreeDays && start <= today)) return "soon";
  return null;
}

/** Policies with no dates left, closed ones and vanished ones get no alarms. */
export function alarmFinished(
  policy: Pick<StoredPolicy, "aplyPrdSeCd" | "aplyYmd"> | undefined,
  today: string,
): boolean {
  if (!policy || policy.aplyPrdSeCd === PERIOD.closed) return true;
  return !rangesOf(policy).some(({ end }) => end >= today);
}

const monthDay = (day: string) => `${Number(day.slice(4, 6))}월 ${Number(day.slice(6, 8))}일`;

export function alarmText(
  type: AlarmType,
  policy: Pick<StoredPolicy, "plcyNm" | "aplyYmd">,
  today: string,
): { title: string; body: string } {
  const ends = [...policy.aplyYmd.matchAll(RANGE)].map(([, , end]) => end).filter((end) => end >= today);
  const end = ends.sort()[0];
  switch (type) {
    case "start":
      return {
        title: "모집이 시작됐어요",
        body: `${policy.plcyNm} · ${end ? `${monthDay(end)}까지` : "지금"} 신청할 수 있어요.`,
      };
    case "soon":
      return {
        title: "마감 3일 전이에요",
        body: `${policy.plcyNm} · ${monthDay(addDays(today, 3))}에 신청이 마감돼요.`,
      };
    case "today":
      return {
        title: "오늘 신청이 마감돼요",
        body: `${policy.plcyNm} · 오늘까지 신청할 수 있어요.`,
      };
  }
}

export interface AlarmMessage {
  fid: string;
  notification: { title: string; body: string };
  data: Record<string, string>;
  webpush: {
    fcmOptions: { link: string };
    notification: { icon: string; tag: string };
  };
}

export type SendOutcome = { ok: true } | { ok: false; targetGone: boolean };

/**
 * Sends today's alarms once. An inbox entry per policy and day is created
 * before sending, so a retried run skips what was already sent; it is removed
 * again when a send fails for a reason other than a dead FID. Dead FIDs are
 * forgotten, and finished policies are dropped from every list.
 */
export async function sendDueAlarms(
  db: Firestore,
  catalog: StoredPolicy[],
  today: string,
  appUrl: string,
  send: (messages: AlarmMessage[]) => Promise<SendOutcome[]>,
  now = Date.now(),
): Promise<{ sent: number; failed: number; targetsRemoved: number; policiesDropped: number }> {
  const byId = new Map(catalog.map((policy) => [policy.plcyNo, policy]));
  const pending: { alarm: DocumentReference; entry: DocumentReference; message: AlarmMessage }[] = [];
  let policiesDropped = 0;

  for (const doc of (await db.collection(ALARMS).get()).docs) {
    const fid = doc.get("fid") as string;
    const policyIds = (doc.get("policyIds") as string[] | undefined) ?? [];
    const kept = policyIds.filter((id) => !alarmFinished(byId.get(id), today));
    if (kept.length !== policyIds.length) {
      policiesDropped += policyIds.length - kept.length;
      await doc.ref.update({ policyIds: kept });
    }
    if (kept.length === 0) {
      // Nothing left to send and nothing recent to show: forget the FID.
      const recent = await doc.ref
        .collection(INBOX)
        .where("sentAt", ">", Timestamp.fromMillis(now - INBOX_DAYS * 24 * 60 * 60 * 1000))
        .limit(1)
        .get();
      if (recent.empty) await db.recursiveDelete(doc.ref);
      continue;
    }
    for (const id of kept) {
      const policy = byId.get(id)!;
      const type = alarmDue(policy, today);
      if (!type) continue;
      const text = alarmText(type, policy, today);
      const entry = doc.ref.collection(INBOX).doc(`${today}_${id}`);
      try {
        await entry.create({
          policyId: id,
          policyName: policy.plcyNm,
          type,
          ...text,
          sentAt: Timestamp.fromMillis(now),
          expireAt: Timestamp.fromMillis(now + INBOX_DAYS * 24 * 60 * 60 * 1000),
        });
      } catch (error) {
        if ((error as { code?: number }).code === 6) continue; // ALREADY_EXISTS: sent before.
        throw error;
      }
      pending.push({
        alarm: doc.ref,
        entry,
        message: {
          fid,
          notification: text,
          data: { policyId: id, type },
          webpush: {
            fcmOptions: { link: appUrl },
            notification: { icon: new URL("icons/Icon-192.png", appUrl).href, tag: `${id}-${type}` },
          },
        },
      });
    }
  }

  let sent = 0;
  let failed = 0;
  const deadAlarms = new Set<string>();
  for (let start = 0; start < pending.length; start += 500) {
    const batch = pending.slice(start, start + 500);
    const outcomes = await send(batch.map((item) => item.message));
    for (const [index, outcome] of outcomes.entries()) {
      const item = batch[index];
      if (outcome.ok) {
        sent++;
        continue;
      }
      failed++;
      if (outcome.targetGone) deadAlarms.add(item.alarm.path);
      else await item.entry.delete();
    }
  }
  for (const path of deadAlarms) await db.recursiveDelete(db.doc(path));
  return { sent, failed, targetsRemoved: deadAlarms.size, policiesDropped };
}
