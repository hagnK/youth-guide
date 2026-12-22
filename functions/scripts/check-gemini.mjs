// Tests both assistants with a free Gemini key before deploying:
//   node functions/scripts/check-gemini.mjs
// Runs the same code as the server, with the published policies. The key is
// typed hidden, sent only to Google, and never saved or printed.
import { fileURLToPath } from "node:url";
import { parseChatRequest } from "../lib/chat.js";
import { isRateLimited, withModelFallback } from "../lib/gemini.js";
import { answerGuide } from "../lib/guide.js";
import { koreaToday } from "../lib/policy.js";
import { recommend } from "../lib/recommend.js";
import { readKey } from "./read-key.mjs";

process.loadEnvFile(fileURLToPath(new URL("../.env", import.meta.url)));

const CATALOG =
  "https://firestore.googleapis.com/v1/projects/ospyoung-68f3e/databases/(default)/documents/policyCatalog";

async function readDoc(path) {
  const response = await fetch(`${CATALOG}/${path}`, {
    signal: AbortSignal.timeout(30_000),
  });
  if (!response.ok) throw new Error(`Firestore 읽기 실패 (HTTP ${response.status})`);
  return (await response.json()).fields;
}

/** Public, read-only access: the same data the app reads. */
async function loadPolicies() {
  const current = await readDoc("current");
  const policies = [];
  for (let i = 0; i < Number(current.chunkCount.integerValue); i++) {
    const id = String(i).padStart(4, "0");
    const chunk = await readDoc(`${current.version.stringValue}/chunks/${id}`);
    for (const { mapValue } of chunk.policies.arrayValue.values) {
      // A catalog from before regionCodes is read by its province label.
      const policy = {};
      for (const [name, value] of Object.entries(mapValue.fields)) {
        policy[name] = value.stringValue ?? "";
      }
      policies.push(policy);
    }
  }
  return policies;
}

async function main() {
  const models = [process.env.GEMINI_MODEL, process.env.GEMINI_FALLBACK_MODEL];
  const key = await readKey(
    "무료 Gemini API 키를 붙여넣고 Enter를 누르세요 (화면에 표시되지 않아요): ",
  );
  if (!key) throw new Error("키가 입력되지 않았어요.");
  console.log(`모델: ${models[0]} (사용자가 몰리면 ${models[1]})`);
  const choices = models.map((model) => ({ model, timeoutMs: 45_000 }));
  const ask = (answer) =>
    withModelFallback(key, choices, async (generate, model) => {
      console.log(`시도한 모델: ${model}`);
      return answer(generate);
    });

  const run = async (name, test) => {
    try {
      await test();
      return true;
    } catch (error) {
      const reason = isRateLimited(error)
        ? "무료 사용 한도 초과 (429)"
        : String(error?.message ?? error).replaceAll(key, "<키>").slice(0, 400);
      console.log(`실패: ${name} | ${reason}`);
      return false;
    }
  };

  console.log("\n[1] 자립 가이드 AI");
  const guideOk = await run("자립 가이드 AI", async () => {
    const chat = parseChatRequest({ question: "처음 자취할 때 준비할 것을 세 가지만 알려줘." });
    const answer = await ask((generate) => answerGuide(chat, generate));
    console.log(answer.text.slice(0, 500));
  });

  console.log("\n[2] 정책 추천 AI + DB 검색");
  const policyOk = await run("정책 추천 AI", async () => {
    const policies = await loadPolicies();
    console.log(`Firestore에서 읽은 정책: ${policies.length}개`);
    let searches = 0;
    const answer = await ask((generate) => {
      searches = 0;
      return recommend(
        parseChatRequest({ question: "모집 중인 월세 지원을 찾아줘." }),
        { age: 25, provinceCode: "11", districtCode: "11680" }, // Test values, used only by the search.
        async (request) => {
          const reply = await generate(request);
          searches += reply.functionCalls?.length ?? 0;
          return reply;
        },
        async () => policies,
        koreaToday(),
      );
    });
    console.log(`Gemini가 요청한 DB 검색: ${searches}번`);
    console.log(answer.text.slice(0, 800));
    const names = new Map(policies.map((policy) => [policy.plcyNo, policy.plcyNm]));
    console.log("정책 카드:", answer.policyIds.map((id) => names.get(id)));
    if (answer.policyIds.length === 0) console.log("주의: 정책 카드가 없어요.");
  });

  if (!guideOk || !policyOk) throw new Error("두 AI 중 실패한 것이 있어요.");
  console.log("\n성공: 무료 키로 두 AI와 DB 검색이 모두 작동해요.");
}

main().catch((error) => {
  console.error(`\n실패: ${error.message}`);
  process.exitCode = 1;
});
