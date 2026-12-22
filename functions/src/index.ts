import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { defineInt, defineSecret, defineString } from "firebase-functions/params";
import { setGlobalOptions } from "firebase-functions/v2";
import {
  HttpsError,
  onCall,
  type CallableRequest,
} from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import {
  AlarmError,
  clearAlarms,
  getAlarms,
  parseAlarmRequest,
  sendDueAlarms,
  setAlarm,
  type SendOutcome,
} from "./alarms.js";
import { loadCatalog, publishCatalog } from "./catalog.js";
import { InvalidRequest, parseChatRequest, type Generate } from "./chat.js";
import { isOverloaded, isRateLimited, withModelFallback } from "./gemini.js";
import { answerGuide } from "./guide.js";
import { koreaToday } from "./policy.js";
import { recommend } from "./recommend.js";
import {
  changeReview,
  createReview,
  listReviews,
  parseReviewRequest,
  ReviewError,
} from "./reviews.js";
import { parseFilter } from "./search.js";
import { consumeQuota, QuotaExceeded } from "./usage.js";
import { fetchAllPolicies } from "./youthcenter.js";

initializeApp();
const db = getFirestore();

// Keep the region in step with lib/repositories/firebase_ai_repository.dart.
setGlobalOptions({ region: "asia-northeast3", maxInstances: 5 });

const youthCenterApiKey = defineSecret("YOUTH_CENTER_API_KEY");
// Must come from a project without billing, or requests are no longer free.
const geminiApiKey = defineSecret("GEMINI_API_KEY");
// Values for these are in functions/.env.
const geminiModel = defineString("GEMINI_MODEL");
const geminiFallbackModel = defineString("GEMINI_FALLBACK_MODEL");
const userDailyLimit = defineInt("AI_USER_DAILY_LIMIT");
const appDailyLimit = defineInt("AI_APP_DAILY_LIMIT");
// Where a tapped alarm opens the app.
const appUrl = defineString("APP_URL");

/**
 * Secrets can only be read while a request runs, so this is not a constant.
 * The two limits together must stay below the function's timeoutSeconds.
 */
function askGemini<T>(
  [mainMs, fallbackMs]: [number, number],
  run: (generate: Generate) => Promise<T>,
): Promise<T> {
  return withModelFallback(
    geminiApiKey.value().trim(),
    [
      { model: geminiModel.value(), timeoutMs: mainMs },
      { model: geminiFallbackModel.value(), timeoutMs: fallbackMs },
    ],
    run,
  );
}

/** Shared sign-in check, daily limit and error handling for AI functions. */
async function handleAi<T>(
  name: string,
  request: CallableRequest,
  run: () => { answer: () => Promise<T> },
): Promise<T> {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "앱을 다시 실행해 주세요.");
  }
  try {
    const { answer } = run(); // Validates first, so bad requests cost nothing.
    await consumeQuota(db, request.auth.uid, koreaToday(), {
      user: userDailyLimit.value(),
      app: appDailyLimit.value(),
    });
    return await answer();
  } catch (error) {
    if (error instanceof InvalidRequest) {
      throw new HttpsError("invalid-argument", error.message);
    }
    if (error instanceof QuotaExceeded) {
      throw new HttpsError(
        "resource-exhausted",
        "오늘 사용할 수 있는 AI 질문을 모두 썼어요. 내일 다시 이용해 주세요.",
      );
    }
    if (isRateLimited(error)) {
      logger.warn(`${name}: Gemini free tier limit reached`);
      throw new HttpsError(
        "resource-exhausted",
        "무료 AI 사용량이 부족해요. 잠시 후나 내일 다시 이용해 주세요.",
      );
    }
    if (isOverloaded(error)) {
      logger.warn(`${name}: every Gemini model is overloaded or too slow`);
      // The app shows messages for this code only.
      throw new HttpsError(
        "resource-exhausted",
        "지금 AI 이용자가 많아요. 잠시 후 다시 시도해 주세요.",
      );
    }
    // Questions and saved conditions are never logged.
    logger.error(`${name} failed`, {
      reason: error instanceof Error ? error.message.slice(0, 500) : "unknown",
    });
    throw new HttpsError("internal", "답변을 만들지 못했어요.");
  }
}

/** General guide chat: no tools, policy data or saved conditions. */
export const guideChat = onCall(
  { timeoutSeconds: 60, secrets: [geminiApiKey] },
  (request) =>
    handleAi("guideChat", request, () => {
      const chat = parseChatRequest(request.data);
      return {
        answer: () => 
          askGemini([20_000, 30_000], (generate) => answerGuide(chat, generate)),
      };
    }),
);

/** Policy recommendation: Gemini can search the policies in Firestore. */
export const recommendPolicies = onCall(
  { timeoutSeconds: 120, memory: "512MiB", secrets: [geminiApiKey] },
  (request) =>
    handleAi("recommendPolicies", request, () => {
      const chat = parseChatRequest(request.data);
      const filter = parseFilter(request.data?.filter);
      return {
        answer: () =>
          askGemini([45_000, 60_000], (generate) =>
            recommend(chat, filter, generate, () => loadCatalog(db), koreaToday()),
          ),
      };
    }),
);

/** Copies every 온통청년 policy into Firestore once a day. */
export const syncPolicies = onSchedule(
  {
    schedule: "every day 04:00",
    timeZone: "Asia/Seoul",
    secrets: [youthCenterApiKey],
    timeoutSeconds: 540,
    memory: "512MiB",
    maxInstances: 1,
  },
  async () => {
    const policies = await fetchAllPolicies(youthCenterApiKey.value().trim(), {
      onRetry: (message) => logger.warn("syncPolicies retrying", { message }),
    });
    await publishCatalog(db, policies);
    logger.info("syncPolicies finished", { policyCount: policies.length });
  },
);

/** Known request errors keep their message; anything else is logged. */
function toHttpsError(name: string, error: unknown): HttpsError {
  if (error instanceof ReviewError || error instanceof AlarmError) {
    return new HttpsError(error.code, error.message);
  }
  // Review text, PINs and FIDs are never logged.
  logger.error(`${name} failed`, {
    reason: error instanceof Error ? error.message.slice(0, 500) : "unknown",
  });
  return new HttpsError("internal", "잠시 후 다시 시도해 주세요.");
}

/**
 * Public reviews: list, create, update and delete. Writing needs the app's
 * anonymous account (for the daily limit); editing and deleting need the PIN.
 */
export const policyReviews = onCall({ timeoutSeconds: 30 }, async (request) => {
  try {
    const review = parseReviewRequest(request.data);
    switch (review.action) {
      case "list":
        return { ok: true, ...(await listReviews(db, review.policyId, review.after)) };
      case "create": {
        if (!request.auth) {
          throw new HttpsError("unauthenticated", "앱을 다시 실행해 주세요.");
        }
        const created = await createReview(db, review, request.auth.uid, koreaToday());
        return { ok: true, reviewId: created.id, review: created };
      }
      case "update":
      case "delete": {
        const changed = await changeReview(db, review);
        return { ok: true, reviewId: review.id, review: changed };
      }
    }
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    throw toHttpsError("policyReviews", error);
  }
});

const DEAD_TARGET = new Set([
  "messaging/installation-id-not-registered",
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

/** A dry run tells whether FCM accepts the FID, without showing anything. */
async function isValidFid(fid: string): Promise<boolean> {
  try {
    await getMessaging().send({ fid, data: { check: "1" } }, true);
    return true;
  } catch (error) {
    const code = (error as { code?: string }).code ?? "";
    if (DEAD_TARGET.has(code) || code === "messaging/invalid-argument") return false;
    throw error;
  }
}

/** This app installation's policy alarms and recent inbox, keyed by its FID. */
export const policyAlarms = onCall({ timeoutSeconds: 30 }, async (request) => {
  try {
    const alarm = parseAlarmRequest(request.data);
    switch (alarm.action) {
      case "get":
        return { ok: true, ...(await getAlarms(db, alarm.fid)) };
      case "set":
        // Only turning alarms on stores anything; get and clear need the FID.
        if (!request.auth) {
          throw new HttpsError("unauthenticated", "앱을 다시 실행해 주세요.");
        }
        return { ok: true, policyIds: await setAlarm(db, alarm, isValidFid) };
      case "clear":
        await clearAlarms(db, alarm.fid);
        return { ok: true, policyIds: [] };
    }
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    throw toHttpsError("policyAlarms", error);
  }
});

/** Every morning at 9: 모집 시작, 마감 3일 전 and 마감 당일 alarms. */
export const sendPolicyAlarms = onSchedule(
  {
    schedule: "every day 09:00",
    timeZone: "Asia/Seoul",
    timeoutSeconds: 300,
    memory: "512MiB",
    maxInstances: 1,
  },
  async () => {
    const result = await sendDueAlarms(
      db,
      await loadCatalog(db),
      koreaToday(),
      appUrl.value(),
      async (messages): Promise<SendOutcome[]> => {
        const { responses } = await getMessaging().sendEach(messages);
        return responses.map((response) =>
          response.success
            ? { ok: true }
            : { ok: false, targetGone: DEAD_TARGET.has(response.error?.code ?? "") },
        );
      },
    );
    logger.info("sendPolicyAlarms finished", result);
  },
);
