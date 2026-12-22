import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import express from "express";
import type { AddressInfo } from "node:net";

/*
 * ما تعرضه الواجهة هو ما يقبله الخادم: لكل دورٍ ولكل فعل، جواب `roleAccess` يطابق حارس المسار.
 */

const directory = fs.mkdtempSync(path.join(os.tmpdir(), "nahj-access-"));
process.env.NAHJ_DATABASE_PATH = path.join(directory, "test.sqlite");

const { apiRouter, authRouter } = await import("./routes.ts");
const { createAccount } = await import("./auth.ts");
const { ensureSubscription } = await import("./billing.ts");
const { db } = await import("./db.ts");
const { ConnectorLayer } = await import("./engine/connectors.ts");
const { canDecideApproval, roleAccess } = await import("../src/lib/roleAccess.ts");

const pw = () => ["Access", "Check", "2026"].join("-");
const source = (file: string) => fs.readFileSync(path.join(process.cwd(), file), "utf8");

async function signIn(base: string, email: string) {
  const res = await fetch(`${base}/auth/login`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ email, password: pw() }) });
  assert.equal(res.status, 200);
  const cookie = (res.headers.getSetCookie?.() || []).map(c => c.split(";")[0]).join("; ");
  const { csrfToken } = await res.json() as { csrfToken: string };
  return async (url: string) => (await fetch(`${base}${url}`, { method: "POST", headers: { "content-type": "application/json", cookie, "x-csrf-token": csrfToken }, body: "{}" })).status;
}

test("the interface offers an action to exactly the roles the server lets through", async () => {
  ensureSubscription();
  const app = express();
  app.use(express.json());
  app.use("/api/auth", authRouter);
  app.use("/api", apiRouter);
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/api`;
  try {
    for (const role of ["viewer", "operator", "manager", "admin"] as const) {
      await createAccount({ email: `${role}@access.test`, name: role, password: pw(), role });
      const post = await signIn(base, `${role}@access.test`);
      const access = roleAccess(role);
      /* معرّفات غير موجودة: من يمرّ من الحارس يصله 400 أو 404، ومن لا يمرّ يصله 403. */
      for (const [allowed, urls] of [
        [access.supervise, ["/skills/none/promote", "/skills/none/rollback", "/skills/none/killswitch", "/skills/none/translation", "/approvals/none/decide", "/autopilot/emergency-pause"]],
        [access.operate, ["/practice/run", "/shadow/run", "/simulator/reset"]],
        [access.write, ["/work/none/takeover", "/work/none/resume-ai", "/connections/none/test", "/teach/synthesize", "/learn/clarify"]],
      ] as const) {
        for (const url of urls) assert.equal((await post(url)) !== 403, allowed, `${role} ${url}`);
      }
    }
  } finally { server.close(); }
});

test("an approval whose policy asks for the supervisor is not offered to a manager", () => {
  assert.equal(canDecideApproval(roleAccess("manager"), "manager"), true);
  assert.equal(canDecideApproval(roleAccess("manager"), "owner"), false);
  assert.equal(canDecideApproval(roleAccess("admin"), "owner"), true);
  assert.equal(canDecideApproval(roleAccess("owner"), "owner"), true);
  for (const role of ["viewer", "operator", "partner", "", undefined]) assert.equal(canDecideApproval(roleAccess(role), "manager"), false, String(role));
});

test("every screen that writes reads the shared access, and the server guards read the same lists", () => {
  for (const file of ["ApprovalModal.tsx", "wave/TodayPulse.tsx", "views/WorkView.tsx", "views/LearnView.tsx", "views/PracticeView.tsx", "views/ControlView.tsx", "views/SimulatorView.tsx", "views/ConnectionsView.tsx", "views/SkillsView.tsx", "views/TeachView.tsx"]) {
    assert.match(source(`src/components/${file}`), /useRoleAccess\(\)/, file);
  }
  assert.match(source("src/App.tsx"), /<RoleAccessProvider value=\{access\}>/);
  assert.match(source("server/routes.ts"), /requireRole\(\.\.\.SUPERVISE_ROLES\)/);
  assert.match(source("server/routes.ts"), /requireRole\(\.\.\.OPERATE_ROLES\)/);
});

test("a simulated connector says so in the audit line it leaves", async () => {
  await ConnectorLayer.checkSeatAvailability("KG2", "t1");
  await ConnectorLayer.getAuthoritativeTuition("KG2", "t2");
  await ConnectorLayer.verifyCivilId({}, "t3");
  await ConnectorLayer.bookCampusTour({ studentName: "س", preferredTime: "" }, "t4");
  await ConnectorLayer.createApplicationRecord({}, "t5");
  const lines = db.auditEvents.filter(event => ["CHECK_SEAT_AVAILABILITY", "FETCH_OFFICIAL_FEES", "VERIFY_CIVIL_ID_AND_AGE", "RESERVE_CALENDAR_SLOT", "CREATE_APPLICATION_RECORD"].includes(event.action)).slice(0, 5);
  assert.equal(lines.length, 5);
  for (const line of lines) assert.match(line.details, /^محاكاة — /, line.action);
});
