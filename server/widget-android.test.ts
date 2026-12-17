import assert from "node:assert/strict";
import { test } from "node:test";
import { readFileSync } from "node:fs";
import { createNahjGlanceFcmSender } from "./liveFcm.ts";
import { widgetGlance, widgetReading, type WidgetWorld } from "./widget.ts";
import { syncNahjGlance } from "../src/lib/nahjGlance.ts";

const token = "f".repeat(152);

test("the widget nudge is data only, normal priority, with no content", async () => {
  const sent: any[] = [];
  const send = createNahjGlanceFcmSender({ projectId: () => "p", token: async () => "t",
    fetcher: (async (_url: unknown, init: RequestInit) => { sent.push(JSON.parse(String(init.body))); return new Response("{}"); }) as typeof fetch });
  assert.deepEqual(await send(token), { sent: true, dead: undefined, reason: undefined });
  assert.deepEqual(sent[0].message.data, { glance: "1" });
  assert.equal(sent[0].message.android.priority, "normal");
  assert.equal(sent[0].message.android.collapse_key, "glance");
  assert.equal((await createNahjGlanceFcmSender({ projectId: () => "" })(token)).reason, "FCM_NOT_CONFIGURED");
});

test("an Android widget's FCM token is kept with its key", async () => {
  const key = "a".repeat(64);
  assert.equal((await widgetGlance.enroll({ key, owner: "nobody", language: "ar", deviceId: "android-1", scope: "{}" })).status, 200);
  const { widgetKeyStore } = await import("./widgetKeys.ts");
  const { createHash } = await import("node:crypto");
  const id = createHash("sha256").update(key).digest("hex");
  await widgetKeyStore.patch(id, { fcm: token });
  assert.equal((await widgetKeyStore.get(id))!.fcm, token);
});

/** The same sample the Java test reads: both sides agree on the fields. */
test("the Android sample reading is the shape the server builds", () => {
  const iso = "2026-12-17T08:00:00.000Z";
  const reading = widgetReading({ configured: true, pause: { active: true, at: iso },
    approvals: [{ id: "a1", status: "pending", riskLevel: "high", requestedAt: iso, requiredRole: "manager", requestedBy: "x", actionName: "refund", reasonCode: "" }],
    work: [{ id: "w1", code: "WK-1", skillName: "إصدار عرض سعر", state: "escalated", riskLevel: "low", createdAt: iso }],
    skills: [{ status: "active" }, { status: "paused" }],
  } as unknown as WidgetWorld, "me", "admin", false)!;
  const sample = JSON.parse(readFileSync("server/fixtures/nahj-glance-reading.json", "utf8"));
  const shape = (value: any): any => Array.isArray(value) ? value.slice(0, 1).map(shape)
    : value && typeof value === "object" ? Object.fromEntries(Object.keys(value).sort().map(k => [k, shape(value[k])])) : typeof value;
  assert.deepEqual(shape(reading), shape(sample));
});

test("the page enrols the signed-in account only, and clears on sign-out", async () => {
  const calls: any[] = [];
  const glance = { enroll: async (o: any) => { calls.push(o); }, clear: async () => { calls.push("clear"); } };
  await syncNahjGlance("u1", "admin", "ar", "csrf", glance);
  await syncNahjGlance(null, "admin", "ar", "csrf", glance);
  await syncNahjGlance("u2", "partner", "ar", "csrf", glance);
  assert.deepEqual(calls, [{ owner: "u1|admin", proof: { language: "ar" }, headers: { "X-CSRF-Token": "csrf" } }, "clear", "clear"]);
});
