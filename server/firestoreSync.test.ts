import { test } from "node:test";
import assert from "node:assert/strict";
import { flushMirror, getFirebaseStatus, queueMirror, syncDocToFirestore, syncDocsToFirestore } from "./firebase.ts";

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

const withSync = async (run: () => Promise<void>) => {
  const previous = process.env.NAHJ_FIREBASE_SYNC;
  delete process.env.NAHJ_FIREBASE_SYNC;
  try { await run(); } finally { if (previous !== undefined) process.env.NAHJ_FIREBASE_SYNC = previous; }
};

test("many documents go in one request, and a passing failure is retried", () => withSync(async () => {
  const commits: any[] = [];
  let failures = 2;
  const fetcher = (async (url: string, init: RequestInit) => {
    if (url.startsWith("http://metadata")) return json({ access_token: "t", expires_in: 3600 });
    commits.push(JSON.parse(String(init.body)).writes);
    if (failures-- > 0) throw new DOMException("The operation was aborted due to timeout", "TimeoutError");
    return json({});
  }) as unknown as typeof fetch;
  assert.equal(await syncDocsToFirestore([["skills", "a", { n: 1 }], ["skills", "b", { n: 2 }], ["users", "c", { n: 3 }]], fetcher, 0), true);
  assert.equal(commits.length, 3);
  assert.equal(commits[2].length, 3);
  assert.equal(getFirebaseStatus().connected, true);
}));

test("a refused write is not retried", () => withSync(async () => {
  let commits = 0;
  const fetcher = (async (url: string) => {
    if (url.startsWith("http://metadata")) return json({ access_token: "t", expires_in: 3600 });
    commits++;
    return json({ error: { status: "PERMISSION_DENIED", message: "no role" } }, 403);
  }) as unknown as typeof fetch;
  assert.equal(await syncDocsToFirestore([["skills", "a", { n: 1 }]], fetcher, 0), false);
  assert.equal(commits, 1);
}));

test("a background write that fails waits in the queue and is sent later", async () => {
  /* تُصفّ والمزامنة موقوفة، فتفشل كما يفشل الاتصال، ثم تُرسل حين تعود. */
  const previous = process.env.NAHJ_FIREBASE_SYNC;
  process.env.NAHJ_FIREBASE_SYNC = "off";
  const blocked = (async () => { throw new Error("offline"); }) as unknown as typeof fetch;
  const original = globalThis.fetch;
  globalThis.fetch = blocked;
  try {
    queueMirror("auditEvents", "e1", { v: 1 });
    queueMirror("auditEvents", "e1", { v: 2 });
    queueMirror("auditEvents", "e2", { v: 1 });
    assert.equal(await flushMirror(), false);
  } finally {
    globalThis.fetch = original;
    if (previous === undefined) delete process.env.NAHJ_FIREBASE_SYNC; else process.env.NAHJ_FIREBASE_SYNC = previous;
  }
  const sent: any[] = [];
  const fetcher = (async (url: string, init: RequestInit) => {
    if (url.startsWith("http://metadata")) return json({ access_token: "t", expires_in: 3600 });
    sent.push(...JSON.parse(String(init.body)).writes);
    return json({});
  }) as unknown as typeof fetch;
  await withSync(async () => { assert.equal(await flushMirror(fetcher), true); });
  assert.deepEqual(sent.map((w) => [w.update.name.split("/").at(-1), w.update.fields.v.integerValue]), [["e1", "2"], ["e2", "1"]]);
});
