import assert from "node:assert/strict";
import { test } from "node:test";
import { generateKeyPairSync } from "node:crypto";
import { adminCreateAccount, adminSetPassword, createFirstAccount, login, logout, revokeSessions, updateAccount, changeOwnPassword } from "./auth.ts";
import { widgetGlance, widgetReading, type WidgetWorld } from "./widget.ts";
import { widgetKeyStore } from "./widgetKeys.ts";
import { createHash } from "node:crypto";
import { openDatabase } from "./persistence.ts";
import { apnsConfigFromEnv, createApnsSender } from "./apnsPush.ts";

const sha = (v: string) => createHash("sha256").update(v).digest("hex");
const iso = "2026-12-17T08:00:00.000Z";
const world = (over: Partial<WidgetWorld> = {}): WidgetWorld => ({
  configured: true, pause: null,
  approvals: [{ id: "a1", status: "pending", riskLevel: "high", requestedAt: iso, requiredRole: "manager", requestedBy: "x", actionName: "فاتورة سالم 500", reasonCode: "", workTitle: "سالم الخاص", payload: {} } as never],
  work: [{ id: "w1", code: "WK-1", title: "سالم الخاص", skillName: "إصدار عرض سعر", contactName: "سالم", contactPhone: "99999999", state: "escalated", riskLevel: "low", createdAt: iso } as never,
    { id: "w0", code: "WK-0", title: "بذرة", skillName: "بذرة", state: "queued", riskLevel: "low", createdAt: "الآن" } as never,
    { id: "w2", code: "SIM", title: "", skillName: "محاكي", state: "queued", riskLevel: "low", createdAt: iso, details: { channel: "simulator" } } as never],
  skills: [{ status: "active", killSwitchActive: false } as never, { status: "active", killSwitchActive: true } as never],
  ...over,
});

test("the reading carries counts and closed words, never a person, a case title or an amount", () => {
  const text = JSON.stringify(widgetReading(world(), "me", "admin", false));
  for (const secret of ["سالم", "99999999", "500", "الخاص", "محاكي"]) assert.ok(!text.includes(secret), secret);
  const r = widgetReading(world(), "me", "admin", false)!;
  assert.equal((r.approvals as { n: number }).n, 1);
  assert.deepEqual([r.work.open, r.work.escalated, r.health.running, r.health.stopped], [2, 1, 1, 1]);
});

test("each role reads its own, and an unconfigured (seed) store is never read", () => {
  assert.equal(widgetReading(world(), "me", "operator", false)!.approvals, undefined);
  assert.equal(widgetReading(world(), "me", "viewer", false)!.approvals, undefined);
  assert.equal(widgetReading(world(), "me", "partner", false), null);
  assert.equal(widgetReading(world({ configured: false }), "me", "admin", false), null);
});

test("keys die on sign-out, password change or reset, ended sessions, disable and role change", async () => {
  await createFirstAccount({ email: "boss@example.test", name: "Boss", password: "Boss-pass-1234!" });
  const member = await adminCreateAccount({ email: "m@example.test", name: "Member", password: "Member-pass-1234!", role: "manager" });
  let counter = 0;
  const enroll = async (password = "Member-pass-1234!") => {
    const session = await login("m@example.test", password);
    const key = (++counter).toString(16).padStart(64, "0");
    const hash = (openDatabase().prepare("SELECT password_hash FROM accounts WHERE id = ?").get(member.id) as { password_hash: string }).password_hash;
    const role = (openDatabase().prepare("SELECT role FROM accounts WHERE id = ?").get(member.id) as { role: string }).role;
    const done = await widgetGlance.enroll({ key, owner: member.id, language: "ar", deviceId: `d${counter}`,
      scope: JSON.stringify({ r: role, p: sha(hash).slice(0, 16), s: sha(session.sessionToken), at: Date.now() }) });
    assert.equal(done.status, 200);
    return { key, token: session.sessionToken };
  };
  const alive = async (key: string) => (await widgetKeyStore.get(sha(key))) !== null;

  const a = await enroll(); const other = await enroll();
  logout(a.token);
  assert.equal(await alive(a.key), false);
  assert.equal(await alive(other.key), true, "another device keeps its own");
  revokeSessions(member.id);
  assert.equal(await alive(other.key), false);

  const b = await enroll();
  await adminSetPassword(member.id, "Member-pass-5678!");
  assert.equal(await alive(b.key), false);
  const c = await enroll("Member-pass-5678!");
  await changeOwnPassword(member.id, "Member-pass-5678!", "Member-pass-1234!", c.token);
  assert.equal(await alive(c.key), false);
  const d = await enroll();
  updateAccount(member.id, { role: "operator" });
  assert.equal(await alive(d.key), false);
  const e = await enroll();
  updateAccount(member.id, { status: "SUSPENDED" });
  assert.equal(await alive(e.key), false);
});

test("a key is refused and removed when the account changed behind it, or the app has been away too long", async () => {
  const member = await adminCreateAccount({ email: "n@example.test", name: "Second", password: "Member-pass-1234!", role: "manager" });
  const hash = (openDatabase().prepare("SELECT password_hash FROM accounts WHERE id = ?").get(member.id) as { password_hash: string }).password_hash;
  for (const [n, scope] of [[1, { r: "admin", p: sha(hash).slice(0, 16), at: Date.now() }], [2, { r: "manager", p: "old", at: Date.now() }],
    [3, { r: "manager", p: sha(hash).slice(0, 16), at: Date.now() - 15 * 86_400_000 }]] as const) {
    const key = `f${n}`.padEnd(64, "0");
    await widgetGlance.enroll({ key, owner: member.id, language: "ar", deviceId: `x${n}`, scope: JSON.stringify(scope) });
    assert.equal((await widgetGlance.snapshot(key, {})).status, 401);
    assert.equal(await widgetKeyStore.get(sha(key)), null);
  }
});

test("a widget push carries no data and goes to the widgets topic", async () => {
  const { privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const env = { APNS_KEY_P8: privateKey.export({ type: "pkcs8", format: "pem" }).toString(), APNS_KEY_ID: "K", APNS_TEAM_ID: "T", APNS_TOPIC: "com.example.app" };
  assert.ok(apnsConfigFromEnv(env));
  const seen: Array<{ headers: Record<string, string>; body: string }> = [];
  const sender = createApnsSender({ env: () => env, connect: () => ({
    on() {}, close() {},
    request(headers: Record<string, string>) {
      const listeners: Record<string, (value?: unknown) => void> = {};
      return { on(event: string, f: (value?: unknown) => void) { listeners[event] = f; }, end(body?: string) { seen.push({ headers, body: body! }); listeners.response?.({ ":status": 200 }); listeners.end?.(); } };
    },
  }) });
  assert.equal((await sender.sendWidget("ab".repeat(32), "widgets")).ok, true);
  assert.equal(seen[0].headers["apns-push-type"], "widgets");
  assert.equal(seen[0].headers["apns-topic"], "com.example.app.push-type.widgets");
  assert.equal(seen[0].body, '{"aps":{"content-changed":true}}');
});

test("widget traffic writes nothing to the database file", async () => {
  const id = sha("traffic");
  await widgetKeyStore.set(id, { owner: "o", language: "ar", deviceId: "d", updatedAt: Date.now() });
  const writes = () => Number((openDatabase().prepare("SELECT total_changes() AS n").get() as { n: number }).n);
  const before = writes();
  await widgetKeyStore.patch(id, { seen: "h1", updatedAt: Date.now() });
  await widgetKeyStore.patch(id, { told: "h2", toldAt: Date.now() });
  assert.equal(writes(), before);
  const record = (await widgetKeyStore.get(id))!;
  assert.deepEqual([record.seen, record.told], ["h1", "h2"]);
  await widgetKeyStore.patch(id, { push: "ab".repeat(32) });
  assert.equal(writes(), before + 1);
});
