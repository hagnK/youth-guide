// Checks the 온통청년 API with a real key: node functions/scripts/check-youth-api.mjs
// The key is typed hidden, sent only to youthcenter.go.kr, and never saved or
// printed. Keep the request in step with functions/src/youthcenter.ts.

import { readKey } from "./read-key.mjs";

const ENDPOINT = "https://www.youthcenter.go.kr/go/ythip/getPlcy";

function count(items, field) {
  const counts = {};
  for (const item of items) {
    const value = String(item[field] ?? "").trim() || "(빈 값)";
    counts[value] = (counts[value] ?? 0) + 1;
  }
  return counts;
}

async function main() {
  const key = await readKey(
    "온통청년 API 키를 붙여넣고 Enter를 누르세요 (화면에 표시되지 않아요): ",
  );
  if (!key) throw new Error("키가 입력되지 않았어요.");
  const hideKey = (text) =>
    text.replaceAll(key, "<키>").replaceAll(encodeURIComponent(key), "<키>");

  const url = new URL(ENDPOINT);
  url.searchParams.set("apiKeyNm", key);
  url.searchParams.set("pageNum", "1");
  url.searchParams.set("pageSize", "100");
  url.searchParams.set("rtnType", "json");

  let response;
  let text;
  try {
    response = await fetch(url, { signal: AbortSignal.timeout(30_000) });
    text = await response.text();
  } catch (error) {
    // Network errors can contain the URL, so only the error type is shown.
    throw new Error(`연결하지 못했어요 (${error?.name ?? "알 수 없는 오류"})`);
  }
  console.log(`HTTP ${response.status} | ${response.headers.get("content-type")}`);

  let body;
  try {
    body = JSON.parse(text);
  } catch {
    console.log(hideKey(text).replace(/\s+/g, " ").slice(0, 300));
    throw new Error("JSON 응답이 아니에요.");
  }
  console.log(hideKey(`resultCode: ${body.resultCode} | resultMessage: ${body.resultMessage}`));

  const items = body.result?.youthPolicyList;
  const total = Number(body.result?.pagging?.totCount);
  if (!response.ok || !Array.isArray(items) || items.length === 0 || !Number.isInteger(total)) {
    console.log(hideKey(JSON.stringify(body)).slice(0, 500));
    throw new Error("정책 목록을 받지 못했어요.");
  }

  const report = {
    전체정책수: total,
    받은정책수: items.length,
    필드: Object.keys(items[0]),
    코드별개수: Object.fromEntries(
      [
        "plcyAprvSttsCd", "aplyPrdSeCd", "earnCndSeCd", "jobCd", "schoolCd",
        "plcyMajorCd", "sbizCd", "mrgSttsCd", "sprtTrgtAgeLmtYn", "lclsfNm", "mclsfNm",
      ].map(
        (field) => [field, count(items, field)],
      ),
    ),
    예시: items.slice(0, 5).map((item) => ({
      plcyNo: item.plcyNo,
      plcyNm: item.plcyNm,
      aplyPrdSeCd: item.aplyPrdSeCd,
      aplyYmd: item.aplyYmd,
      sprtTrgtMinAge: item.sprtTrgtMinAge,
      sprtTrgtMaxAge: item.sprtTrgtMaxAge,
      zipCd: String(item.zipCd ?? "").slice(0, 60),
      plcyKywdNm: item.plcyKywdNm,
    })),
  };
  console.log(hideKey(JSON.stringify(report, null, 1)));
  console.log("\n성공: 지금 코드의 주소와 키로 정책을 받았어요.");
}

main().catch((error) => {
  console.error(`\n실패: ${error.message}`);
  process.exitCode = 1;
});
