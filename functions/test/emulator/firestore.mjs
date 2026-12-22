// Run with `npm run test:emulator`. Needs Java; never touches a real project.
import assert from "node:assert/strict";
import test from "node:test";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { loadCatalog, publishCatalog } from "../../lib/catalog.js";
import { normalizePolicy } from "../../lib/policy.js";
import { consumeQuota, QuotaExceeded } from "../../lib/usage.js";

const host = process.env.FIRESTORE_EMULATOR_HOST;
assert.ok(host, "Firestore 에뮬레이터에서만 실행할 수 있습니다.");
const projectId = "demo-youth-guide";
initializeApp({ projectId });
const db = getFirestore();

// Plain REST calls without credentials go through the security rules.
const rest = (path, init) =>
  fetch(
    `http://${host}/v1/projects/${projectId}/databases/(default)/documents/${path}`,
    init,
  );

const policies = (count) =>
  Array.from({ length: count }, (_, i) =>
    normalizePolicy({ plcyNo: `${i}`, plcyNm: "정책", plcyExplnCn: "가".repeat(1500) }),
  );

test("publishes several chunks, keeps one old version and loads them", async () => {
  await publishCatalog(db, policies(1), "v1");
  await publishCatalog(db, policies(2), "v2");
  await publishCatalog(db, policies(300), "v3");
  const docs = await db.collection("policyCatalog").listDocuments();
  assert.deepEqual(docs.map((doc) => doc.id).sort(), ["current", "v2", "v3"]);
  const current = (await db.doc("policyCatalog/current").get()).data();
  assert.equal(current.version, "v3");
  assert.ok(current.chunkCount > 1);
  assert.deepEqual(await loadCatalog(db), policies(300));
});

test("rules: policies are read-only and everything else is private", async () => {
  const write = {
    method: "PATCH",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ fields: { version: { stringValue: "bad" } } }),
  };
  assert.equal((await rest("policyCatalog/current")).status, 200);
  assert.equal((await rest("policyCatalog/v3/chunks/0000")).status, 200);
  assert.equal((await rest("policyCatalog/current", write)).status, 403);
  assert.equal((await rest("policyCatalog/v3/chunks/0000", write)).status, 403);
  assert.equal((await rest("aiUsage/any")).status, 403);
  assert.equal((await rest("aiUsage/any", write)).status, 403);
});

test("daily limits apply per user and to the whole app", async () => {
  const limits = { user: 2, app: 3 };
  const use = (uid, day = "20261130") => consumeQuota(db, uid, day, limits);
  await use("a");
  await use("a");
  await assert.rejects(use("a"), QuotaExceeded);
  await use("b");
  await assert.rejects(use("c"), QuotaExceeded);
  await use("a", "20261201");
});
