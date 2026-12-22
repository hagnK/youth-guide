import { FieldValue, type Firestore } from "firebase-admin/firestore";
import type { StoredPolicy } from "./policy.js";

/**
 * policyCatalog/current                     { version, chunkCount, policyCount, syncedAt }
 * policyCatalog/{version}/chunks/{0000...}  { index, policies: [...] }
 *
 * Policies are grouped so opening the app costs a few reads instead of one per
 * policy. `current` moves only after every chunk of a version is written, so
 * readers see the old list or the new list, never a mixture.
 */
const ROOT = "policyCatalog";
const MAX_CHUNK_BYTES = 600_000; // Firestore's document limit is 1 MiB.
const CACHE_MS = 60_000;

export function chunkPolicies(
  policies: StoredPolicy[],
  maxBytes = MAX_CHUNK_BYTES,
): StoredPolicy[][] {
  const chunks: StoredPolicy[][] = [];
  let chunk: StoredPolicy[] = [];
  let bytes = 0;
  for (const policy of policies) {
    const size = Buffer.byteLength(JSON.stringify(policy));
    if (chunk.length > 0 && bytes + size > maxBytes) {
      chunks.push(chunk);
      chunk = [];
      bytes = 0;
    }
    chunk.push(policy);
    bytes += size;
  }
  if (chunk.length > 0) chunks.push(chunk);
  return chunks;
}

export async function publishCatalog(
  db: Firestore,
  policies: StoredPolicy[],
  version = `v${Date.now()}`,
): Promise<void> {
  const root = db.collection(ROOT);
  const current = root.doc("current");
  const previous = (await current.get()).data()?.version as string | undefined;
  const chunks = chunkPolicies(policies);
  for (const [index, items] of chunks.entries()) {
    await root
      .doc(version)
      .collection("chunks")
      .doc(String(index).padStart(4, "0"))
      .set({ index, policies: items });
  }
  await current.set({
    version,
    chunkCount: chunks.length,
    policyCount: policies.length,
    syncedAt: FieldValue.serverTimestamp(),
  });

  // Keep one earlier version for readers that fetched `current` just before.
  for (const doc of await root.listDocuments()) {
    if (!["current", version, previous].includes(doc.id)) {
      await db.recursiveDelete(doc);
    }
  }
}

let cache: { version: string; checkedAt: number; policies: StoredPolicy[] } | null = null;

export async function loadCatalog(db: Firestore): Promise<StoredPolicy[]> {
  if (cache && Date.now() - cache.checkedAt < CACHE_MS) return cache.policies;
  const current = (await db.collection(ROOT).doc("current").get()).data();
  if (!current) throw new Error("정책 카탈로그가 아직 없습니다.");
  if (cache && cache.version === current.version) {
    cache.checkedAt = Date.now();
    return cache.policies;
  }
  const chunks = await db
    .collection(ROOT)
    .doc(current.version)
    .collection("chunks")
    .orderBy("index")
    .get();
  if (chunks.size !== current.chunkCount) {
    throw new Error("정책 카탈로그가 완전하지 않습니다.");
  }
  const policies = chunks.docs.flatMap((doc) => doc.data().policies as StoredPolicy[]);
  cache = { version: current.version, checkedAt: Date.now(), policies };
  return policies;
}
