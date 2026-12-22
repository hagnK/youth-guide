import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { chunkPolicies } from "../lib/catalog.js";
import { InvalidRequest, parseChatRequest } from "../lib/chat.js";
import { incomeLabel, jobLabel, otherConditions } from "../lib/codes.js";
import { answerGuide } from "../lib/guide.js";
import {
  createGenerate,
  isOverloaded,
  isRateLimited,
  withModelFallback,
} from "../lib/gemini.js";
import {
  buildKeyword,
  describeArea,
  koreaToday,
  normalizePolicy,
  recruitmentState,
  regionCoverage,
  safeUrl,
} from "../lib/policy.js";
import { extractPolicyIds, recommend } from "../lib/recommend.js";
import { DISTRICTS, PROVINCES } from "../lib/regions.js";
import {
  applyFilter,
  describeForModel,
  parseFilter,
  parseSearchArgs,
  searchPolicies,
} from "../lib/search.js";
import { fetchAllPolicies } from "../lib/youthcenter.js";

const TODAY = "20261130";
const policy = (id, extra = {}) =>
  normalizePolicy({ plcyNo: id, plcyNm: `정책 ${id}`, ...extra });
const chat = (question = "월세 지원 알려줘") => parseChatRequest({ question });

const districtsOf = (province) =>
  Object.keys(DISTRICTS).filter((code) => code.startsWith(province));

test("areas follow the official region list", () => {
  const seoul = districtsOf("11");
  const area = (zipCd) => regionCoverage(zipCd);
  assert.equal(seoul.length, 25);
  assert.deepEqual(area("11680"), { region: "서울 강남구", regionCodes: "11680" });
  assert.deepEqual(area("11140, 11110,11140"), { region: "서울", regionCodes: "11110,11140" });
  assert.deepEqual(area(seoul.join(",")), { region: "서울", regionCodes: "11" });
  assert.deepEqual(area("47000"), { region: "경북", regionCodes: "47" });
  assert.deepEqual(area("36110"), { region: "세종", regionCodes: "36" });
  // Codes from real responses: 광산구 and 화순군 are in the merged province.
  assert.deepEqual(area("12330,12760,11680"), {
    region: "서울·전남광주",
    regionCodes: "11680,12330,12760",
  });
  // Same name, different province.
  assert.deepEqual(area("26110"), { region: "부산 중구", regionCodes: "26110" });
  assert.deepEqual(area(Object.keys(DISTRICTS).join(",")), { region: "전국", regionCodes: "all" });
  assert.deepEqual(area(PROVINCES.map((p) => `${p.code}000`).join(",")), {
    region: "전국",
    regionCodes: "all",
  });
  // A city split into 구 means all of its 구, so its people find its policies.
  assert.deepEqual(area("41110"), { region: "경기 수원시", regionCodes: "41111,41113,41115,41117" });
  assert.deepEqual(area("44130,44150"), { region: "충남", regionCodes: "44131,44133,44150" });
  assert.deepEqual(area("41110,41111"), { region: "경기", regionCodes: "41111,41113,41115,41117" });
  assert.deepEqual(area("41590"), { region: "경기 화성시", regionCodes: "41591,41593,41595,41597" });
  assert.deepEqual(area("41111"), { region: "경기 수원시 장안구", regionCodes: "41111" });
  const gyeonggiByCity = [
    ...new Set(
      districtsOf("41").map((code) => (DISTRICTS[code].includes(" ") ? `${code.slice(0, 4)}0` : code)),
    ),
  ];
  assert.ok(gyeonggiByCity.length < districtsOf("41").length);
  assert.deepEqual(area(gyeonggiByCity.join(",")), { region: "경기", regionCodes: "41" });
  // Older codes may mean any part of the province they now belong to.
  assert.deepEqual(area("29110"), { region: "전남광주", regionCodes: "12?" });
  assert.deepEqual(area("42000,11680"), { region: "서울·강원", regionCodes: "11680,51" });
  assert.deepEqual(area("11999"), { region: "서울", regionCodes: "11?" });
  // A list missing only a few districts may be meant for the whole province.
  assert.equal(area(seoul.slice(0, 23).join(",")).regionCodes, `${seoul.slice(0, 23).sort()},11?`);
  assert.equal(area(seoul.slice(0, 22).join(",")).regionCodes, `${seoul.slice(0, 22).sort()}`);
  for (const unknown of ["", "99999", "11680,99999", "1168", "abcde"]) {
    assert.deepEqual(area(unknown), { region: "", regionCodes: "" }, unknown);
  }
  assert.equal(describeArea("11680,11650,41?,47"), "서울 강남구·서초구, 경기 일부 지역(확인 필요), 경북 전체");
  assert.equal(describeArea(""), "확인 필요");
  assert.equal(describeArea("all"), "전국");
});

test("keywords include the app's category labels", () => {
  assert.match(buildKeyword({ lclsfNm: "일자리", mclsfNm: "취업" }), /취업/);
  assert.match(buildKeyword({ lclsfNm: "일자리", mclsfNm: "창업" }), /창업/);
  // Category names from real responses.
  const welfare = (mclsfNm, plcyKywdNm = "") =>
    buildKeyword({ lclsfNm: "금융･복지･문화", mclsfNm, plcyKywdNm });
  assert.equal(welfare("예술인지원", "보조금"), "예술인지원 · 보조금");
  assert.equal(welfare(""), "복지･문화");
  assert.match(welfare("취약계층 및 금융지원"), /^금융/);
  assert.match(welfare("건강", "대출"), /^금융/);
  assert.match(buildKeyword({ lclsfNm: "주거", plcyKywdNm: "대출" }), /주거 · 금융 · 대출/);
});

test("only https links are kept", () => {
  assert.equal(safeUrl("http://example.com/a"), "https://example.com/a");
  assert.equal(safeUrl("javascript:alert(1)"), "");
  assert.equal(safeUrl(""), "");
});

test("recruitment follows the official codes and explicit dates", () => {
  const state = (aplyYmd, aplyPrdSeCd = "0057001") =>
    recruitmentState({ aplyYmd, aplyPrdSeCd }, TODAY);
  assert.equal(state("20261101 ~ 20261130"), "open");
  assert.equal(state("20260101 ~ 20260131, 20261201 ~ 20261231"), "upcoming");
  assert.equal(state("20260101 ~ 20260131"), "closed");
  assert.equal(state(""), "unknown");
  assert.equal(state("", "0057002"), "open");
  assert.equal(state("20260101 ~ 20260131", "0057002"), "closed");
  assert.equal(state("20261101 ~ 20261231", "0057003"), "closed");
  assert.equal(state("20261101 ~ 20261231", "0057009"), "unknown");
  assert.equal(koreaToday(new Date("2026-11-29T15:30:00Z")), TODAY);
});

test("search drops mismatches and closed policies but keeps unknowns", () => {
  const policies = [
    policy("match", { plcyNm: "청년 월세", zipCd: "11110", sprtTrgtMinAge: "19", sprtTrgtMaxAge: "34" }),
    policy("unknown", { plcyNm: "월세 상담", sprtTrgtMinAge: "0", sprtTrgtMaxAge: "0" }),
    policy("busan", { plcyNm: "월세", zipCd: "26110" }),
    policy("old", { plcyNm: "월세", sprtTrgtMinAge: "40" }),
    policy("closed", { plcyNm: "월세", aplyPrdSeCd: "0057001", aplyYmd: "20250101 ~ 20250201" }),
    policy("other", { plcyNm: "취업 교육" }),
  ];
  const args = parseSearchArgs({ keywords: ["월세"], age: 25, province: "서울" });
  const ids = searchPolicies(policies, args, TODAY).map((p) => p.plcyNo);
  assert.deepEqual(ids.sort(), ["match", "unknown"]);
});

test("official condition codes become labels and others are never guessed", () => {
  assert.equal(incomeLabel("0043001"), "소득 무관");
  assert.equal(incomeLabel("0043009"), "");
  assert.equal(jobLabel("0013003, 0013006"), "취업 상태: 미취업자, (예비)창업자");
  assert.equal(jobLabel("0013010"), "취업 상태 제한없음");
  for (const unclear of ["", undefined, "0013099", "0013001,0013010"]) {
    assert.equal(jobLabel(unclear), "");
  }
  const raw = { schoolCd: "0049005,0049006", plcyMajorCd: "0011009", sbizCd: "0014099" };
  assert.equal(otherConditions(raw), "학력: 대학 재학, 대졸 예정\n특화 요건: 확인 필요");

  const shown = describeForModel(
    policy("1", { ...raw, aplyPrdSeCd: "0057002", earnCndSeCd: "0043001", jobCd: "0013003" }),
    TODAY,
  );
  assert.equal(shown.applicationPeriod, "상시");
  assert.equal(shown.income, "소득 무관");
  assert.equal(shown.employment, "취업 상태: 미취업자");
  assert.match(shown.otherConditions, /대학 재학/);
});

test("sync leaves out policies that are not approved", async () => {
  const items = rows(0, 10).map((row, i) => ({
    ...row,
    plcyAprvSttsCd: ["0044002", "", "0044001", "0044003", "0044004"][i % 5],
  }));
  const run = (list) =>
    fetchAllPolicies("KEY", { gapMs: 0, fetchImpl: async () => page(list.length, list) });
  const result = await run(items);
  assert.deepEqual(result.map((p) => p.plcyNo), ["0", "1", "5", "6"]);
  // An empty list must never replace the published one.
  await assert.rejects(run(items.filter((item) => item.plcyAprvSttsCd === "0044003")));
});

test("malformed search arguments are ignored", () => {
  assert.deepEqual(parseSearchArgs({ keywords: [1, " 월세 "], age: "x", province: "Mars" }), {
    useQuestionConditions: false,
    keywords: ["월세"],
    age: null,
    provinceCode: null,
    districtCode: null,
    openOnly: false,
  });
  assert.equal(parseSearchArgs({ province: "전남광주" }).provinceCode, "12");
});

const page = (total, items) =>
  new Response(
    JSON.stringify({ result: { pagging: { totCount: total }, youthPolicyList: items } }),
  );
const rows = (from, count) =>
  Array.from({ length: count }, (_, i) => ({ plcyNo: `${from + i}`, plcyNm: "정책" }));

test("sync reads every page", async () => {
  const pages = [];
  const result = await fetchAllPolicies("KEY", {
    gapMs: 0,
    fetchImpl: async (url) => {
      pages.push(url.searchParams.get("pageNum"));
      return pages.length === 1 ? page(150, rows(0, 100)) : page(150, rows(100, 50));
    },
  });
  assert.equal(result.length, 150);
  assert.deepEqual(pages, ["1", "2"]);
});

test("sync asks again after a refusal or a network fault", async () => {
  const calls = [];
  const retries = [];
  const failures = { 2: [403, "network"], 3: [503] };
  const result = await fetchAllPolicies("SECRET", {
    gapMs: 0,
    retryDelaysMs: [0, 0, 0],
    onRetry: (message) => retries.push(message),
    fetchImpl: async (url) => {
      const pageNum = Number(url.searchParams.get("pageNum"));
      calls.push(pageNum);
      const failure = failures[pageNum]?.shift();
      if (failure === "network") throw new Error(`failed ${url}`);
      if (failure) return new Response("", { status: failure });
      return page(250, rows((pageNum - 1) * 100, pageNum === 3 ? 50 : 100));
    },
  });
  assert.equal(result.length, 250);
  assert.deepEqual(calls, [1, 2, 2, 2, 3, 3]);
  assert.equal(retries.length, 3);
  assert.ok(retries.every((message) => !message.includes("SECRET")));

  // It gives up after the last pause, and never retries a request the API rejects.
  let count = 0;
  const refused = async () => {
    count++;
    return new Response("", { status: 403 });
  };
  await assert.rejects(
    fetchAllPolicies("KEY", { gapMs: 0, retryDelaysMs: [0, 0], fetchImpl: refused }),
    /HTTP 403/,
  );
  assert.equal(count, 3);
  count = 0;
  const notFound = async () => {
    count++;
    return new Response("", { status: 404 });
  };
  await assert.rejects(
    fetchAllPolicies("KEY", { gapMs: 0, retryDelaysMs: [0, 0], fetchImpl: notFound }),
    /HTTP 404/,
  );
  assert.equal(count, 1);
});

test("sync rejects partial, repeated, failed and changed responses", async () => {
  const run = (fetchImpl) =>
    fetchAllPolicies("SECRET", { gapMs: 0, retryDelaysMs: [0], fetchImpl });
  let call = 0;
  await assert.rejects(run(async () => (call++ ? page(150, []) : page(150, rows(0, 100)))), /모두 받지/);
  await assert.rejects(run(async () => page(200, rows(0, 100))), /너무 적습니다/);
  await assert.rejects(run(async () => page(0, [])), /모두 받지/);
  await assert.rejects(run(async () => new Response("{}")), /응답 형식/);
  for (const fetchImpl of [
    async () => new Response("", { status: 403 }),
    async (url) => { throw new Error(`failed ${url}`); },
  ]) {
    await assert.rejects(run(fetchImpl), (error) => !error.message.includes("SECRET"));
  }
});

test("chunks stay under the limit and keep every policy", () => {
  const policies = Array.from({ length: 50 }, (_, i) =>
    policy(`${i}`, { plcyExplnCn: "가".repeat(500) }),
  );
  const chunks = chunkPolicies(policies, 10_000);
  assert.ok(chunks.length > 1);
  assert.deepEqual(chunks.flat(), policies);
  for (const chunk of chunks) {
    const bytes = chunk.reduce((sum, p) => sum + Buffer.byteLength(JSON.stringify(p)), 0);
    assert.ok(bytes <= 10_000);
  }
});

test("invalid chat requests are rejected", () => {
  for (const data of [
    null,
    { question: " " },
    { question: "a".repeat(1001) },
    { question: 1 },
    { question: "a", history: Array(7).fill({ question: "a", answer: "b" }) },
  ]) {
    assert.throws(() => parseChatRequest(data), InvalidRequest);
  }
});

test("guide chat has no tools and does not import the catalog", async () => {
  let sent;
  const result = await answerGuide(chat(), async (request) => {
    sent = request;
    return { text: " 답변 " };
  });
  assert.deepEqual(result, { text: "답변" });
  assert.equal(sent.config.tools, undefined);
  const source = await readFile(new URL("../lib/guide.js", import.meta.url), "utf8");
  const imports = [...source.matchAll(/from "(.+?)"/g)].map((match) => match[1]);
  assert.deepEqual(imports, ["./chat.js"]);
});

test("recommendation searches first and returns only ids it found", async () => {
  const modelContent = {
    role: "model",
    parts: [{ functionCall: { id: "c1", name: "search_policies" }, thoughtSignature: "sig" }],
  };
  const modes = [];
  let finalContents;
  const result = await recommend(
    chat(),
    parseFilter({ age: 87, districtCode: "50110" }),
    async (request) => {
      modes.push(request.config.toolConfig.functionCallingConfig.mode);
      if (modes.length === 1) {
        return {
          functionCalls: [{ id: "c1", name: "search_policies", args: { keywords: ["월세"] } }],
          candidates: [{ content: modelContent }],
        };
      }
      finalContents = request.contents;
      return { text: "청년 월세 [[A1]]를 확인해 보세요. 없는 정책 [[FAKE]]" };
    },
    async () => [policy("A1", { plcyNm: "청년 월세" })],
    TODAY,
  );
  assert.deepEqual(modes, ["ANY", "AUTO"]);
  assert.deepEqual(result.policyIds, ["A1"]);
  assert.doesNotMatch(result.text, /\[\[/);
  assert.equal(finalContents.at(-2), modelContent);
  const response = finalContents.at(-1).parts[0].functionResponse;
  assert.equal(response.id, "c1");
  assert.equal(response.response.output[0].id, "A1");
  // Gemini must never receive the saved conditions themselves.
  assert.doesNotMatch(JSON.stringify(finalContents), /87|50110|제주/);
});

test("recommendation stops searching and fails without a search", async () => {
  const modes = [];
  const call = { name: "search_policies", args: { keywords: [] } };
  await assert.rejects(
    recommend(chat(), null, async (request) => {
      modes.push(request.config.toolConfig.functionCallingConfig.mode);
      return { functionCalls: [call], candidates: [{ content: { role: "model", parts: [] } }] };
    }, async () => [], TODAY),
  );
  assert.deepEqual(modes, ["ANY", "AUTO", "AUTO", "NONE"]);
  await assert.rejects(
    recommend(chat(), null, async () => ({ text: "지어낸 답변" }), async () => [], TODAY),
  );
});

test("saved conditions filter the search unless the question has its own", async () => {
  const policies = [
    policy("jeju", { zipCd: "50110", sprtTrgtMinAge: "19", sprtTrgtMaxAge: "34" }),
    policy("busan", { zipCd: "26110", sprtTrgtMinAge: "35", sprtTrgtMaxAge: "39" }),
  ];
  const search = async (args, filter) => {
    let found;
    await recommend(chat(), filter, async (request) => {
      const last = request.contents.at(-1).parts[0].functionResponse;
      if (last) {
        found = last.response.output.map((item) => item.id);
        return { text: "답변" };
      }
      return {
        functionCalls: [{ name: "search_policies", args: { keywords: [], ...args } }],
        candidates: [{ content: { role: "model", parts: [] } }],
      };
    }, async () => policies, TODAY);
    return found;
  };
  const saved = parseFilter({ age: 25, districtCode: "50110" });
  const other = { age: 37, province: "부산" };
  assert.deepEqual(await search({}, saved), ["jeju"]);
  assert.deepEqual(await search(other, saved), ["jeju"]);
  assert.deepEqual(await search({ ...other, useQuestionConditions: true }, saved), ["busan"]);
  assert.deepEqual(await search(other, null), ["busan"]);
  assert.deepEqual((await search({}, null)).sort(), ["busan", "jeju"]);
});

test("saved conditions are an age and an official district", () => {
  assert.equal(parseFilter(undefined), null);
  assert.deepEqual(
    parseFilter({ age: 25, districtCode: "47190", district: "구미시", income: 0 }),
    { age: 25, provinceCode: "47", districtCode: "47190" },
  );
  // App versions before the official list sent only a province name.
  assert.deepEqual(parseFilter({ age: 25, province: "경북" }), {
    age: 25,
    provinceCode: "47",
    districtCode: null,
  });
  assert.equal(parseFilter({ age: 25, province: "광주" }).provinceCode, "12");
  for (const bad of [
    "x",
    {},
    { age: "25", districtCode: "47190" },
    { age: 25, province: "Mars" },
    { age: 25, districtCode: "99999" },
    { age: 25, districtCode: "constructor" },
    { age: 25, districtCode: "99999", province: "경북" },
  ]) {
    assert.throws(() => parseFilter(bad), InvalidRequest, JSON.stringify(bad));
  }
});

test("a saved district finds its own, its province's and nationwide policies", () => {
  const policies = [
    policy("seoul-jung", { zipCd: "11140" }),
    policy("busan-jung", { zipCd: "26110" }),
    policy("daegu-jung", { zipCd: "27110" }),
    policy("seoul", { zipCd: districtsOf("11").join(",") }),
    policy("nationwide", { zipCd: Object.keys(DISTRICTS).join(",") }),
    policy("unknown area", {}),
    policy("gangnam", { zipCd: "11680" }),
    policy("maybe seoul", { zipCd: "11999" }),
    policy("busan", { zipCd: "26000" }),
  ];
  const find = (filter, args = {}) =>
    searchPolicies(
      policies,
      applyFilter(parseSearchArgs({ keywords: [], ...args }), filter),
      TODAY,
    ).map((p) => p.plcyNo);
  assert.deepEqual(find(parseFilter({ age: 25, districtCode: "11140" })), [
    "seoul-jung",
    "seoul",
    "nationwide",
    "unknown area",
    "maybe seoul",
  ]);
  assert.deepEqual(find(parseFilter({ age: 25, districtCode: "26110" })), [
    "busan-jung",
    "nationwide",
    "unknown area",
    "busan",
  ]);
  // A province named in the question covers any of its districts.
  assert.deepEqual(find(null, { province: "부산" }), [
    "busan-jung",
    "nationwide",
    "unknown area",
    "busan",
  ]);
  // Catalogs written before regionCodes are read by their province label.
  const old = [{ ...policy("old", {}), region: "광주·전남", regionCodes: undefined }];
  assert.equal(searchPolicies(old, parseSearchArgs({ keywords: [], province: "전남광주" }), TODAY).length, 1);
  assert.equal(searchPolicies(old, parseSearchArgs({ keywords: [], province: "서울" }), TODAY).length, 0);
});

test("sync stores each policy's area", async () => {
  const items = [
    { plcyNo: "all", plcyNm: "정책", zipCd: districtsOf("47").join(",") },
    { plcyNo: "one", plcyNm: "정책", zipCd: "47190" },
  ];
  const result = await fetchAllPolicies("KEY", { gapMs: 0, fetchImpl: async () => page(2, items) });
  assert.deepEqual(result.map((p) => [p.region, p.regionCodes]), [
    ["경북", "47"],
    ["경북 구미시", "47190"],
  ]);
});

test("Gemini uses the Developer API with the key and recognises its limit", async (t) => {
  const calls = [];
  t.mock.method(globalThis, "fetch", async (url, init) => {
    calls.push({ url: String(url), headers: new Headers(init.headers) });
    return new Response(
      JSON.stringify({ error: { code: 429, message: "quota", status: "RESOURCE_EXHAUSTED" } }),
      { status: 429, headers: { "content-type": "application/json" } },
    );
  });
  await assert.rejects(
    answerGuide(chat(), createGenerate("TEST-KEY", "gemini-3.8-flash")),
    (error) => isRateLimited(error),
  );
  assert.equal(new URL(calls[0].url).host, "generativelanguage.googleapis.com");
  assert.match(calls[0].url, /gemini-3\.8-flash:generateContent/);
  assert.equal(calls[0].headers.get("x-goog-api-key"), "TEST-KEY");
  assert.equal(isRateLimited(new Error("other")), false);
});

test("an overloaded model is retried once, then replaced for the whole answer", async (t) => {
  let replies;
  let calls;
  t.mock.method(globalThis, "fetch", async (url) => {
    const model = String(url).match(/models\/([^:]+):/)[1];
    calls.push(model);
    const reply = replies[model].shift();
    const json = { "content-type": "application/json" };
    return typeof reply === "number"
      ? new Response(JSON.stringify({ error: { code: reply, message: "x" } }), { status: reply, headers: json })
      : new Response(JSON.stringify({ candidates: [{ content: { role: "model", parts: reply } }] }), { headers: json });
  });
  const start = (value) => { replies = value; calls = []; };
  const models = ["main", "spare"].map((model) => ({ model, timeoutMs: 5000 }));
  const ask = (run) => withModelFallback("KEY", models, run, 0);
  const guide = () => ask((generate) => answerGuide(chat(), generate));
  const text = [{ text: "답변" }];

  start({ main: [503, text] });
  assert.equal((await guide()).text, "답변");
  assert.deepEqual(calls, ["main", "main"]);

  start({ main: [503, 503], spare: [text] });
  assert.equal((await guide()).text, "답변");
  assert.deepEqual(calls, ["main", "main", "spare"]);

  start({ main: [503, 503], spare: [503, 503] });
  await assert.rejects(guide(), isOverloaded);
  assert.deepEqual(calls, ["main", "main", "spare", "spare"]);

  // Other errors, such as a bad key or a used-up quota, are not retried.
  for (const status of [400, 403, 429]) {
    start({ main: [status] });
    await assert.rejects(guide(), (error) => error.status === status);
    assert.deepEqual(calls, ["main"]);
  }

  // Overloaded halfway through a search: the spare model searches again.
  const search = [{ functionCall: { name: "search_policies", args: { keywords: [] } } }];
  start({ main: [search, 503, 503], spare: [search, [{ text: "추천 [[A1]]" }]] });
  const result = await ask((generate) =>
    recommend(chat(), null, generate, async () => [policy("A1")], TODAY));
  assert.deepEqual(result.policyIds, ["A1"]);
  assert.deepEqual(calls, ["main", "main", "main", "spare", "spare"]);
});

test("a model that is too slow is replaced, and two slow models end in time", async (t) => {
  let calls = [];
  let slow = ["main"];
  t.mock.method(globalThis, "fetch", (url, init) => {
    const model = String(url).match(/models\/([^:]+):/)[1];
    calls.push(model);
    if (slow.includes(model)) {
      return new Promise((_, reject) => {
        init.signal.addEventListener("abort", () => reject(init.signal.reason));
      });
    }
    return Promise.resolve(new Response(
      JSON.stringify({ candidates: [{ content: { role: "model", parts: [{ text: "답변" }] } }] }),
      { headers: { "content-type": "application/json" } },
    ));
  });
  // AbortSignal.timeout alone does not keep Node running; a real server does.
  const keepAlive = setInterval(() => {}, 1000);
  t.after(() => clearInterval(keepAlive));
  const models = [
    { model: "main", timeoutMs: 50 },
    { model: "spare", timeoutMs: 50 },
  ];
  const guide = () =>
    withModelFallback("KEY", models, (generate) => answerGuide(chat(), generate), 0);

  assert.equal((await guide()).text, "답변");
  assert.deepEqual(calls, ["main", "spare"]);

  calls = [];
  slow = ["main", "spare"];
  await assert.rejects(guide(), isOverloaded);
  assert.deepEqual(calls, ["main", "spare"]);

  // The limit also covers work that ignores the signal, such as a slow DB read.
  const started = Date.now();
  await assert.rejects(
    withModelFallback("KEY", models, () => new Promise(() => {}), 0),
    isOverloaded,
  );
  assert.ok(Date.now() - started < 2000);
});

test("symbols that fonts cannot show become bullets", () => {
  const result = policy("1", {
    plcyNm: "\uF0A0 정책",
    plcySprtCn: "\uF06D 지원\n\u{F03C5} 대상 ❍ 유지",
  });
  assert.equal(result.plcyNm, "• 정책");
  assert.equal(result.plcySprtCn, "• 지원\n• 대상 ❍ 유지");
});

test("markers are de-duplicated and limited", () => {
  const ids = ["1", "2", "3", "4", "5", "6"];
  const answer = ["1", ...ids].map((id) => `정책 [[${id}]]`).join("\n");
  assert.deepEqual(extractPolicyIds(answer, new Set(ids)).policyIds, ids.slice(0, 5));
});
