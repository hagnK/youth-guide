import { incomeLabel, jobLabel, otherConditions, PERIOD } from "./codes.js";
import { DISTRICTS, LEGACY_PROVINCE_CODES, PROVINCES } from "./regions.js";

/**
 * Policy as stored in Firestore. Names follow the 온통청년 response so that the
 * app's Policy.fromJson can read it. `keyword`, `region`, `regionCodes`,
 * `earnCndSeNm`, `jobCdNm` and `otherConditions` are derived here.
 */
export interface StoredPolicy {
  plcyNo: string;
  plcyNm: string;
  keyword: string;
  /** For display: 전국, 서울, 서울 강남구 or 서울·경기. "" when unknown. */
  region: string;
  /**
   * The area by official code, read by lib/models/region.dart:
   * "all" for every province, two digits for a whole province, five digits
   * for one district, and "11?" for other parts of a province that may be
   * covered. "" when unknown. Catalogs written before it was added lack it.
   */
  regionCodes: string;
  plcyExplnCn: string;
  plcySprtCn: string;
  sprvsnInstCdNm: string;
  aplyUrlAddr: string;
  refUrlAddr1: string;
  sprtTrgtMinAge: string;
  sprtTrgtMaxAge: string;
  aplyPrdSeCd: string;
  aplyYmd: string;
  plcyAplyMthdCn: string;
  sbmsnDcmntCn: string;
  earnCndSeNm: string;
  earnEtcCn: string;
  jobCdNm: string;
  otherConditions: string;
  addAplyQlfcCndCn: string;
  ptcpPrpTrgtCn: string;
}

const SHORT_NAMES = new Map(PROVINCES.map((province) => [province.code, province.shortName]));
const DISTRICT_COUNT = new Map<string, number>();
for (const code of Object.keys(DISTRICTS)) {
  const province = code.slice(0, 2);
  DISTRICT_COUNT.set(province, (DISTRICT_COUNT.get(province) ?? 0) + 1);
}

/**
 * Cities split into 구, by the city's own code, which policies still use for
 * the whole city. The official list has only the 구 ("수원시 장안구" 41111),
 * so 수원시 41110 stands for 41111, 41113, 41115 and 41117.
 */
const CITY_DISTRICTS = new Map<string, { name: string; codes: string[] }>();
for (const [code, name] of Object.entries(DISTRICTS)) {
  const [city, district] = name.split(" ");
  const cityCode = `${code.slice(0, 4)}0`;
  if (!district || Object.hasOwn(DISTRICTS, cityCode)) continue;
  const entry = CITY_DISTRICTS.get(cityCode) ?? { name: city, codes: [] };
  if (entry.name !== city) throw new Error(`regions.ts: ${cityCode} is two cities`);
  entry.codes.push(code);
  CITY_DISTRICTS.set(cityCode, entry);
}

export const isDistrictCode = (code: unknown): code is string =>
  typeof code === "string" && Object.hasOwn(DISTRICTS, code);

/** Some text pasted from documents has private symbols that fonts cannot show. */
function text(value: unknown): string {
  return String(value ?? "").replace(/\p{Co}/gu, "•").trim();
}

/**
 * Reads zipCd with the official region list in regions.ts.
 * - A city split into 구 (수원시 41110) means all of its 구.
 * - A province is whole when every official district is listed, or by its
 *   "XX000" code.
 * - A code the list does not have (an older code, or an older province code)
 *   may mean any part of its province: "XX?". So may a list that misses only
 *   a few districts (90% or more), which older policies often do.
 * - A code with no known province makes the whole area unknown: dropping it
 *   could hide a policy from people who live there.
 */
export function regionCoverage(zipCd: string): Pick<StoredPolicy, "region" | "regionCodes"> {
  const unknown = { region: "", regionCodes: "" };
  const codes = [...new Set(zipCd.split(",").map((code) => code.trim()).filter(Boolean))];
  if (codes.length === 0) return unknown;
  const listed = new Map<string, Set<string>>();
  const list = (province: string, district: string) =>
    listed.set(province, (listed.get(province) ?? new Set()).add(district));
  const whole = new Set<string>();
  const possible = new Set<string>();
  for (const code of codes) {
    const prefix = code.slice(0, 2);
    const province = LEGACY_PROVINCE_CODES[prefix] ?? prefix;
    if (!/^\d{5}$/.test(code) || !SHORT_NAMES.has(province)) return unknown;
    const city = CITY_DISTRICTS.get(code);
    if (Object.hasOwn(DISTRICTS, code)) list(province, code);
    else if (city) for (const district of city.codes) list(province, district);
    else if (code.endsWith("000")) whole.add(province);
    else possible.add(province);
  }
  for (const [province, districts] of listed) {
    const all = DISTRICT_COUNT.get(province)!;
    if (districts.size === all) whole.add(province);
    else if (districts.size >= all * 0.9) possible.add(province);
  }
  if (whole.size === PROVINCES.length) return { region: "전국", regionCodes: "all" };

  const parts: string[] = [];
  const touched: string[] = [];
  for (const { code } of PROVINCES) {
    if (whole.has(code)) parts.push(code);
    else {
      parts.push(...[...(listed.get(code) ?? [])].sort());
      if (possible.has(code)) parts.push(`${code}?`);
    }
    if (whole.has(code) || listed.has(code) || possible.has(code)) touched.push(code);
  }
  // One district or city on its own is named, unless it is a whole province (세종).
  const only = parts.length === 1 && /^\d{5}$/.test(parts[0]) ? DISTRICTS[parts[0]] : null;
  const city = codes.length === 1 ? CITY_DISTRICTS.get(codes[0])?.name : null;
  const region =
    touched.length === PROVINCES.length
      ? "전국 일부 지역"
      : only || city
        ? `${SHORT_NAMES.get(touched[0])} ${only ?? city}`
        : touched.map((code) => SHORT_NAMES.get(code)).join("·");
  return { region, regionCodes: parts.join(",") };
}

/** The area in words for the model, e.g. "서울 강남구·서초구, 경기 전체". */
export function describeArea(regionCodes: string | undefined): string {
  if (!regionCodes) return "확인 필요";
  if (regionCodes === "all") return "전국";
  const byProvince = new Map<string, string[]>();
  for (const code of regionCodes.split(",")) {
    const province = code.slice(0, 2);
    const name =
      code.length === 2 ? "전체" : code.endsWith("?") ? "일부 지역(확인 필요)" : DISTRICTS[code];
    byProvince.set(province, [...(byProvince.get(province) ?? []), name]);
  }
  return [...byProvince]
    .map(([province, names]) => `${SHORT_NAMES.get(province)} ${names.join("·")}`)
    .join(", ");
}

/** Adds the app's own category labels in front of the source keywords. */
export function buildKeyword(raw: Record<string, unknown>): string {
  const large = text(raw.lclsfNm);
  const middle = text(raw.mclsfNm);
  const source = text(raw.plcyKywdNm);
  const labels: string[] = [];
  if (large.includes("주거")) labels.push("주거");
  if (middle.includes("취업") || middle.includes("재직")) labels.push("취업");
  // Not `large`: "금융･복지･문화" also contains arts, health and culture.
  if (/금융|대출|금리혜택|신용회복/.test(`${middle},${source}`)) labels.push("금융");
  if (middle.includes("창업")) labels.push("창업");
  // The app matches categories by text, so this must not add "금융" back.
  if (labels.length === 0) labels.push(middle || large.replace(/금융[･·ㆍ]?/, ""));
  return [...new Set([...labels, ...source.split(",").map((k) => k.trim())])]
    .filter(Boolean)
    .join(" · ");
}

/** Accepts only https links; upgrades http, drops anything else. */
export function safeUrl(value: unknown): string {
  try {
    const url = new URL(text(value));
    if (url.protocol === "http:") url.protocol = "https:";
    return url.protocol === "https:" ? url.toString() : "";
  } catch {
    return "";
  }
}

/** Returns null when the record has no usable id or name. */
export function normalizePolicy(raw: Record<string, unknown>): StoredPolicy | null {
  const plcyNo = text(raw.plcyNo);
  const plcyNm = text(raw.plcyNm);
  if (!plcyNo || !plcyNm) return null;
  return {
    plcyNo,
    plcyNm,
    keyword: buildKeyword(raw),
    ...regionCoverage(text(raw.zipCd)),
    plcyExplnCn: text(raw.plcyExplnCn),
    plcySprtCn: text(raw.plcySprtCn),
    sprvsnInstCdNm: text(raw.sprvsnInstCdNm),
    aplyUrlAddr: safeUrl(raw.aplyUrlAddr),
    refUrlAddr1: safeUrl(raw.refUrlAddr1),
    sprtTrgtMinAge: text(raw.sprtTrgtMinAge),
    sprtTrgtMaxAge: text(raw.sprtTrgtMaxAge),
    aplyPrdSeCd: text(raw.aplyPrdSeCd),
    aplyYmd: text(raw.aplyYmd),
    plcyAplyMthdCn: text(raw.plcyAplyMthdCn),
    sbmsnDcmntCn: text(raw.sbmsnDcmntCn),
    earnCndSeNm: incomeLabel(raw.earnCndSeCd),
    earnEtcCn: text(raw.earnEtcCn),
    jobCdNm: jobLabel(raw.jobCd),
    otherConditions: otherConditions(raw),
    addAplyQlfcCndCn: text(raw.addAplyQlfcCndCn),
    ptcpPrpTrgtCn: text(raw.ptcpPrpTrgtCn),
  };
}

export type RecruitmentState = "open" | "upcoming" | "closed" | "unknown";

/** Today's date in Korea as YYYYMMDD. */
export function koreaToday(now = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Seoul" })
    .format(now)
    .replaceAll("-", "");
}

/**
 * Uses the official aplyPrdSeCd meanings. Explicit dates decide whenever they
 * exist, except that 마감 is always closed. Unlisted codes stay "unknown".
 * Keep in step with Policy.fromJson in lib/models/policy.dart.
 */
export function recruitmentState(
  policy: Pick<StoredPolicy, "aplyPrdSeCd" | "aplyYmd">,
  today: string,
): RecruitmentState {
  const code = policy.aplyPrdSeCd;
  if (code === PERIOD.closed) return "closed";
  if (code && code !== PERIOD.specific && code !== PERIOD.always) return "unknown";
  const ranges = [...policy.aplyYmd.matchAll(/(\d{8})\s*~\s*(\d{8})/g)];
  if (ranges.length === 0) return code === PERIOD.always ? "open" : "unknown";
  if (ranges.some(([, start, end]) => start <= today && today <= end)) return "open";
  if (ranges.some(([, start]) => start > today)) return "upcoming";
  return "closed";
}

/** 0 or blank is "not stated", never "no limit". */
export function parseAge(value: string): number | null {
  const age = Number.parseInt(value, 10);
  return Number.isFinite(age) && age > 0 ? age : null;
}
