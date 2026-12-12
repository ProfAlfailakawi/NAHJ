import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { generateKeyPairSync } from "node:crypto";
import { EventEmitter } from "node:events";

/*
 * المرحلة 9 (القسم 6.9): لحظات بطاقة «نهج» على محرك الهدوء. عميل APNs محاكى؛ لا اتصال بـApple.
 * يغطي السيناريوهات الإلزامية: حالة ثابتة ساعتين، بلا اتصال/قراءة قديمة، الإقلاع من الذاكرة، لحظتان معاً،
 * إخفاء ثم حدثٌ جديد، جهازان لحساب واحد، التطبيق مغلقٌ تماماً (بدء عن بُعد مرةً واحدة).
 */

const directory = fs.mkdtempSync(path.join(os.tmpdir(), "nahj-moments-"));
process.env.NAHJ_DATABASE_PATH = path.join(directory, "moments.sqlite");
for (const name of ["APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_TOPIC", "NAHJ_MAIL_PROVIDER", "LIVE_HEARTBEAT_QUEUE", "LIVE_HEARTBEAT_URL", "LIVE_TRIGGER_SA", "LIVE_EVENTS_HOSTS"]) delete process.env[name];

const { createAccount } = await import("./auth.ts");
const { createApnsSender } = await import("./apnsPush.ts");
const { saveDevice, setApnsSender } = await import("./nativePush.ts");
const live = await import("./liveApprovals.ts");
const M = await import("./liveMoments.ts");

const pw = () => ["Mom", "Check", "2026"].join("-");
const hex = (c: string) => c.repeat(64);
const NOW = Date.UTC(2026, 11, 12, 9);
const MIN = 60_000, HOUR = 3_600_000;
const key = generateKeyPairSync("ec", { namedCurve: "prime256v1" }).privateKey.export({ type: "pkcs8", format: "pem" }).toString();
const apnsEnv = { APNS_KEY_P8: key.replace(/\n/g, "\\n"), APNS_KEY_ID: "KEYID12345", APNS_TEAM_ID: "TEAMID1234", APNS_TOPIC: "com.dralfailakawi.nahj" };

type Sent = { token: string; headers: Record<string, string>; aps: any };
function fakeApns() {
  const sent: Sent[] = [];
  const connect = () => {
    const client = new EventEmitter() as EventEmitter & { request: Function; close: Function };
    client.close = () => undefined;
    client.request = (headers: Record<string, string>) => {
      const request = new EventEmitter() as EventEmitter & { end: Function; setEncoding: Function };
      request.setEncoding = () => undefined;
      request.end = (body: string) => {
        sent.push({ token: String(headers[":path"]).split("/").pop() || "", headers, aps: JSON.parse(body).aps });
        setImmediate(() => { request.emit("response", { ":status": 200 }); request.emit("end"); });
      };
      return request;
    };
    return client;
  };
  setApnsSender(createApnsSender({ env: () => apnsEnv, connect: connect as never }));
  return sent;
}

const manager = await createAccount({ email: "m@mom.test", name: "مدير", password: pw(), role: "manager" });
const admin = await createAccount({ email: "a@mom.test", name: "مشرف", password: pw(), role: "admin" });
const admin2 = await createAccount({ email: "a2@mom.test", name: "مشرف ٢", password: pw(), role: "admin" });
const owner = await createAccount({ email: "o@mom.test", name: "مالك", password: pw(), role: "owner" });
const operator = await createAccount({ email: "p@mom.test", name: "موظف", password: pw(), role: "operator" });
const viewer = await createAccount({ email: "v@mom.test", name: "مطّلع", password: pw(), role: "viewer" });
const clear = () => { for (const c of "cdefab0123456789") { live.removeLiveToken(hex(c)); live.removeStartToken(hex(c)); } };

const approval = (id: string, over: Record<string, unknown> = {}) => ({
  id, status: "pending", riskLevel: "high", requiredRole: "manager", requestedAt: new Date(NOW - HOUR).toISOString(),
  actionName: "issuePaymentInvoice", reasonCode: "POL-FIN-02", ...over,
}) as import("./liveMoments.ts").MomentApproval;

const world = (over: Partial<import("./liveMoments.ts").LiveWorld> = {}): import("./liveMoments.ts").LiveWorld => ({
  configured: true, approvals: [], pause: null, escalated: 0, skills: [], connectorsStuck: 0, sessions: [], ...over,
});
const kinds = (w: ReturnType<typeof world>, account: { id: string }, role: string, now = NOW) => M.momentsFor(w, account.id, role, now).map(m => m.kind).sort();
const pausedAt = new Date(NOW - 20 * MIN).toISOString();
const sess = (ownerId: string, ageMs: number, over: Record<string, unknown> = {}) => ({ id: `sess_${NOW - ageMs}_abc12345`, ownerId, status: "recording", events: 4, ...over });

test("nothing is a moment before the institution configured itself (seed data is never a card)", () => {
  const seeded = world({ configured: false, approvals: [approval("a")], pause: { active: true, at: pausedAt, skills: 3 }, escalated: 2, connectorsStuck: 1,
    skills: [{ status: "shadow", autonomyLevel: 3, reliabilityScore: 90, killSwitchActive: false }], sessions: [sess(manager.id, MIN)] });
  assert.deepEqual(M.momentsFor(seeded, manager.id, "manager", NOW), []);
});

test("a decider sees the five operational moments, an employee only their own request and teaching, a viewer nothing", () => {
  const w = world({
    approvals: [approval("a"), approval("mine", { requestedBy: operator.id, requiredRole: "manager" })],
    pause: { active: true, at: pausedAt, skills: 3 }, escalated: 2, connectorsStuck: 1,
    skills: [{ status: "shadow", autonomyLevel: 3, reliabilityScore: 90, killSwitchActive: false }, { status: "practicing", autonomyLevel: 2, reliabilityScore: 70, killSwitchActive: false }],
    sessions: [sess(operator.id, 10 * MIN), sess(manager.id, 5 * MIN)],
  });
  assert.deepEqual(kinds(w, manager, "manager"), ["approvals", "connector", "emergency", "escalated", "teaching", "training"]);
  assert.deepEqual(kinds(w, operator, "operator"), ["request", "teaching"]);
  assert.deepEqual(kinds(w, viewer, "viewer"), []);
  assert.deepEqual(kinds(w, { id: "partner-1" }, "partner"), [], "a partner has no card (commission is a settlement: skipped by the owner's ruling)");
});

test("the written order picks one primary and counts the rest; a hidden event is skipped; a new event shows", () => {
  const w = world({ approvals: [approval("a")], escalated: 1, pause: { active: true, at: pausedAt, skills: 3 } });
  const all = M.momentsFor(w, manager.id, "manager", NOW);
  const pick = M.pickMoment(all);
  assert.equal(pick.primary!.kind, "emergency");
  assert.deepEqual(pick.others.map(m => m.kind), ["approvals", "escalated"]);
  /* the same answer in any input order */
  assert.deepEqual(M.pickMoment([...all].reverse()).primary!.eventKey, pick.primary!.eventKey);
  /* hide the emergency: the next one is the card, the chip says one fewer */
  const hidden = new Set([pick.primary!.eventKey]);
  const next = M.pickMoment(all, hidden);
  assert.equal(next.primary!.kind, "approvals");
  assert.equal(next.others.length, 1);
  /* a NEW emergency (another pause) has another key, so it shows although the old one is hidden */
  const again = M.momentsFor(world({ pause: { active: true, at: new Date(NOW - MIN).toISOString(), skills: 1 } }), manager.id, "manager", NOW);
  assert.equal(M.pickMoment(again, hidden).primary!.kind, "emergency");
  /* only one moment per kind is ever a candidate */
  assert.equal(M.pickMoment([...all, ...all]).others.length, 2);
});

test("a self-raised MCP request is a «my request» card for a non-owner, not an approval; the owner decides their own", () => {
  const mine = approval("m1", { requestedBy: manager.id, payload: { channel: "mcp" }, riskLevel: "critical" });
  const w = world({ approvals: [mine] });
  assert.deepEqual(kinds(w, manager, "manager"), ["request"]);
  assert.deepEqual(kinds(w, owner, "owner"), ["approvals"].concat([]), "the owner decides it");
  assert.deepEqual(kinds(world({ approvals: [mine] }), { id: manager.id }, "manager").length, 1);
});

test("a decision reaches the requester as a short result and then leaves", () => {
  const decided = (ageMs: number, status = "approved") => world({ approvals: [approval("d1", { requestedBy: operator.id, status, decidedAtIso: new Date(NOW - ageMs).toISOString() })] });
  const fresh = M.momentsFor(decided(MIN), operator.id, "operator", NOW);
  assert.deepEqual(fresh.map(m => [m.kind, m.stage]), [["request", "approved"]]);
  assert.ok(M.isFinalMoment(fresh[0]));
  assert.equal(M.momentsFor(decided(MIN, "rejected"), operator.id, "operator", NOW)[0].stage, "rejected");
  assert.deepEqual(M.momentsFor(decided(11 * MIN), operator.id, "operator", NOW), [], "gone after the linger");
  assert.deepEqual(M.momentsFor(decided(-30 * MIN), operator.id, "operator", NOW), [], "a decision dated in the future is a bad clock: not shown");
  const noTime = world({ approvals: [approval("d2", { requestedBy: operator.id, status: "approved" })] });
  assert.deepEqual(M.momentsFor(noTime, operator.id, "operator", NOW), [], "no readable decision time, no card");
});

test("the emergency stop is a card while on, and «resumed» for five minutes after", () => {
  const on = M.momentsFor(world({ pause: { active: true, at: pausedAt, skills: 3 } }), admin.id, "admin", NOW)[0];
  assert.equal(on.kind, "emergency"); assert.equal(on.n, 3); assert.equal(on.stage, "waiting");
  const resumedAt = new Date(NOW - 2 * MIN).toISOString();
  const after = M.momentsFor(world({ pause: { active: false, at: pausedAt, resumedAt, skills: 3 } }), admin.id, "admin", NOW)[0];
  assert.equal(after.stage, "resumed"); assert.ok(M.isFinalMoment(after));
  assert.deepEqual(M.momentsFor(world({ pause: { active: false, at: pausedAt, resumedAt: new Date(NOW - 6 * MIN).toISOString(), skills: 3 } }), admin.id, "admin", NOW), []);
  assert.deepEqual(M.momentsFor(world({ pause: { active: true, at: "اليوم 10:00", skills: 3 } }), admin.id, "admin", NOW), [], "an unreadable time is never a card");
});

test("a skill is «waiting to be promoted» only past the engine's own 85% gate", () => {
  const skill = (o: Record<string, unknown>) => ({ status: "shadow", autonomyLevel: 3, reliabilityScore: 85, killSwitchActive: false, ...o });
  const count = (skills: any[]) => M.momentsFor(world({ skills }), admin.id, "admin", NOW).find(m => m.kind === "training")?.n ?? 0;
  assert.equal(count([skill({}), skill({ status: "practicing" })]), 2);
  assert.equal(count([skill({ reliabilityScore: 84 }), skill({ autonomyLevel: 5 }), skill({ killSwitchActive: true }), skill({ status: "active" }), skill({ status: "draft" })]), 0);
  assert.match(fs.readFileSync(path.join(process.cwd(), "server/engine/skillEngine.ts"), "utf8"), /reliabilityScore < 85/, "the gate the card follows is the engine's");
});

test("a teaching session is a card only for its owner, while recording, with a clock the system runs", () => {
  const w = world({ sessions: [sess(manager.id, 12 * MIN), sess(admin.id, MIN), sess(manager.id, MIN, { id: "sess_old" }), sess(manager.id, 4 * HOUR, { id: `sess_${NOW - 4 * HOUR}_x` })] });
  const mine = M.momentsFor(w, manager.id, "manager", NOW).filter(m => m.kind === "teaching");
  assert.equal(mine.length, 1);
  assert.equal(mine[0].since, (NOW - 12 * MIN) / 1000 - live.APPLE_EPOCH, "the clock counts from the session's own start");
  assert.deepEqual(M.momentsFor(world({ sessions: [sess(manager.id, MIN, { status: "synthesized" })] }), manager.id, "manager", NOW), []);
});

test("sound: only a decisive moment, not muted, not in quiet hours (the same cases the Swift engine is tested on)", () => {
  const calm = (over: Partial<import("./liveMoments.ts").CalmSettings> = {}) => ({ tz: 0, quiet: "", mute: [], ...over }) as import("./liveMoments.ts").CalmSettings;
  assert.equal(M.soundVerdict("emergency", calm(), NOW), "alert");
  assert.equal(M.soundVerdict("escalated", calm(), NOW), "notDecisive");
  assert.equal(M.soundVerdict("emergency", calm({ mute: ["emergency"] }), NOW), "kindMuted");
  /* 09:00 UTC; the phone is at +3: 12:00 local */
  assert.equal(M.soundVerdict("emergency", calm({ tz: 3 * 3600, quiet: "660-780" }), NOW), "quietHours");
  assert.equal(M.soundVerdict("emergency", calm({ tz: 3 * 3600, quiet: "780-840" }), NOW), "alert");
  /* a window that wraps midnight: 22:00 to 07:00, at 01:30 local and at 12:00 local */
  assert.equal(M.soundVerdict("approvals", calm({ tz: 3 * 3600, quiet: "1320-420" }), Date.UTC(2026, 11, 11, 22, 30)), "quietHours");
  assert.equal(M.soundVerdict("approvals", calm({ tz: 3 * 3600, quiet: "1320-420" }), NOW), "alert");
  assert.equal(M.soundVerdict("approvals", calm({ quiet: "600-600" }), NOW), "alert", "an empty window silences nothing");
});

test("the registration keeps only what it understands", () => {
  const ok = M.readCalm({ cap: "2", follows: "emergency:1781,approvals:9,<script>,xx", tz: "10800", quiet: "1320-420", mute: "emergency,bogus,emergency" });
  assert.deepEqual(ok, { cap: 2, handled: "emergency:1781,approvals:9", off: "", calm: { tz: 10800, quiet: "1320-420", mute: ["emergency"] } });
  const empty = M.readCalm({ tz: "999999", quiet: "x", cap: 7 });
  assert.deepEqual(empty, { cap: 1, handled: "", off: "", calm: { tz: 0, quiet: "", mute: [] } });
  assert.equal(M.readCalm(undefined).cap, 1);
  assert.equal(M.readCalm({ follows: Array.from({ length: 30 }, (_, i) => `approvals:${i}`).join(",") }).handled.split(",").length, 8);
});

test("a new app gets its moments, an old one only «waiting for you»: and never the other way", async () => {
  clear();
  const sent = fakeApns();
  const w = world({ approvals: [approval("a", { riskLevel: "medium" })], pause: { active: true, at: pausedAt, skills: 3 } });
  live.saveLiveToken(manager.id, hex("c"), true, { activityId: "NEW", deviceId: "d1", cap: 2 }, NOW);
  live.saveLiveToken(admin.id, hex("d"), true, { activityId: "OLD", deviceId: "d2" }, NOW);
  await live.publishLive(w.approvals, NOW, { world: w });
  const byToken = Object.fromEntries(sent.map(s => [s.token, s.aps["content-state"]]));
  assert.equal(byToken[hex("c")].moment, "emergency");
  assert.equal(byToken[hex("c")].others, 1, "the approval is the chip, not a second card");
  assert.equal(byToken[hex("d")].moment, undefined, "an app that does not know moments is never shown one");
  assert.equal(byToken[hex("d")].pending, 1);
  clear();
});

test("two devices of one account: both cards follow, one start per device, the decisive start only once", async () => {
  clear();
  const sent = fakeApns();
  saveDevice(admin.id, hex("9"));
  const w = world({ pause: { active: true, at: pausedAt, skills: 3 } });
  live.saveStartToken(admin.id, hex("e"), true, "phone", NOW, { cap: 2 });
  live.saveStartToken(admin.id, hex("f"), true, "pad", NOW, { cap: 2 });
  await live.publishLive([], NOW, { world: w, emergency: true });
  assert.deepEqual(sent.map(s => s.aps.event), ["start", "start"]);
  assert.equal(sent[0].headers["apns-priority"], "10");
  assert.equal(sent[0].aps["input-push-token"], 1);
  assert.ok(sent[0].aps.alert, "a start keeps its alert object");
  assert.equal(sent[0].aps.alert.sound, undefined, "no second sound where the ordinary notification already reaches this account");
  assert.equal(sent[0].aps["content-state"].moment, "emergency");
  /* the app registers again (relaunch / new token): the same emergency never starts again, and 8 hours later neither */
  live.saveStartToken(admin.id, hex("e"), true, "phone", NOW + MIN, { cap: 2 });
  await live.publishLive([], NOW + MIN, { world: w, emergency: true });
  await live.publishLive([], NOW + 9 * HOUR, { world: w, emergency: true });
  assert.equal(sent.length, 2);
  /* a different emergency later is a different event */
  const later = world({ pause: { active: true, at: new Date(NOW + 10 * HOUR).toISOString(), skills: 1 } });
  await live.publishLive([], NOW + 10 * HOUR, { world: later, emergency: true });
  assert.equal(sent.length, 4);
  clear();
});

test("sound at a start follows quiet hours and muted kinds", async () => {
  clear();
  const sent = fakeApns();
  const w = world({ pause: { active: true, at: pausedAt, skills: 3 } });
  live.saveStartToken(owner.id, hex("e"), true, "quiet", NOW, { cap: 2, calm: { tz: 0, quiet: "480-600", mute: [] } });
  live.saveStartToken(manager.id, hex("f"), true, "muted", NOW, { cap: 2, calm: { tz: 0, quiet: "", mute: ["emergency"] } });
  live.saveStartToken(admin2.id, hex("d"), true, "loud", NOW, { cap: 2 });
  await live.publishLive([], NOW, { world: w, emergency: true });
  const sound = Object.fromEntries(sent.map(s => [s.token, s.aps.alert.sound ?? null]));
  assert.deepEqual(sound, { [hex("e")]: null, [hex("f")]: null, [hex("d")]: "default" });
  clear();
});

test("what the person hid on the device is not started or shown again by the server", async () => {
  clear();
  const sent = fakeApns();
  const w = world({ pause: { active: true, at: pausedAt, skills: 3 }, escalated: 1 });
  const hiddenKey = `emergency:${Date.parse(pausedAt)}`;
  live.saveStartToken(admin.id, hex("e"), true, "phone", NOW, { cap: 2, handled: hiddenKey });
  await live.publishLive([], NOW, { world: w, emergency: true });
  assert.equal(sent.length, 0, "hidden: not started");
  live.saveLiveToken(admin.id, hex("c"), true, { activityId: "A", cap: 2, handled: hiddenKey }, NOW);
  await live.publishLive([], NOW, { world: w });
  assert.equal(sent[0].aps["content-state"].moment, "escalated", "the held card shows the next moment, not the one the person hid");
  clear();
});

test("static for two hours, then a heartbeat before the card goes stale; a final result ends the card once", async () => {
  clear();
  const sent = fakeApns();
  const w = world({ escalated: 2 });
  live.saveLiveToken(manager.id, hex("c"), true, { activityId: "A", cap: 2 }, NOW);
  await live.publishLive([], NOW, { world: w, quiet: true });
  assert.equal(sent.length, 1);
  assert.equal(sent[0].headers["apns-priority"], "5", "the first sync of a card the app made is quiet");
  await live.publishLive([], NOW + 30 * MIN, { world: w });
  assert.equal(sent.length, 1, "unchanged: nothing is sent");
  await live.publishLive([], NOW + live.LIVE_BEAT_MS, { world: w });
  assert.equal(sent.length, 2, "renewed at two hours, one hour before the system marks it old");
  assert.equal(sent[1].headers["apns-priority"], "5");
  assert.equal(sent[1].aps["stale-date"], Math.floor((NOW + live.LIVE_BEAT_MS) / 1000) + live.LIVE_STALE_SECONDS);
  assert.ok(sent[1].aps["stale-date"] - Math.floor((NOW + live.LIVE_BEAT_MS) / 1000) > 2 * 3600, "a number is never presented as fresh past its stale date");
  /* nothing left: the card ends, its token goes */
  await live.publishLive([], NOW + live.LIVE_BEAT_MS + MIN, { world: world() });
  assert.equal(sent[2].aps.event, "end");
  await live.publishLive([], NOW + live.LIVE_BEAT_MS + 2 * MIN, { world: world() });
  assert.equal(sent.length, 3);
  clear();
});

test("«resumed» is one priority-10 result with a dismissal time within the linger, and the token goes", async () => {
  clear();
  const sent = fakeApns();
  live.saveLiveToken(admin.id, hex("c"), true, { activityId: "A", cap: 2 }, NOW);
  const on = world({ pause: { active: true, at: pausedAt, skills: 3 } });
  await live.publishLive([], NOW, { world: on });
  assert.equal(sent[0].headers["apns-priority"], "10", "a new emergency is the decisive moment");
  await live.publishLive([], NOW + MIN, { world: on });
  assert.equal(sent.length, 1, "exactly once: the same emergency is not announced again");
  const resumedAt = new Date(NOW + 2 * MIN).toISOString();
  const off = world({ pause: { active: false, at: pausedAt, resumedAt, skills: 3 } });
  await live.publishLive([], NOW + 2 * MIN, { world: off });
  const end = sent[1];
  assert.equal(end.aps.event, "end");
  assert.equal(end.aps["content-state"].stage, "resumed");
  const dismiss = end.aps["dismissal-date"] - Math.floor((NOW + 2 * MIN) / 1000);
  assert.ok(dismiss > 0 && dismiss <= 5 * 60, `dismissal ${dismiss}s`);
  await live.publishLive([], NOW + 3 * MIN, { world: off });
  assert.equal(sent.length, 2, "the token went with the final card");
  clear();
});

test("an update is priority 10 only for the decisive moments", async () => {
  clear();
  const sent = fakeApns();
  live.saveLiveToken(manager.id, hex("c"), true, { activityId: "A", cap: 2 }, NOW);
  await live.publishLive([], NOW, { world: world({ escalated: 1 }) });
  assert.equal(sent[0].headers["apns-priority"], "5", "an escalated task is not a decisive moment");
  await live.publishLive([], NOW + MIN, { world: world({ escalated: 3 }) });
  assert.equal(sent[1].headers["apns-priority"], "5", "a count that changed on a follow-only moment is silent");
  await live.publishLive([], NOW + 2 * MIN, { world: world({ escalated: 3, skills: [{ status: "shadow", autonomyLevel: 3, reliabilityScore: 90, killSwitchActive: false }] }) });
  assert.equal(sent[2].headers["apns-priority"], "5", "a new chip is silent");
  await live.publishLive([approval("a", { riskLevel: "critical" })], NOW + 3 * MIN, { world: world({ approvals: [approval("a", { riskLevel: "critical" })], escalated: 3 }) });
  assert.equal(sent[3].headers["apns-priority"], "10", "a request that needs the person now is");
  clear();
});

test("everything on the wire is a count, a clock or a word from the closed lists: no name, title, reason or amount", async () => {
  clear();
  const sent = fakeApns();
  const w = world({
    approvals: [approval("secret-id-1", { actionName: "issueRefund", reasonCode: "اسم الطالب سامي" })],
    pause: { active: true, at: pausedAt, skills: 3 }, escalated: 2, connectorsStuck: 1,
    skills: [{ status: "shadow", autonomyLevel: 3, reliabilityScore: 90, killSwitchActive: false }],
    sessions: [sess(manager.id, MIN)],
  });
  const allowedKeys = new Set(["pending", "since", "risk", "arabic", "kind", "top", "moment", "n", "others", "stage"]);
  for (const m of M.momentsFor(w, manager.id, "manager", NOW)) {
    const state = live.momentState(m, true, 2);
    for (const k of Object.keys(state)) assert.ok(allowedKeys.has(k), k);
    assert.ok(["refund", "money", "records", "external", "other", undefined].includes(state.kind));
    assert.ok(["waiting", "resumed", "approved", "rejected"].includes(state.stage!));
    assert.ok(!JSON.stringify(state).includes("سامي"));
  }
  live.saveLiveToken(manager.id, hex("c"), true, { activityId: "A", cap: 2 }, NOW);
  await live.publishLive(w.approvals, NOW, { world: w });
  assert.ok(!JSON.stringify(sent[0].aps).includes("issueRefund"));
  assert.ok(!JSON.stringify(sent[0].aps).includes("POL-"));
  clear();
});

test("the moments route says what the server holds for the caller: counts and closed words only", () => {
  const w = world({ approvals: [approval("a")], escalated: 2 });
  const moments = M.momentsFor(w, manager.id, "manager", NOW).map(m => ({ kind: m.kind, eventKey: m.eventKey, state: live.momentState(m, true, 0) }));
  assert.deepEqual(moments.map(m => m.kind).sort(), ["approvals", "escalated"]);
  for (const m of moments) assert.match(m.eventKey, /^[a-z]+:[A-Za-z0-9_.+:-]+$/);
});

/* العقد بين اللغتين: يقرؤه اختبار Swift (NahjLiveMomentsContractTests). تغيير ترتيبٍ أو حكم صوتٍ هنا يكسره هناك. */
test("the calm contract matches the file the Swift tests read", () => {
  const file = path.join(process.cwd(), "apple/NativeTests/Tests/NativeCoreTests/nahj-live-moments-contract.json");
  const w = world({ approvals: [approval("a")], escalated: 2, pause: { active: true, at: pausedAt, skills: 3 },
    skills: [{ status: "shadow", autonomyLevel: 3, reliabilityScore: 90, killSwitchActive: false }], connectorsStuck: 1, sessions: [sess(manager.id, 12 * MIN)] });
  const picked = M.pickMoment(M.momentsFor(w, manager.id, "manager", NOW));
  const calm = (tz: number, quiet: string, mute: string[]) => ({ tz, quiet, mute });
  const verdicts = [
    ["emergency", calm(0, "", []), NOW], ["escalated", calm(0, "", []), NOW], ["emergency", calm(0, "", ["emergency"]), NOW],
    ["emergency", calm(3 * 3600, "660-780", []), NOW], ["emergency", calm(3 * 3600, "780-840", []), NOW],
    ["approvals", calm(3 * 3600, "1320-420", []), Date.UTC(2026, 11, 11, 22, 30)], ["approvals", calm(3 * 3600, "1320-420", []), NOW],
    ["request", calm(0, "", []), NOW], ["teaching", calm(0, "", []), NOW],
  ].map(([kind, c, at]: any) => ({ kind, tz: c.tz, quiet: c.quiet, mute: c.mute, at: at / 1000, verdict: M.soundVerdict(kind, c, at) }));
  const produced = {
    now: NOW / 1000,
    order: Object.fromEntries(M.MOMENT_KINDS.map(k => [k, M.MOMENT_ORDER[k]])),
    decisive: [...M.DECISIVE].sort(),
    picked: { primary: picked.primary!.kind, others: picked.others.map(m => m.kind) },
    verdicts,
    lingerSeconds: { emergency: M.FINAL_LINGER_MS / 1000, request: M.RESULT_LINGER_MS / 1000 },
    states: Object.fromEntries(M.momentsFor(w, manager.id, "manager", NOW).map(m => [m.kind, live.momentState(m, true, 0)])),
  };
  if (process.env.NAHJ_WRITE_CONTRACT) fs.writeFileSync(file, JSON.stringify(produced, null, 2) + "\n");
  assert.deepEqual(JSON.parse(fs.readFileSync(file, "utf8")), JSON.parse(JSON.stringify(produced)));
});

test("a kind the person stopped is never picked or started by the server; the emergency stop can only be muted", async () => {
  assert.equal(M.readCalm({ off: "training,emergency,bogus,training,request" }).off, "request,training", "closed set, no duplicates, never the emergency stop");
  const ms = M.momentsFor(world({ escalated: 2, connectorsStuck: 1 }), admin.id, "admin", NOW);
  assert.equal(M.pickMoment(ms, new Set(), new Set(["escalated"])).primary?.kind, "connector");
  assert.equal(M.pickMoment(ms, new Set(), new Set(["escalated", "connector"])).primary, null);
  const stop = M.momentsFor(world({ pause: { active: true, at: pausedAt, skills: 2 } }), admin.id, "admin", NOW);
  assert.equal(M.pickMoment(stop, new Set(), new Set(["emergency"])).primary?.kind, "emergency", "never silently stoppable");
  clear();
  const sent = fakeApns();
  const w = world({ escalated: 2 });
  live.saveLiveToken(admin.id, hex("c"), true, { activityId: "A", cap: 2, off: "escalated" }, NOW);
  await live.publishLive([], NOW, { world: w });
  assert.ok(sent.every(p => p.aps["content-state"]?.moment !== "escalated"), "a stopped kind shows no card (the held one just ends)");
  sent.length = 0;
  live.saveLiveToken(admin.id, hex("c"), true, { activityId: "A", cap: 2, off: "" }, NOW);
  await live.publishLive([], NOW, { world: w });
  assert.equal(sent[0].aps["content-state"].moment, "escalated", "re-enabled: it comes back");
  clear();
  const started = fakeApns();
  live.saveStartToken(admin.id, hex("e"), true, "phone", NOW, { cap: 2, off: "approvals" });
  await live.publishLive([approval("z", { riskLevel: "critical" })], NOW, { world: world({ approvals: [approval("z", { riskLevel: "critical" })] }) });
  assert.equal(started.length, 0, "a stopped kind is not started remotely");
  clear();
});

test("a long «my request» key stays inside the limit so a hide is honoured", () => {
  const k = M.requestKey(["a".repeat(40), "b".repeat(40), "c".repeat(40)]);
  assert.ok(k.length <= 60 && /^request:h[0-9a-f]+$/.test(k));
  assert.equal(M.readCalm({ follows: k }).handled, k);
  assert.equal(M.requestKey(["b", "a"]), "request:a+b");
});
