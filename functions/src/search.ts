import { InvalidRequest } from "./chat.js";
import { PERIOD } from "./codes.js";
import {
  describeArea,
  isDistrictCode,
  parseAge,
  recruitmentState,
  type StoredPolicy,
} from "./policy.js";
import { PROVINCES } from "./regions.js";

/** Short province names the model may use for a region named in a question. */
export const PROVINCE_NAMES = PROVINCES.map((province) => province.shortName);

/** Names older app versions sent, for the province that now has them. */
const OLD_PROVINCE_NAMES: Record<string, string> = { 광주: "12", 전남: "12" };

export function provinceCodeOf(name: unknown): string | null {
  if (typeof name !== "string") return null;
  return (
    PROVINCES.find((province) => province.shortName === name)?.code ??
    (Object.hasOwn(OLD_PROVINCE_NAMES, name) ? OLD_PROVINCE_NAMES[name] : null)
  );
}

/** Saved conditions. Only this server uses them; they never reach Gemini. */
export interface PolicyFilter {
  age: number;
  provinceCode: string;
  /** Null when an older app version sent only a province name. */
  districtCode: string | null;
}

export function parseFilter(raw: any): PolicyFilter | null {
  if (raw === undefined || raw === null) return null;
  const { age, districtCode, province } = typeof raw === "object" ? raw : ({} as any);
  if (Number.isInteger(age) && age >= 1 && age <= 120) {
    if (isDistrictCode(districtCode)) {
      return { age, provinceCode: districtCode.slice(0, 2), districtCode };
    }
    const provinceCode = districtCode === undefined ? provinceCodeOf(province) : null;
    if (provinceCode) return { age, provinceCode, districtCode: null };
  }
  throw new InvalidRequest("나이와 지역을 확인해 주세요.");
}

export interface SearchArgs {
  /** The question states its own age or region, so saved ones do not apply. */
  useQuestionConditions: boolean;
  keywords: string[];
  age: number | null;
  provinceCode: string | null;
  districtCode: string | null;
  openOnly: boolean;
}

const MAX_RESULTS = 8;
const MAX_FIELD = 400;

/** Model-supplied arguments are untrusted; anything malformed is ignored. */
export function parseSearchArgs(raw: Record<string, unknown> = {}): SearchArgs {
  const keywords = Array.isArray(raw.keywords) ? raw.keywords : [];
  const age = raw.age;
  return {
    useQuestionConditions: raw.useQuestionConditions === true,
    keywords: keywords
      .filter((item): item is string => typeof item === "string")
      .map((item) => item.trim().toLowerCase().slice(0, 50))
      .filter(Boolean)
      .slice(0, 8),
    age: typeof age === "number" && age > 0 && age <= 120 ? Math.floor(age) : null,
    provinceCode: provinceCodeOf(raw.province),
    districtCode: null,
    openOnly: raw.openOnly === true,
  };
}

/** Saved conditions replace the model's unless the question states its own. */
export function applyFilter(
  args: SearchArgs,
  filter: PolicyFilter | null,
): SearchArgs {
  return filter === null || args.useQuestionConditions
    ? args
    : {
        ...args,
        age: filter.age,
        provinceCode: filter.provinceCode,
        districtCode: filter.districtCode,
      };
}

/**
 * Nationwide, whole-province and own-district policies fit, and so do unknown
 * areas, which the answer tells the user to check. Codes keep a 중구 in one
 * province from matching a 중구 in another.
 */
export function regionFits(
  policy: Pick<StoredPolicy, "region" | "regionCodes">,
  provinceCode: string | null,
  districtCode: string | null,
): boolean {
  if (provinceCode === null) return true;
  if (typeof policy.regionCodes !== "string") {
    // Written before regionCodes: only the province label can be read.
    const names = policy.region.split("·");
    return (
      policy.region === "" ||
      names.includes("전국") ||
      names.some((name) => provinceCodeOf(name) === provinceCode)
    );
  }
  if (policy.regionCodes === "" || policy.regionCodes === "all") return true;
  const codes = policy.regionCodes.split(",");
  if (districtCode === null) return codes.some((code) => code.startsWith(provinceCode));
  return (
    codes.includes(provinceCode) ||
    codes.includes(districtCode) ||
    codes.includes(`${provinceCode}?`)
  );
}

function score(policy: StoredPolicy, keywords: string[]): number {
  const name = policy.plcyNm.toLowerCase();
  const tags = policy.keyword.toLowerCase();
  const body = `${policy.plcyExplnCn} ${policy.plcySprtCn}`.toLowerCase();
  let total = 0;
  for (const keyword of keywords) {
    if (name.includes(keyword)) total += 3;
    if (tags.includes(keyword)) total += 2;
    if (body.includes(keyword)) total += 1;
  }
  return total;
}

/**
 * Drops policies that clearly do not match and policies already closed.
 * Unknown conditions are kept so the answer can tell the user to check them.
 */
export function searchPolicies(
  policies: StoredPolicy[],
  args: SearchArgs,
  today: string,
): StoredPolicy[] {
  const { keywords, age, provinceCode, districtCode, openOnly } = args;
  return policies
    .map((policy) => ({
      policy,
      state: recruitmentState(policy, today),
      score: score(policy, keywords),
    }))
    .filter(({ policy, state, score }) => {
      if (keywords.length > 0 && score === 0) return false;
      if (state === "closed" || (openOnly && state !== "open")) return false;
      const min = parseAge(policy.sprtTrgtMinAge);
      const max = parseAge(policy.sprtTrgtMaxAge);
      if (age !== null && ((min !== null && age < min) || (max !== null && age > max))) {
        return false;
      }
      return regionFits(policy, provinceCode, districtCode);
    })
    .sort(
      (a, b) =>
        b.score - a.score || Number(b.state === "open") - Number(a.state === "open"),
    )
    .slice(0, MAX_RESULTS)
    .map(({ policy }) => policy);
}

const clip = (value: string) =>
  value.length > MAX_FIELD ? `${value.slice(0, MAX_FIELD)}…` : value;

const RECRUITMENT_LABEL = {
  open: "모집 중",
  upcoming: "모집 예정",
  closed: "모집 마감",
  unknown: "확인 필요",
};

/** The only policy data the model sees. Missing values are named as unknown. */
export function describeForModel(policy: StoredPolicy, today: string) {
  const unknown = "확인 필요";
  return {
    id: policy.plcyNo,
    name: policy.plcyNm,
    category: policy.keyword,
    region: clip(describeArea(policy.regionCodes)),
    minAge: parseAge(policy.sprtTrgtMinAge) ?? unknown,
    maxAge: parseAge(policy.sprtTrgtMaxAge) ?? unknown,
    recruitment: RECRUITMENT_LABEL[recruitmentState(policy, today)],
    applicationPeriod:
      policy.aplyYmd || (policy.aplyPrdSeCd === PERIOD.always ? "상시" : unknown),
    description: clip(policy.plcyExplnCn),
    support: clip(policy.plcySprtCn),
    income: policy.earnCndSeNm || unknown,
    incomeNote: clip(policy.earnEtcCn) || unknown,
    employment: policy.jobCdNm || unknown,
    otherConditions: policy.otherConditions || unknown,
    additionalConditions: clip(policy.addAplyQlfcCndCn) || unknown,
    excludedPeople: clip(policy.ptcpPrpTrgtCn) || unknown,
    organization: policy.sprvsnInstCdNm,
  };
}
