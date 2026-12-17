import { test } from "node:test";
import assert from "node:assert/strict";
import { getFirebaseStatus, syncDocToFirestore } from "./firebase.ts";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status });

test("the mirror writes as the service account and merges, never replaces", async () => {
  const previous = process.env.NAHJ_FIREBASE_SYNC;
  delete process.env.NAHJ_FIREBASE_SYNC;
  const calls: Array<{ url: string; init: RequestInit }> = [];
  let reply = () => json({});
  const fetcher = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return url.startsWith("http://metadata.google.internal/") ? json({ access_token: "sa-token", expires_in: 3600 }) : reply();
  }) as unknown as typeof fetch;

  try {
    const data = { name: "a", n: 2, r: 0.5, gone: undefined, list: [true, null], nested: { "مفتاح": "v", empty: {} } };
    assert.equal(await syncDocToFirestore("skills", "s1", data, fetcher), true);

    const commit = calls.at(-1)!;
    assert.match(commit.url, /^https:\/\/firestore\.googleapis\.com\/v1\/projects\/[^/]+\/databases\/[^/]+\/documents:commit$/);
    assert.equal((commit.init.headers as Record<string, string>).Authorization, "Bearer sa-token");
    const [write] = JSON.parse(String(commit.init.body)).writes;
    assert.match(write.update.name, /\/documents\/skills\/s1$/);
    assert.deepEqual(write.updateMask.fieldPaths, ["name", "n", "r", "list", "nested.`مفتاح`", "nested.empty"]);
    assert.deepEqual(write.update.fields.n, { integerValue: "2" });
    assert.deepEqual(write.update.fields.r, { doubleValue: 0.5 });
    assert.deepEqual(write.update.fields.list, { arrayValue: { values: [{ booleanValue: true }, { nullValue: null }] } });
    assert.equal(getFirebaseStatus().connected, true);

    reply = () => json({ error: { status: "PERMISSION_DENIED", message: "no role" } }, 403);
    assert.equal(await syncDocToFirestore("skills", "s1", data, fetcher), false);
    assert.equal(getFirebaseStatus().connected, false);
    assert.match(getFirebaseStatus().error ?? "", /PERMISSION_DENIED/);
  } finally {
    if (previous !== undefined) process.env.NAHJ_FIREBASE_SYNC = previous;
  }
});
