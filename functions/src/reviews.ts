import { randomBytes, scrypt, timingSafeEqual } from "node:crypto";
import {
  FieldPath,
  Timestamp,
  type DocumentData,
  type Firestore,
} from "firebase-admin/firestore";

/**
 * Public policy reviews. Anyone can read them; a 4-digit PIN chosen when
 * writing is the only way to edit or delete one. Only a salted scrypt hash of
 * the PIN is stored, and every read and write goes through this module, so
 * the hash never reaches a client (firestore.rules deny direct access).
 *
 * The API mirrors the teammate's Cloudflare Worker: list, create, update and
 * delete, with 403 for a wrong PIN, 429 after five wrong PINs (locked for five
 * minutes), 404 for a deleted review and 409 for a changed one.
 */

export const REVIEWS = "policyReviews";
export const REVIEW_LIMITS = "reviewLimits";
export const MIN_BODY = 3;
export const MAX_BODY = 1000;
export const PAGE_SIZE = 20;
export const MAX_WRONG_PINS = 5;
export const LOCK_MS = 5 * 60 * 1000;
export const LIMITS = { user: 10, app: 300 } as const;

export type ReviewErrorCode =
  | "invalid-argument"
  | "permission-denied"
  | "resource-exhausted"
  | "not-found"
  | "aborted"
  | "already-exists";

/** Messages are shown to the user as they are. */
export class ReviewError extends Error {
  constructor(
    readonly code: ReviewErrorCode,
    message: string,
  ) {
    super(message);
  }
}

const POLICY_ID = /^[A-Za-z0-9_-]{1,40}$/;
const REVIEW_ID = /^[A-Za-z0-9_-]{16,64}$/;
const PIN = /^\d{4}$/;
const CURSOR = /^(\d{1,16})_([A-Za-z0-9_-]{16,64})$/;

export interface Cursor {
  millis: number;
  id: string;
}

export type ReviewRequest =
  | { action: "list"; policyId: string; after: Cursor | null }
  | { action: "create"; id: string; policyId: string; body: string; pin: string }
  | { action: "update"; id: string; body: string; pin: string; version: number }
  | { action: "delete"; id: string; pin: string; version: number };

export interface ReviewView {
  id: string;
  policyId: string;
  body: string;
  createdAt: string;
  updatedAt: string | null;
  version: number;
}

const invalid = (message: string) => new ReviewError("invalid-argument", message);

const graphemes = new Intl.Segmenter("ko", { granularity: "grapheme" });

/** Line breaks are kept; other control characters and long gaps are not. */
export function cleanBody(value: unknown): string {
  if (typeof value !== "string") throw invalid("후기 내용을 입력해 주세요.");
  const body = value
    .replace(/\r\n?/g, "\n")
    .replace(/[\u0000-\u0009\u000B-\u001F\u007F]/g, "")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  const length = [...graphemes.segment(body)].length;
  // One character can stack any number of combining marks, so the stored
  // size is capped too. Ten code units per character fits every emoji.
  if (length < MIN_BODY || length > MAX_BODY || body.length > MAX_BODY * 10) {
    throw invalid(`후기는 ${MIN_BODY}~${MAX_BODY.toLocaleString("en-US")}자로 작성해 주세요.`);
  }
  return body;
}

function field(data: Record<string, unknown>, key: string, pattern: RegExp, message: string) {
  const value = data[key];
  if (typeof value !== "string" || !pattern.test(value)) throw invalid(message);
  return value;
}

function pinOf(data: Record<string, unknown>): string {
  return field(data, "pin", PIN, "비밀번호는 숫자 4자리로 입력해 주세요.");
}

function versionOf(data: Record<string, unknown>): number {
  const version = data.version;
  if (typeof version !== "number" || !Number.isSafeInteger(version) || version < 1) {
    throw invalid("후기 정보를 다시 불러와 주세요.");
  }
  return version;
}

export function parseCursor(value: unknown): Cursor | null {
  if (value === undefined || value === null || value === "") return null;
  const match = typeof value === "string" ? CURSOR.exec(value) : null;
  if (!match) throw invalid("후기 목록을 다시 불러와 주세요.");
  return { millis: Number(match[1]), id: match[2] };
}

export const cursorOf = (millis: number, id: string) => `${millis}_${id}`;

export function parseReviewRequest(raw: unknown): ReviewRequest {
  if (typeof raw !== "object" || raw === null) throw invalid("잘못된 요청이에요.");
  const data = raw as Record<string, unknown>;
  const reviewId = () => field(data, "id", REVIEW_ID, "후기 정보를 다시 불러와 주세요.");
  const policyId = () => field(data, "policyId", POLICY_ID, "정책 정보를 확인할 수 없어요.");
  switch (data.action) {
    case "list":
      return { action: "list", policyId: policyId(), after: parseCursor(data.after) };
    case "create":
      return {
        action: "create",
        id: reviewId(),
        policyId: policyId(),
        body: cleanBody(data.body),
        pin: pinOf(data),
      };
    case "update":
      return {
        action: "update",
        id: reviewId(),
        body: cleanBody(data.body),
        pin: pinOf(data),
        version: versionOf(data),
      };
    case "delete":
      return { action: "delete", id: reviewId(), pin: pinOf(data), version: versionOf(data) };
    default:
      throw invalid("잘못된 요청이에요.");
  }
}

export function hashPin(pin: string, salt: Buffer): Promise<Buffer> {
  return new Promise((resolve, reject) =>
    scrypt(pin, salt, 32, (error, key) => (error ? reject(error) : resolve(key))),
  );
}

const iso = (value: unknown) => (value instanceof Timestamp ? value.toDate().toISOString() : null);

export function toView(id: string, data: DocumentData): ReviewView {
  return {
    id,
    policyId: data.policyId,
    body: data.body,
    createdAt: iso(data.createdAt) ?? new Date(0).toISOString(),
    updatedAt: iso(data.updatedAt),
    version: data.version,
  };
}

/** Newest first. Timestamps are whole milliseconds, so cursors match exactly. */
export async function listReviews(
  db: Firestore,
  policyId: string,
  after: Cursor | null,
): Promise<{ reviews: ReviewView[]; nextCursor: string | null }> {
  let query = db
    .collection(REVIEWS)
    .where("policyId", "==", policyId)
    .orderBy("createdAt", "desc")
    .orderBy(FieldPath.documentId(), "desc")
    .limit(PAGE_SIZE + 1);
  if (after) query = query.startAfter(Timestamp.fromMillis(after.millis), after.id);
  const snapshot = await query.get();
  const docs = snapshot.docs.slice(0, PAGE_SIZE);
  const last = docs.at(-1);
  return {
    reviews: docs.map((doc) => toView(doc.id, doc.data())),
    nextCursor:
      snapshot.size > PAGE_SIZE && last
        ? cursorOf((last.get("createdAt") as Timestamp).toMillis(), last.id)
        : null,
  };
}

/**
 * Anonymous accounts are easy to make, so the app-wide count is what bounds
 * spam. Only a uid and a count are stored, and a TTL policy deletes them.
 */
export async function createReview(
  db: Firestore,
  request: Extract<ReviewRequest, { action: "create" }>,
  uid: string,
  today: string,
  now = Date.now(),
): Promise<ReviewView> {
  const salt = randomBytes(16);
  const pinHash = await hashPin(request.pin, salt);
  const ref = db.collection(REVIEWS).doc(request.id);
  const limits = db.collection(REVIEW_LIMITS);
  const userRef = limits.doc(`${today}_user_${uid}`);
  const appRef = limits.doc(`${today}_app`);
  const data = {
    policyId: request.policyId,
    body: request.body,
    createdAt: Timestamp.fromMillis(now),
    updatedAt: null,
    version: 1,
    pinSalt: salt.toString("base64"),
    pinHash: pinHash.toString("base64"),
    wrongPins: 0,
    lockedUntil: null,
  };
  await db.runTransaction(async (transaction) => {
    const [existing, user, app] = await transaction.getAll(ref, userRef, appRef);
    if (existing.exists) {
      throw new ReviewError("already-exists", "이미 등록된 후기예요. 새로 불러온 목록을 확인해 주세요.");
    }
    const userCount = (user.get("count") as number | undefined) ?? 0;
    const appCount = (app.get("count") as number | undefined) ?? 0;
    if (userCount >= LIMITS.user || appCount >= LIMITS.app) {
      throw new ReviewError(
        "resource-exhausted",
        "오늘은 후기를 더 작성할 수 없어요. 내일 다시 작성해 주세요.",
      );
    }
    const expireAt = Timestamp.fromMillis(now + 3 * 24 * 60 * 60 * 1000);
    transaction.set(userRef, { count: userCount + 1, expireAt });
    transaction.set(appRef, { count: appCount + 1, expireAt });
    transaction.create(ref, data);
  });
  return toView(request.id, data);
}

const isLocked = (data: DocumentData, now: number) =>
  data.lockedUntil instanceof Timestamp && data.lockedUntil.toMillis() > now;

const locked = () =>
  new ReviewError("resource-exhausted", "비밀번호를 여러 번 틀렸어요. 5분 후에 다시 시도해 주세요.");
const gone = () => new ReviewError("not-found", "이미 삭제된 후기예요.");
const changed = () =>
  new ReviewError("aborted", "후기가 그사이 바뀌었어요. 새로 불러온 내용을 확인한 뒤 다시 시도해 주세요.");

/**
 * Checks the PIN, then edits or deletes. A wrong PIN is counted even though
 * the request fails, and the fifth in a row locks the review for 5 minutes.
 * Returns the edited review, or null after a delete.
 */
export async function changeReview(
  db: Firestore,
  request: Extract<ReviewRequest, { action: "update" | "delete" }>,
  now = Date.now(),
): Promise<ReviewView | null> {
  const ref = db.collection(REVIEWS).doc(request.id);
  const first = await ref.get();
  if (!first.exists) throw gone();
  const stored = first.data()!;
  // Checked before hashing, so a locked review costs no CPU.
  if (isLocked(stored, now)) throw locked();
  if (stored.version !== request.version) throw changed();
  const attempt = await hashPin(request.pin, Buffer.from(stored.pinSalt, "base64"));

  type Outcome =
    | { kind: "gone" | "changed" | "locked" | "lockedNow" | "deleted" }
    | { kind: "wrong"; left: number }
    | { kind: "updated"; view: ReviewView };
  const outcome = await db.runTransaction<Outcome>(async (transaction) => {
    const snapshot = await transaction.get(ref);
    if (!snapshot.exists) return { kind: "gone" };
    const data = snapshot.data()!;
    if (isLocked(data, now)) return { kind: "locked" };
    if (data.version !== request.version || data.pinSalt !== stored.pinSalt) {
      return { kind: "changed" };
    }
    const expected = Buffer.from(data.pinHash, "base64");
    if (expected.length !== attempt.length || !timingSafeEqual(expected, attempt)) {
      const wrongPins = ((data.wrongPins as number | undefined) ?? 0) + 1;
      if (wrongPins >= MAX_WRONG_PINS) {
        transaction.update(ref, {
          wrongPins: 0,
          lockedUntil: Timestamp.fromMillis(now + LOCK_MS),
        });
        return { kind: "lockedNow" };
      }
      transaction.update(ref, { wrongPins });
      return { kind: "wrong", left: MAX_WRONG_PINS - wrongPins };
    }
    if (request.action === "delete") {
      transaction.delete(ref);
      return { kind: "deleted" };
    }
    const update = {
      body: request.body,
      updatedAt: Timestamp.fromMillis(now),
      version: data.version + 1,
      wrongPins: 0,
      lockedUntil: null,
    };
    transaction.update(ref, update);
    return { kind: "updated", view: toView(request.id, { ...data, ...update }) };
  });

  switch (outcome.kind) {
    case "gone":
      throw gone();
    case "changed":
      throw changed();
    case "locked":
    case "lockedNow":
      throw locked();
    case "wrong":
      throw new ReviewError(
        "permission-denied",
        `비밀번호가 일치하지 않아요. ${outcome.left}번 더 틀리면 5분 동안 잠겨요.`,
      );
    case "deleted":
      return null;
    case "updated":
      return outcome.view;
  }
}
