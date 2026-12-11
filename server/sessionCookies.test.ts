import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import express from "express";
import type { AddressInfo } from "node:net";

/*
 * Firebase Hosting (nahj-os.web.app) forwards only `__session` to Cloud Run. The session therefore travels under
 * both names with the same value and attributes; either authenticates; CSRF is unchanged; a demo sandbox id that
 * shares `__session` is never a session and is never cleared by a real sign-out.
 */

process.env.NAHJ_DATABASE_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "nahj-cookies-")), "test.sqlite");

const { authRouter, apiRouter } = await import("./routes.ts");
const { createAccount } = await import("./auth.ts");

const pw = () => ["Cookie", "Check", "2026"].join("-");
await createAccount({ email: "owner@cookies.test", name: "مالك", password: pw(), role: "admin" });

async function start() {
  const app = express();
  app.use(express.json());
  app.use("/api/auth", authRouter);
  app.use("/api", apiRouter);
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  return { server, base: `http://127.0.0.1:${(server.address() as AddressInfo).port}/api` };
}

async function login(base: string) {
  const res = await fetch(`${base}/auth/login`, {
    method: "POST", headers: { "content-type": "application/json", "x-forwarded-proto": "https" },
    body: JSON.stringify({ email: "owner@cookies.test", password: pw() }),
  });
  assert.equal(res.status, 200);
  const setCookies = res.headers.getSetCookie?.() || [];
  const { csrfToken } = await res.json() as { csrfToken: string };
  const value = (name: string) => setCookies.find(c => c.startsWith(`${name}=`))?.split(";")[0].slice(name.length + 1) || "";
  return { setCookies, csrfToken, session: value("nahj_session"), hosting: value("__session") };
}

const me = (base: string, cookie: string) => fetch(`${base}/auth/me`, { headers: { cookie } });
const attrs = (c: string) => c.split(";").slice(1).map(a => a.trim()).sort().join("; ");

test("login sets nahj_session and __session with the same value and identical attributes", async () => {
  const { server, base } = await start();
  try {
    const { setCookies, session, hosting } = await login(base);
    assert.ok(session && hosting, "both cookies are set");
    assert.equal(session, hosting, "same token");
    const a = setCookies.find(c => c.startsWith("nahj_session="))!;
    const b = setCookies.find(c => c.startsWith("__session="))!;
    assert.equal(attrs(a), attrs(b));
    assert.match(a, /HttpOnly/); assert.match(a, /SameSite=Strict/); assert.match(a, /Secure/); assert.match(a, /Max-Age=28800/);
    assert.ok(setCookies.some(c => c.startsWith("nahj_csrf=")), "csrf cookie still issued");
    assert.ok(!session.startsWith("demo_"), "a real token never looks like a demo box id");
  } finally { server.close(); }
});

test("either cookie name authenticates; a stale nahj_session does not hide a valid __session", async () => {
  const { server, base } = await start();
  try {
    const { session } = await login(base);
    assert.equal((await me(base, `nahj_session=${session}`)).status, 200, "existing nahj_session users stay signed in");
    assert.equal((await me(base, `__session=${session}`)).status, 200, "Hosting-forwarded cookie authenticates");
    assert.equal((await me(base, `nahj_session=stale; __session=${session}`)).status, 200);
    assert.equal((await me(base, `nahj_session=stale`)).status, 401);
    assert.equal((await me(base, `__session=stale`)).status, 401);
    assert.equal((await me(base, ``)).status, 401);
  } finally { server.close(); }
});

test("a demo sandbox id in __session is not a session", async () => {
  const { server, base } = await start();
  try {
    assert.equal((await me(base, `__session=demo_${"a".repeat(64)}`)).status, 401);
  } finally { server.close(); }
});

test("CSRF is still enforced when only __session reaches the server", async () => {
  const { server, base } = await start();
  try {
    const { session, csrfToken } = await login(base);
    const post = (headers: Record<string, string>) => fetch(`${base}/auth/account/deletion-request`, {
      method: "POST", headers: { "content-type": "application/json", cookie: `__session=${session}`, ...headers }, body: "{}",
    });
    const none = await post({});
    assert.equal(none.status, 403); assert.equal(((await none.json()) as { code: string }).code, "CSRF_INVALID");
    const wrong = await post({ "x-csrf-token": "nope" });
    assert.equal(wrong.status, 403);
    /* a matching cookie alone is not enough: the header is compared with what the session stored */
    const cookieOnly = await fetch(`${base}/auth/account/deletion-request`, {
      method: "POST", headers: { "content-type": "application/json", cookie: `__session=${session}; nahj_csrf=${csrfToken}` }, body: "{}",
    });
    assert.equal(cookieOnly.status, 403);
    const ok = await post({ "x-csrf-token": csrfToken });
    assert.equal(ok.status, 400, "passes CSRF and reaches the handler (confirm is missing)");
    assert.equal(((await ok.json()) as { code: string }).code, "CONFIRM_REQUIRED");
  } finally { server.close(); }
});

test("logout clears both cookies and ends the session whichever name carried it", async () => {
  const { server, base } = await start();
  try {
    for (const name of ["nahj_session", "__session"]) {
      const { session } = await login(base);
      const out = await fetch(`${base}/auth/logout`, { method: "POST", headers: { cookie: `${name}=${session}` } });
      assert.equal(out.status, 204);
      const cleared = out.headers.getSetCookie?.() || [];
      for (const cookie of ["nahj_session", "__session", "nahj_csrf"]) {
        assert.ok(cleared.some(c => c.startsWith(`${cookie}=;`) && /Max-Age=0/.test(c)), `${cookie} cleared via ${name}`);
      }
      assert.equal((await me(base, `nahj_session=${session}`)).status, 401, "the session row is gone");
    }
  } finally { server.close(); }
});

test("a real sign-out does not clear a demo sandbox cookie that shares __session", async () => {
  const { server, base } = await start();
  try {
    const out = await fetch(`${base}/auth/logout`, { method: "POST", headers: { cookie: `__session=demo_${"b".repeat(64)}` } });
    assert.equal(out.status, 204);
    const cleared = out.headers.getSetCookie?.() || [];
    assert.ok(!cleared.some(c => c.startsWith("__session=")), "demo cookie untouched");
    assert.ok(cleared.some(c => c.startsWith("nahj_session=;")), "the real cookie is still cleared");
  } finally { server.close(); }
});
