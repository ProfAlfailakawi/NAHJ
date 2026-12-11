import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import express from "express";
import type { AddressInfo } from "node:net";

process.env.NAHJ_DATABASE_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "nahj-demoguard-")), "test.sqlite");

const { authRouter } = await import("./routes.ts");
const { createAccount } = await import("./auth.ts");
const { demoEntryGuard } = await import("./demoEntryGuard.ts");

const pw = () => ["Guard", "Check", "2026"].join("-");
await createAccount({ email: "owner@guard.test", name: "مالك", password: pw(), role: "admin" });

/* The same wiring as server.ts: the guard in front of the handlers that write the demo cookie. */
async function start() {
  const app = express();
  app.use(express.json());
  app.use("/api/auth", authRouter);
  const enter = (_req: express.Request, res: express.Response) => {
    res.setHeader("Set-Cookie", "__session=demo_x; Path=/; HttpOnly");
    res.json({ ok: true, demo: true });
  };
  app.post("/api/demo/enter", demoEntryGuard, enter);
  app.get("/try/:sector?", demoEntryGuard, (req, res) => { res.setHeader("Set-Cookie", "__session=demo_x; Path=/; HttpOnly"); res.redirect(302, "/app"); });
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  return { server, origin: `http://127.0.0.1:${(server.address() as AddressInfo).port}` };
}

async function sessionToken(origin: string) {
  const res = await fetch(`${origin}/api/auth/login`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ email: "owner@guard.test", password: pw() }) });
  return (res.headers.getSetCookie?.() || []).find(c => c.startsWith("__session="))!.split(";")[0].slice("__session=".length);
}

test("a live real __session is not replaced by /try or /api/demo/enter, and stays signed in", async () => {
  const { server, origin } = await start();
  try {
    const token = await sessionToken(origin);
    const cookie = `__session=${token}`;
    const tryRes = await fetch(`${origin}/try/clinic`, { headers: { cookie }, redirect: "manual" });
    assert.equal(tryRes.status, 302);
    assert.equal(tryRes.headers.get("location"), "/app");
    assert.equal((tryRes.headers.getSetCookie?.() || []).length, 0, "cookie untouched");
    const enter = await fetch(`${origin}/api/demo/enter`, { method: "POST", headers: { cookie, "content-type": "application/json" }, body: "{}" });
    assert.equal(enter.status, 409);
    assert.equal(((await enter.json()) as { code: string }).code, "SIGNED_IN");
    assert.equal((enter.headers.getSetCookie?.() || []).length, 0);
    assert.equal((await fetch(`${origin}/api/auth/me`, { headers: { cookie } })).status, 200, "still signed in");
  } finally { server.close(); }
});

test("signed out (no cookie, a stale token, or an old demo id) the demo still starts", async () => {
  const { server, origin } = await start();
  try {
    for (const cookie of ["", "__session=stale-or-expired", "__session=demo_old", "nahj_session=stale"]) {
      const headers: Record<string, string> = cookie ? { cookie } : {};
      const tryRes = await fetch(`${origin}/try/clinic`, { headers, redirect: "manual" });
      assert.ok((tryRes.headers.getSetCookie?.() || []).some(c => c.startsWith("__session=demo_")), `try works for [${cookie}]`);
      const enter = await fetch(`${origin}/api/demo/enter`, { method: "POST", headers: { ...headers, "content-type": "application/json" }, body: "{}" });
      assert.equal(enter.status, 200, `enter works for [${cookie}]`);
    }
  } finally { server.close(); }
});
