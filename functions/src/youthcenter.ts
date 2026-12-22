import { isApproved } from "./codes.js";
import { normalizePolicy, type StoredPolicy } from "./policy.js";

const ENDPOINT = "https://www.youthcenter.go.kr/go/ythip/getPlcy";
const PAGE_SIZE = 100;
const MAX_PAGES = 200;
const REQUEST_GAP_MS = 1000; // Rapid consecutive calls are reported to get 403.
/**
 * Waits before asking for the same page again. Nightly syncs on 2 and 3 Dec
 * 2026 got 403 midway through (pages 28 and 14) and kept the old list. The
 * worst case adds under a minute per page, within the function's 540 s.
 */
const RETRY_DELAYS_MS = [5_000, 15_000, 30_000];

/** A failure that may pass: the API limiting requests, or a network fault. */
class TemporaryError extends Error {}

interface Page {
  total: number;
  items: Record<string, unknown>[];
}

/** Errors never include the request URL, because it carries the API key. */
async function fetchPage(
  apiKey: string,
  pageNum: number,
  fetchImpl: typeof fetch,
): Promise<Page> {
  const url = new URL(ENDPOINT);
  url.searchParams.set("apiKeyNm", apiKey);
  url.searchParams.set("pageNum", String(pageNum));
  url.searchParams.set("pageSize", String(PAGE_SIZE));
  url.searchParams.set("rtnType", "json");

  let response: Response;
  try {
    response = await fetchImpl(url, { signal: AbortSignal.timeout(30_000) });
  } catch {
    throw new TemporaryError(`온통청년 API 연결 실패 (page ${pageNum})`);
  }
  if (!response.ok) {
    const message = `온통청년 API HTTP ${response.status} (page ${pageNum})`;
    // 403 is how this API refuses too many requests.
    const temporary = [403, 429].includes(response.status) || response.status >= 500;
    throw temporary ? new TemporaryError(message) : new Error(message);
  }
  let body: any;
  try {
    body = await response.json();
  } catch {
    throw new Error(`온통청년 API 응답이 JSON이 아닙니다 (page ${pageNum})`);
  }
  const items = body?.result?.youthPolicyList;
  const total = Number(body?.result?.pagging?.totCount);
  if (!Array.isArray(items) || !Number.isInteger(total)) {
    throw new Error(
      `온통청년 API 응답 형식이 다릅니다 (page ${pageNum}, resultCode ${body?.resultCode})`,
    );
  }
  return { total, items };
}

/** Asks again after a pause while the failure may pass. */
async function fetchPageWithRetry(
  apiKey: string,
  pageNum: number,
  fetchImpl: typeof fetch,
  retryDelaysMs: number[],
  onRetry: (message: string) => void,
): Promise<Page> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await fetchPage(apiKey, pageNum, fetchImpl);
    } catch (error) {
      if (!(error instanceof TemporaryError) || attempt >= retryDelaysMs.length) {
        throw error;
      }
      onRetry(error.message);
      await new Promise((resolve) => setTimeout(resolve, retryDelaysMs[attempt]));
    }
  }
}

/** Fetches every policy, or throws. A partial list is never returned. */
export async function fetchAllPolicies(
  apiKey: string,
  {
    fetchImpl = fetch,
    gapMs = REQUEST_GAP_MS,
    retryDelaysMs = RETRY_DELAYS_MS,
    onRetry = (_message: string) => {},
  } = {},
): Promise<StoredPolicy[]> {
  const policies = new Map<string, StoredPolicy>();
  const unapproved = new Set<string>();
  let received = 0;
  let total = 0;
  for (let pageNum = 1; pageNum <= MAX_PAGES; pageNum++) {
    if (pageNum > 1) await new Promise((resolve) => setTimeout(resolve, gapMs));
    const page = await fetchPageWithRetry(apiKey, pageNum, fetchImpl, retryDelaysMs, onRetry);
    total = page.total;
    received += page.items.length;
    for (const raw of page.items) {
      const policy = normalizePolicy(raw);
      if (!policy) continue;
      if (isApproved(raw)) {
        policies.set(policy.plcyNo, policy);
      } else {
        unapproved.add(policy.plcyNo);
      }
    }
    if (received >= total || page.items.length === 0) break;
  }
  if (total === 0 || received < total) {
    throw new Error(`온통청년 정책을 모두 받지 못했습니다 (${received}/${total})`);
  }
  // Repeated pages (e.g. a pageNum the API ignores) would pass the count above.
  // Unapproved policies were read correctly, so they count as valid here.
  if (policies.size === 0 || policies.size + unapproved.size < total * 0.9) {
    throw new Error(`유효한 정책이 너무 적습니다 (${policies.size}/${total})`);
  }
  return [...policies.values()];
}
