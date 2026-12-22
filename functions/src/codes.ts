/**
 * Code meanings from the official 온통청년 file API코드정보.xlsx (코드정보 sheet).
 * A value that is not listed there is never guessed.
 */
export const PERIOD = {
  specific: "0057001",
  always: "0057002",
  closed: "0057003",
} as const;

const APPROVED = "0044002";
const NO_LIMIT = "제한없음";
const UNKNOWN = "확인 필요";

type Table = Record<string, string>;

/** 0043002 has an amount, but the official file does not state its unit. */
const INCOME: Table = {
  "0043001": "소득 무관",
  "0043002": "연소득 조건 확인 필요",
  "0043003": "기타 소득 조건 확인 필요",
};

const JOB: Table = {
  "0013001": "재직자",
  "0013002": "자영업자",
  "0013003": "미취업자",
  "0013004": "프리랜서",
  "0013005": "일용근로자",
  "0013006": "(예비)창업자",
  "0013007": "단기근로자",
  "0013008": "영농종사자",
  "0013009": "기타",
  "0013010": NO_LIMIT,
};

const SCHOOL: Table = {
  "0049001": "고졸 미만",
  "0049002": "고교 재학",
  "0049003": "고졸 예정",
  "0049004": "고교 졸업",
  "0049005": "대학 재학",
  "0049006": "대졸 예정",
  "0049007": "대학 졸업",
  "0049008": "석·박사",
  "0049009": "기타",
  "0049010": NO_LIMIT,
};

const MAJOR: Table = {
  "0011001": "인문계열",
  "0011002": "사회계열",
  "0011003": "상경계열",
  "0011004": "이학계열",
  "0011005": "공학계열",
  "0011006": "예체능계열",
  "0011007": "농산업계열",
  "0011008": "기타",
  "0011009": NO_LIMIT,
};

const SPECIAL: Table = {
  "0014001": "중소기업",
  "0014002": "여성",
  "0014003": "기초생활수급자",
  "0014004": "한부모가정",
  "0014005": "장애인",
  "0014006": "농업인",
  "0014007": "군인",
  "0014008": "지역인재",
  "0014009": "기타",
  "0014010": NO_LIMIT,
};

const MARRIAGE: Table = {
  "0055001": "기혼",
  "0055002": "미혼",
  "0055003": NO_LIMIT,
};

/**
 * Accepts one code or a comma-separated list. Returns "" when blank, and
 * "확인 필요" when a code is unlisted or "제한없음" is mixed with a limit.
 */
function decode(value: unknown, table: Table): string {
  const codes = String(value ?? "").split(",").map((c) => c.trim()).filter(Boolean);
  const labels = [...new Set(codes.map((code) => table[code] ?? UNKNOWN))];
  if (labels.includes(UNKNOWN)) return UNKNOWN;
  if (labels.includes(NO_LIMIT) && labels.length > 1) return UNKNOWN;
  return labels.join(", ");
}

/** "" makes the app show "소득 확인 필요". */
export function incomeLabel(value: unknown): string {
  return INCOME[String(value ?? "").trim()] ?? "";
}

/** "" makes the app show "취업 상태 확인 필요". */
export function jobLabel(value: unknown): string {
  const label = decode(value, JOB);
  if (!label || label === UNKNOWN) return "";
  return label === NO_LIMIT ? "취업 상태 제한없음" : `취업 상태: ${label}`;
}

/** One line per stated limit. An unreadable limit is shown, not hidden. */
export function otherConditions(raw: Record<string, unknown>): string {
  return [
    ["학력", decode(raw.schoolCd, SCHOOL)],
    ["전공", decode(raw.plcyMajorCd, MAJOR)],
    ["특화 요건", decode(raw.sbizCd, SPECIAL)],
    ["결혼 상태", decode(raw.mrgSttsCd, MARRIAGE)],
  ]
    .filter(([, label]) => label && label !== NO_LIMIT)
    .map(([name, label]) => `${name}: ${label}`)
    .join("\n");
}

/** Drafts, pending and rejected policies must not be published. */
export function isApproved(raw: Record<string, unknown>): boolean {
  const status = String(raw.plcyAprvSttsCd ?? "").trim();
  return status === "" || status === APPROVED;
}
