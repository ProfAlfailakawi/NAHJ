import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { generateKeyPairSync, randomBytes } from "node:crypto";
import { EventEmitter } from "node:events";
import express from "express";
import type { AddressInfo } from "node:net";

/*
 * البطاقة الحيّة وطلب الاعتماد الحقيقي — بعميل APNs محاكى؛ لا اتصال بـApple ولا بـGoogle.
 */

const directory = fs.mkdtempSync(path.join(os.tmpdir(), "nahj-live-"));
process.env.NAHJ_DATABASE_PATH = path.join(directory, "live.sqlite");
for (const name of ["APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_TOPIC", "NAHJ_MAIL_PROVIDER", "LIVE_HEARTBEAT_QUEUE", "LIVE_HEARTBEAT_URL", "LIVE_TRIGGER_SA", "LIVE_EVENTS_HOSTS"]) delete process.env[name];

const { apiRouter, authRouter } = await import("./routes.ts");
const { createAccount } = await import("./auth.ts");
const { ensureSubscription } = await import("./billing.ts");
const { createApnsSender } = await import("./apnsPush.ts");
const { saveDevice, setApnsSender } = await import("./nativePush.ts");
const live = await import("./liveApprovals.ts");
const { db } = await import("./db.ts");

const pw = () => ["Live", "Check", "2026"].join("-");
const hex = (c: string) => c.repeat(64);
const NOW = Date.UTC(2026, 11, 9, 9);
const key = generateKeyPairSync("ec", { namedCurve: "prime256v1" }).privateKey.export({ type: "pkcs8", format: "pem" }).toString();
const apnsEnv = { APNS_KEY_P8: key.replace(/\n/g, "\\n"), APNS_KEY_ID: "KEYID12345", APNS_TEAM_ID: "TEAMID1234", APNS_TOPIC: "com.dralfailakawi.nahj" };

type Sent = { token: string; headers: Record<string, string>; aps: any };
function fakeApns(replies: Record<string, number> = {}) {
  const sent: Sent[] = [];
  const connect = () => {
    const client = new EventEmitter() as EventEmitter & { request: Function; close: Function };
    client.close = () => undefined;
    client.request = (headers: Record<string, string>) => {
      const request = new EventEmitter() as EventEmitter & { end: Function; setEncoding: Function };
      request.setEncoding = () => undefined;
      request.end = (body: string) => {
        const token = String(headers[":path"]).split("/").pop() || "";
        sent.push({ token, headers, aps: JSON.parse(body).aps });
        setImmediate(() => { request.emit("response", { ":status": replies[token] || 200 }); request.emit("end"); });
      };
      return request;
    };
    return client;
  };
  setApnsSender(createApnsSender({ env: () => apnsEnv, connect: connect as never }));
  return sent;
}

const approval = (id: string, over: Record<string, unknown> = {}) => ({
  id, status: "pending", riskLevel: "high", requiredRole: "manager", requestedAt: new Date(NOW - 3600_000).toISOString(),
  actionName: "issuePaymentInvoice", reasonCode: "POL-FIN-02", ...over,
});

const manager = await createAccount({ email: "mgr@live.test", name: "مدير", password: pw(), role: "manager" });
const admin = await createAccount({ email: "adm@live.test", name: "مشرف", password: pw(), role: "admin" });
const manager2 = await createAccount({ email: "mgr2@live.test", name: "مدير ثانٍ", password: pw(), role: "manager" });
const owner = await createAccount({ email: "own@live.test", name: "مالك", password: pw(), role: "owner" });
const operator = await createAccount({ email: "op@live.test", name: "موظف", password: pw(), role: "operator" });
const clearTokens = () => { for (const c of "cdefab0123456789") { live.removeLiveToken(hex(c)); live.removeStartToken(hex(c)); } };

test("only real requests count: never a seed time, the simulator, or a decided one", () => {
  assert.equal(live.isLiveApproval(approval("a")), true);
  assert.equal(live.isLiveApproval(approval("b", { requestedAt: "اليوم، 10:28 ص" })), false);
  assert.equal(live.isLiveApproval(approval("c", { requestedAt: "الآن" })), false);
  assert.equal(live.isLiveApproval(approval("d", { payload: { channel: "simulator" } })), false);
  assert.equal(live.isLiveApproval(approval("e", { status: "approved" })), false);
  const seeded = db.approvalRequests.filter(a => a.status === "pending");
  assert.ok(seeded.length > 0, "the seed has a pending request");
  assert.equal(live.liveStateFor(seeded, true), null, "and it never reaches a Lock Screen");
});

test("each account counts what it may decide, with a general kind and no names", () => {
  const list = [
    approval("a", { riskLevel: "medium" }),
    approval("b", { riskLevel: "critical", requiredRole: "owner", actionName: "issueRefund", workTitle: "استرداد لسارة 900 د.ك" }),
  ];
  assert.equal(live.liveStateFor(list, true, NOW, "admin")!.pending, 2);
  assert.equal(live.liveStateFor(list, true, NOW, "admin")!.kind, "refund");
  const mine = live.liveStateFor(list, true, NOW, "manager")!;
  assert.deepEqual([mine.pending, mine.risk, mine.kind], [1, 1, "money"]);
  assert.equal(live.liveStateFor(list, true, NOW, "operator"), null);
  assert.ok(!JSON.stringify(live.liveStateFor(list, true, NOW)).includes("سارة"));
});

/* السيناريوهات نفسها يقرؤها اختبار Swift (NahjLiveSelfRaisedTests): الخادم والتطبيق لا يختلفان. */
const selfRaised = JSON.parse(fs.readFileSync(path.join(process.cwd(), "apple/NativeTests/Tests/NativeCoreTests/nahj-live-self-raised.json"), "utf8")) as
  { account: string; cases: Array<{ name: string; role: string; requestedBy: string | null; channel: string | null; counted: boolean }> };

test("only where the server forbids deciding is a self-raised request left out (shared scenarios with Swift)", () => {
  for (const c of selfRaised.cases) {
    const one = approval("x", { requiredRole: "manager", ...(c.requestedBy ? { requestedBy: c.requestedBy } : {}), ...(c.channel ? { payload: { channel: c.channel } } : {}) });
    const state = live.liveStateFor([one], true, NOW, c.role, selfRaised.account);
    assert.equal(state !== null, c.counted, c.name);
  }
});

test("a self-raised MCP request is not pushed to or started on its non-owner requester, but the owner and others still get it", async () => {
  clearTokens();
  const sent = fakeApns();
  saveDevice(admin.id, hex("9"));
  const mine = approval("mine", { requestedBy: manager.id, riskLevel: "critical", payload: { channel: "mcp" } });
  const theirs = approval("theirs", { requestedBy: operator.id, riskLevel: "medium", payload: { channel: "mcp" } });
  const both = [mine, theirs];
  const forManager = live.liveStateFor(both, true, NOW, "manager", manager.id)!;
  assert.deepEqual([forManager.pending, forManager.risk, forManager.top], [1, 1, "theirs"]);
  assert.equal(live.liveStateFor([mine], true, NOW, "manager", manager.id), null, "only their own: no card");
  assert.equal(live.liveStateFor(both, true, NOW, "admin", admin.id)!.pending, 2, "another approver counts both");
  assert.equal(live.liveStateFor(both, true, NOW, "owner", manager.id)!.pending, 2, "an owner is the one who may decide their own");

  live.saveLiveToken(manager.id, hex("c"), true, { activityId: "M1" }, NOW);
  live.saveLiveToken(admin.id, hex("d"), true, { activityId: "A1" }, NOW);
  await live.publishLive(both, NOW);
  assert.deepEqual(Object.fromEntries(sent.map(s => [s.token, s.aps["content-state"].pending])), { [hex("c")]: 1, [hex("d")]: 2 });

  clearTokens();
  sent.length = 0;
  live.saveStartToken(manager.id, hex("e"), true, "phone-1", NOW);
  live.saveStartToken(admin.id, hex("f"), true, "phone-2", NOW);
  await live.publishLive([mine], NOW, { opened: ["mine"] });
  assert.deepEqual(sent.map(s => s.token), [hex("f")], "the requester's phone is left alone");

  /* the same request raised outside MCP is the requester's to decide: they keep it */
  clearTokens();
  sent.length = 0;
  live.saveStartToken(manager.id, hex("e"), true, "phone-1", NOW);
  await live.publishLive([approval("up", { requestedBy: manager.id, riskLevel: "critical", payload: { channel: "upload" } })], NOW, { opened: ["up"] });
  assert.deepEqual(sent.map(s => s.token), [hex("e")]);
  clearTokens();
});

test("a remote start asks the system for the new card's update token", () => {
  const state = live.liveStateFor([approval("a")], true, NOW)!;
  assert.equal(live.startPayload(state, false, NOW).aps["input-push-token"], 1);
  assert.equal((live.livePayload(state, true, NOW).aps as Record<string, unknown>)["input-push-token"], undefined, "updates do not carry it");
});

test("the remote-start alert names the request and the emergency pause; content-state is untouched", () => {
  const state = live.liveStateFor([approval("a", { riskLevel: "high", actionName: "issuePaymentInvoice" })], true, NOW)!;
  const text = live.startAlertText(state, { workTitle: "فاتورة K-Net تنتظر اعتماداً", amountKwd: 640 })!;
  assert.match(text.title, /^طلب عالي الخطورة:.*640 د\.ك$/);
  assert.equal(text.body, "فاتورة K-Net تنتظر اعتماداً");
  const payload = live.startPayload(state, false, NOW, text).aps;
  assert.deepEqual([payload.alert.title, payload.alert.body], [text.title, text.body]);
  assert.deepEqual(payload["content-state"], state, "content-state does not change");
  assert.equal(live.startAlertText(state, null), null, "no data: the old generic text");
  assert.equal(live.startPayload(state, false, NOW).aps.alert.title, "طلب عالي الخطورة بانتظارك");
  const emergency = { pending: 3, n: 3, risk: 0, arabic: true, moment: "emergency" as const, stage: "waiting" as const };
  const stop = live.startAlertText(emergency, { by: "سارة", reason: "خطأ في الرواتب" })!;
  assert.deepEqual([stop.title, stop.body], ["🛑 إيقاف طارئ فعّال", "أوقفه سارة: خطأ في الرواتب"]);
  assert.equal(live.startAlertText({ ...state, arabic: false }, { workTitle: "x" }), null);
});

test("a missing heartbeat configuration is said once in the log, not silently", async () => {
  const warnings: string[] = [];
  const original = console.warn;
  console.warn = (...args: unknown[]) => { warnings.push(args.join(" ")); };
  try {
    live.resetHeartbeatWarning();
    assert.equal(await live.bookHeartbeat(false, NOW, {}), false);
    assert.equal(await live.bookHeartbeat(true, NOW, {}), false);
  } finally { console.warn = original; }
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /LIVE_HEARTBEAT_QUEUE/);
  assert.match(warnings[0], /setup-live-activity-events\.sh/);
});

/* العقد بين اللغتين: هذا الملف يفكّه اختبار Swift (NahjLiveContractTests). تغيير حقلٍ هنا يكسره هناك. */
test("the content-state contract matches the file the Swift test decodes", () => {
  const file = path.join(process.cwd(), "apple/NativeTests/Tests/NativeCoreTests/nahj-live-contract.json");
  const kinds = [["issueRefund", ""], ["issuePaymentInvoice", ""], ["خصم إضافي", ""], ["exportPatientRecord", "CMP-MED-REDACT"], ["إرسال عرض", ""], ["notifyFamily", ""], ["createApplicationRecord", "POL-FIN-02"], ["openMatter", ""]]
    .map(([action, reason]) => ({ action, reason, kind: live.liveKind(action, reason) }));
  const now = Math.floor(NOW / 1000);
  const state = live.liveStateFor([approval("a")], true, NOW)!;
  const produced = {
    appleEpoch: live.APPLE_EPOCH, staleAfter: live.LIVE_STALE_SECONDS, now,
    update: live.livePayload(state, true, NOW).aps,
    start: live.startPayload(state, true, NOW).aps,
    end: live.livePayload(null, false, NOW).aps,
    kinds,
  };
  if (process.env.NAHJ_WRITE_CONTRACT) fs.writeFileSync(file, JSON.stringify(produced, null, 2) + "\n");
  assert.deepEqual(JSON.parse(fs.readFileSync(file, "utf8")), JSON.parse(JSON.stringify(produced)));
});

test("a card follows its account: changes, priority, heartbeat before stale, end", async () => {
  clearTokens();
  const sent = fakeApns();
  live.saveLiveToken(manager.id, hex("c"), true, { activityId: "A1" }, NOW);
  live.saveLiveToken(operator.id, hex("d"), true, {}, NOW);
  const one = [approval("a", { riskLevel: "medium" })];
  await live.publishLive(one, NOW);
  assert.equal(sent.length, 1, "a non-approver's token is dropped, not pushed");
  assert.equal(sent[0].headers["apns-push-type"], "liveactivity");
  assert.equal(sent[0].headers["apns-topic"], "com.dralfailakawi.nahj.push-type.liveactivity");
  assert.equal(sent[0].headers["apns-priority"], "10");
  assert.equal(sent[0].aps.alert, undefined);

  await live.publishLive(one, NOW + 60_000);
  assert.equal(sent.length, 1, "unchanged: nothing");
  await live.publishLive(one, NOW + live.LIVE_BEAT_MS);
  assert.equal(sent.length, 2, "still unchanged after two hours: renewed before the card goes stale");
  assert.equal(sent[1].headers["apns-priority"], "5");
  assert.ok(sent[1].aps["stale-date"] > (NOW + live.LIVE_BEAT_MS) / 1000);

  await live.publishLive([...one, approval("b", { riskLevel: "critical" })], NOW + live.LIVE_BEAT_MS + 1000);
  assert.equal(sent[2].headers["apns-priority"], "10");
  await live.publishLive(one, NOW + live.LIVE_BEAT_MS + 2000);
  assert.equal(sent[3].headers["apns-priority"], "5", "a smaller count is not urgent");

  const done = await live.publishLive([approval("a", { status: "approved" })], NOW + live.LIVE_BEAT_MS + 3000);
  assert.equal(done.ended, 1);
  assert.equal(sent[4].aps.event, "end");
  await live.publishLive(one, NOW + live.LIVE_BEAT_MS + 4000);
  assert.equal(sent.length, 5, "the token went with the card");
});

test("a new high-risk request starts a card once per device; lower risk never does", async () => {
  clearTokens();
  const sent = fakeApns();
  live.saveStartToken(manager.id, hex("e"), true, "phone-1", NOW);
  live.saveStartToken(admin.id, hex("f"), false, "phone-2", NOW);
  saveDevice(admin.id, hex("9"));

  await live.publishLive([approval("m", { riskLevel: "medium" })], NOW, { opened: ["m"] });
  assert.equal(sent.length, 0);

  const high = [approval("h", { requiredRole: "owner" })];
  await live.publishLive(high, NOW, { opened: ["h"] });
  assert.deepEqual(sent.map(s => s.token), [hex("f")], "only who may decide it");
  assert.equal(sent[0].aps.event, "start");
  assert.equal(sent[0].aps["attributes-type"], "NahjLiveAttributes");
  assert.equal(sent[0].aps.alert.sound, undefined, "the approval alert already sounds on that account");

  const two = [...high, approval("h2")];
  await live.publishLive(two, NOW + 1000, { opened: ["h2"] });
  assert.deepEqual(sent.map(s => s.token), [hex("f"), hex("e")], "no second start for the same device");
  assert.equal(sent[1].aps.alert.sound, "default");

  /* البطاقة سُجّلت ثم أُزيلت: يعود البدء متاحاً. */
  live.saveLiveToken(admin.id, hex("a"), false, { deviceId: "phone-2" }, NOW + 2000);
  await live.publishLive(two, NOW + 3000, { opened: ["h2"] });
  assert.equal(sent.filter(s => s.aps.event === "start").length, 2);
  live.removeLiveToken(hex("a"));
  await live.publishLive(two, NOW + 4000, { opened: ["h2"] });
  assert.equal(sent.at(-1)!.token, hex("f"));
});

test("a token APNs no longer knows is forgotten, and a long token is accepted", async () => {
  clearTokens();
  const long = "ab".repeat(130);
  const sent = fakeApns({ [long]: 410 });
  live.saveLiveToken(manager.id, long, true, {}, NOW);
  await live.publishLive([approval("a")], NOW);
  assert.equal(sent.length, 1, "260 hex characters are sent, not rejected by the sender");
  await live.publishLive([approval("a"), approval("b")], NOW);
  assert.equal(sent.length, 1);
});

test("the heartbeat task is booked only when configured, and its route only for its own account", async () => {
  assert.equal(await live.bookHeartbeat(false, NOW, {}), false);
  const calls: Array<{ url: string; body?: any }> = [];
  const request = (async (url: string, init?: any) => {
    calls.push({ url, body: init?.body ? JSON.parse(init.body) : undefined });
    return { ok: !url.includes("cloudtasks"), status: url.includes("cloudtasks") ? 409 : 200, json: async () => ({ access_token: "x" }) };
  }) as never;
  const env = { LIVE_HEARTBEAT_QUEUE: "projects/p/locations/l/queues/q", LIVE_HEARTBEAT_URL: "https://nahj-os.web.app/api/live/heartbeat", LIVE_TRIGGER_SA: "nahj-live-trigger@p.iam.gserviceaccount.com" };
  assert.equal(await live.bookHeartbeat(false, NOW, env, request), true, "409 means already booked");
  const task = calls[1].body.task;
  const wait = Date.parse(task.scheduleTime) - NOW;
  assert.ok(wait >= live.LIVE_BEAT_MS && wait < live.LIVE_STALE_SECONDS * 1000, "after two hours, before stale");
  assert.equal(task.httpRequest.oidcToken.serviceAccountEmail, env.LIVE_TRIGGER_SA);

  const sa = env.LIVE_TRIGGER_SA, hosts = "nahj-os.web.app";
  const good = { email: sa, email_verified: true, aud: env.LIVE_HEARTBEAT_URL };
  assert.equal(live.triggerClaimsAllowed(good, sa, hosts), true);
  assert.equal(live.triggerClaimsAllowed({ ...good, email: "other@p" }, sa, hosts), false);
  assert.equal(live.triggerClaimsAllowed({ ...good, aud: "https://evil.example/x" }, sa, hosts), false);
  assert.equal(live.triggerClaimsAllowed(good, "", hosts), false);

  const app = express();
  app.use(express.json());
  app.use("/api/live", live.registerPublicLiveRoutes(express.Router()));
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/api/live`;
  const post = (route: string, body: unknown, headers: Record<string, string> = {}) =>
    fetch(`${base}${route}`, { method: "POST", headers: { "content-type": "application/json", ...headers }, body: JSON.stringify(body) });
  try {
    assert.equal((await post("/heartbeat", {})).status, 401);
    live.setTriggerVerifier(async () => good);
    assert.equal((await post("/heartbeat", {}, { authorization: "Bearer t" })).status, 403, "not configured: nobody");
    process.env.LIVE_TRIGGER_SA = sa; process.env.LIVE_EVENTS_HOSTS = hosts;
    assert.equal((await post("/heartbeat", {}, { authorization: "Bearer t" })).status, 200);
    /* إلغاء التسجيل بلا جلسة: بالتوكن وحده، ولا يفعل غير الحذف. */
    clearTokens();
    live.saveLiveToken(manager.id, hex("c"), true);
    assert.equal((await post("/unregister", { token: "zz" })).status, 400);
    assert.equal((await post("/unregister", { token: hex("c"), activityId: "A1" })).status, 200);
    assert.equal(live.removeLiveToken(hex("c")), 0);
    assert.equal((await post("/start-token/remove", { token: hex("d") })).status, 200);
  } finally {
    delete process.env.LIVE_TRIGGER_SA; delete process.env.LIVE_EVENTS_HOSTS;
    server.close();
  }
});

test("a gated MCP invoice opens one real request, notifies who decides, and is spent once after approval", async () => {
  clearTokens();
  ensureSubscription();
  const sent = fakeApns();
  saveDevice(manager.id, hex("8"));
  live.saveStartToken(manager.id, hex("e"), true, "phone-1");
  const app = express();
  app.use(express.json());
  app.use("/api/live", live.registerPublicLiveRoutes(express.Router()));
  app.use("/api/auth", authRouter);
  app.use("/api", apiRouter);
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/api`;
  const session = async (email: string) => {
    const login = await fetch(`${base}/auth/login`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ email, password: pw() }) });
    const cookie = (login.headers.getSetCookie?.() || []).map(c => c.split(";")[0]).join("; ");
    const { csrfToken } = await login.json() as { csrfToken: string };
    return async (url: string, body?: unknown) => {
      const response = await fetch(`${base}${url}`, body === undefined ? { headers: { cookie } } : { method: "POST", headers: { "content-type": "application/json", cookie, "x-csrf-token": csrfToken }, body: JSON.stringify(body) });
      return { status: response.status, json: await response.json() as any };
    };
  };
  try {
    const asOperator = await session("op@live.test");
    const asManager = await session("mgr@live.test");
    const asOwner = await session("own@live.test");
    const student = `طالب ${randomBytes(3).toString("hex")}`;
    const invoice = (extra: Record<string, unknown> = {}) => asOperator("/mcp/tools/call", { name: "knet_create_invoice", arguments: { studentName: student, amountKwd: 640, ...extra } });

    const first = (await invoice()).json.execution.result;
    assert.equal(first.status, "PAUSED_PENDING_APPROVAL");
    const id = first.approvalRequestId;
    assert.ok(id, "the request is opened");
    assert.equal((await invoice()).json.execution.result.approvalRequestId, id, "the same call does not open another");

    const stored = db.approvalRequests.find(a => a.id === id)!;
    assert.equal(live.isLiveApproval(stored), true);
    assert.ok(!stored.workTitle.includes(student) && !stored.workTitle.includes("640"));
    const alerts = sent.filter(s => s.headers["apns-push-type"] === "alert");
    assert.deepEqual(alerts.map(a => a.token).sort(), [hex("8"), hex("9")], "the manager and the admin, not the operator");
    assert.ok(!JSON.stringify(alerts[0].aps).includes(student));
    assert.equal(sent.filter(s => s.aps.event === "start").length, 1, "and the card starts remotely");

    const register = await asManager("/push/live-activity", { token: hex("c"), arabic: "false", activityId: "A1", deviceId: "phone-1" });
    assert.equal(register.status, 200);
    const card = sent.at(-1)!;
    assert.deepEqual([card.token, card.headers["apns-priority"], card.aps["content-state"].pending, card.aps["content-state"].arabic], [hex("c"), "5", 1, false]);
    assert.equal((await asManager("/push/live-start-token", { token: hex("e"), deviceId: "phone-1", arabic: "true" })).status, 200);
    assert.deepEqual((await asManager("/push/live-state")).json.state, { pending: 1, risk: 2, kind: "money", count: 1, others: 0, since: Math.round(Date.parse(stored.requestedAt)) });
    assert.equal((await asOperator("/push/live-state")).json.state, null);

    const androidToken = "F".repeat(120), androidDevice = "a1".repeat(16), androidGeneration = "b2".repeat(16);
    const android = await asManager("/push/android-token", { fcmToken: androidToken, deviceId: androidDevice, registrationId: androidGeneration });
    assert.equal(android.status, 200);
    assert.match(android.json.deviceKey, /^[a-f0-9]{48}$/);
    assert.equal((await asManager("/push/android-token", { fcmToken: androidToken, deviceId: androidDevice, registrationId: androidGeneration, deviceKey: android.json.deviceKey })).status, 200);
    const removed = await fetch(`${base}/live/android-token/remove`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ fcmToken: androidToken, deviceId: androidDevice, registrationId: androidGeneration }) });
    assert.equal(removed.status, 200, "the public endpoint only revokes the matching device generation");
    assert.equal((await asManager("/push/android-token", { fcmToken: androidToken, deviceId: androidDevice, registrationId: androidGeneration, deviceKey: android.json.deviceKey })).status, 409, "a revoked generation cannot re-register");

    const decided = await asManager(`/approvals/${id}/decide`, { decision: "approved", comments: "موافق بعد المراجعة" });
    assert.equal(decided.status, 200);
    assert.equal(decided.json.executionResult, null, "approving records the decision; the client executes");
    assert.equal(sent.at(-1)!.aps.event, "end", "the card ends with the last decision, inside the request");

    const issued = (await invoice({ approvalToken: id })).json.execution.result;
    assert.ok(issued.paymentUrl);
    assert.equal((await invoice({ approvalToken: id })).json.execution.result.status, "PAUSED_PENDING_APPROVAL", "single use");
    assert.equal(db.approvalRequests.filter(a => a.status === "pending" && a.payload?.channel === "mcp").length, 0, "a refused token opens nothing");

    /* فصل المهام والاسم الفارغ وعزل الطالبين. */
    const call = (who: typeof asOperator, args: Record<string, unknown>) => who("/mcp/tools/call", { name: "knet_create_invoice", arguments: args });
    assert.equal((await call(asOperator, { studentName: " ", amountKwd: 700 })).json.execution.result.approvalRequestId, undefined, "a blank name opens nothing");
    const mine = (await call(asManager, { studentName: `${student} ب`, amountKwd: 700 })).json.execution.result.approvalRequestId;
    const theirs = (await call(asOperator, { studentName: `${student} ب`, amountKwd: 700 })).json.execution.result.approvalRequestId;
    assert.ok(mine && theirs && mine !== theirs, "the same invoice by another account is its own request");
    assert.equal((await asManager(`/approvals/${mine}/decide`, { decision: "approved", comments: "أوافق على طلبي" })).status, 403, "no self-approval");
    assert.equal((await asOwner(`/approvals/${mine}/decide`, { decision: "approved", comments: "المالك الوحيد" })).status, 200);
    const ownerOwn = (await call(asOwner, { studentName: `${student} ج`, amountKwd: 800 })).json.execution.result.approvalRequestId;
    assert.equal((await asOwner(`/approvals/${ownerOwn}/decide`, { decision: "approved", comments: "المالك الوحيد" })).status, 200, "a sole owner can still approve their own");
    assert.match(db.approvalRequests.find(a => a.id === mine)!.id, /^appr_mcp_[0-9a-f-]{36}$/);
  } finally {
    server.close();
  }
});
