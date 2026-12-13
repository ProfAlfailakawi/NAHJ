import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import { createNahjFcmSender, hashedNahjEventKey, nahjLiveFcmData } from "./liveFcm.ts";
import type { LiveState } from "./liveApprovals.ts";

const state: LiveState = { pending: 2, risk: 3, arabic: true, moment: "approvals", n: 2, others: 1, stage: "waiting", since: 800000000, kind: "money", top: "private-id" };
const hash = "a".repeat(64);

test("NAHJ FCM payload is data-only, fixed, opaque, bounded, and carries only a real source time", () => {
  const data = nahjLiveFcmData("start", state, hashedNahjEventKey("approval:secret-id"), hash, 1900000000000, 2);
  assert.ok(data);
  assert.equal(data.liveKind, "approvals");
  assert.equal(data.liveApprovalKind, "money");
  assert.equal(data.liveKey, hashedNahjEventKey("approval:secret-id"));
  assert.equal(data.liveSinceAt, String((800000000 + 978307200) * 1000));
  assert.equal(data.livePending, "2");
  assert.equal(data.liveRisk, "3");
  assert.equal("top" in data, false);
  assert.equal(Object.keys(data).some(key => /title|body|name|url|text/i.test(key)), false);
  assert.equal(Object.values(data).includes("private-id"), false);
  assert.equal(nahjLiveFcmData("update", { ...state, moment: "unknown" as never }, hash, hash, 1, 3), null);
  assert.equal(nahjLiveFcmData("not-a-live-action" as never, state, hash, hash, 1, 3), null);
});

test("NAHJ FCM sender stays off by default and posts only data to the existing Firebase project when enabled", async () => {
  let request: { url: string; init: RequestInit } | undefined;
  const sender = createNahjFcmSender({ enabled: () => false, projectId: () => "nahj-project", token: async () => "access", fetcher: async (url, init = {}) => {
    request = { url: String(url), init }; return new Response("{}", { status: 200 });
  } });
  assert.equal(sender.configured(), false);
  const disabled = await sender.send("x".repeat(100), { a: "1" });
  assert.equal(disabled.ok, false);
  assert.equal(request, undefined);

  const enabled = createNahjFcmSender({ enabled: () => true, projectId: () => "nahj-project", token: async () => "access", fetcher: async (url, init = {}) => {
    request = { url: String(url), init }; return new Response("{}", { status: 200 });
  } });
  assert.equal(enabled.configured(), true);
  assert.deepEqual(await enabled.send("x".repeat(100), { liveVersion: "1" }, false), { ok: true });
  assert.equal(request?.url, "https://fcm.googleapis.com/v1/projects/nahj-project/messages:send");
  const body = JSON.parse(String(request?.init.body));
  assert.deepEqual(Object.keys(body.message), ["token", "data", "android"]);
  assert.equal(body.message.android.priority, "normal");
  assert.equal(body.message.android.ttl, "900s");
});

test("Android delivery remains tied to the authenticated page account and a local device-key hash", () => {
  const bridge = fs.readFileSync("src/lib/nahjLiveFcm.ts", "utf8");
  const notice = fs.readFileSync("google/android/app/src/main/java/kw/edu/nahj/app/NahjLiveNotice.java", "utf8");
  assert.match(bridge, /allowed\.has\(role\)/);
  assert.match(bridge, /\/push\/android-token/);
  assert.match(bridge, /deviceKey:\s*state\.deviceKey/);
  assert.match(notice, /registeredUserId.*targetUser/);
  assert.match(notice, /MessageDigest\.getInstance\("SHA-256"\)/);
  assert.match(notice, /liveDeviceKeyHash/);
  assert.match(notice, /R\.drawable\.ic_stat_nahj_live/);
});
