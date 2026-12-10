/**
 * «حسابٌ واحد» على قاعدة نهج الحقيقية (SQLite) وجلساتها وكعكاتها: مسارات server/identityLinks.ts
 * موصولةً عبر server/identityWiring.ts، بمفاتيح RSA محلية بدل مفاتيح المزوّد.
 *
 * ما يثبته هذا الملف ولا يثبته اختبار المسارات المعزول:
 *  - بريد أبل/قوقل يساوي NAHJ_OWNER_EMAIL أو NAHJ_ADMIN_EMAIL لا يُنشئ حساباً ولا يمنح دوراً،
 *    ولا يغيّر من يرقّيه ensureOwnerAccount.
 *  - الجلسة المربوطة جلسة نهج العادية بدور الحساب نفسه (GET /api/auth/me).
 *  - الربط يسقط عند تغيير كلمة المرور (بنفسه أو من المشرف) وعند طلب حذف الحساب وإتمامه.
 */
import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import express from "express";
import type { AddressInfo } from "node:net";
import { SignJWT, exportJWK, generateKeyPair, createLocalJWKSet, type JWK } from "jose";

const directory = fs.mkdtempSync(path.join(os.tmpdir(), "nahj-idp-"));
process.env.NAHJ_DATABASE_PATH = path.join(directory, "test.sqlite");
process.env.NAHJ_FIREBASE_SYNC = "off";
const OWNER_EMAIL = "owner@idp.test";
const ADMIN_EMAIL = "bootstrap-admin@idp.test";
process.env.NAHJ_OWNER_EMAIL = OWNER_EMAIL;
process.env.NAHJ_ADMIN_EMAIL = ADMIN_EMAIL;

const { authRouter } = await import("./routes.ts");
const auth = await import("./auth.ts");
const { openDatabase } = await import("./persistence.ts");
const { requestAccountDeletion, completeDeletionRequest, resetDeletionRateLimit } = await import("./accountDeletion.ts");
const { registerIdentityLinkRoutes, providersFromEnv } = await import("./identityLinks.ts");
const { identityDeps } = await import("./identityWiring.ts");
const { sqliteIdentityStore } = await import("./identityStore.ts");

const GOOGLE_ID = "123456789-abcdefg.apps.googleusercontent.com";
const { privateKey, publicKey } = await generateKeyPair("RS256");
const jwk: JWK = { ...(await exportJWK(publicKey)), kid: "k1", alg: "RS256", use: "sig" };
const providers = providersFromEnv({ IDENTITY_GOOGLE_CLIENT_ID: GOOGLE_ID });
providers.google!.keys = createLocalJWKSet({ keys: [jwk] });

const pw = () => ["Linked", "Check", "2026"].join("-");
const pw2 = () => ["Linked", "Next", "2027"].join("-");

const idToken = (claims: Record<string, unknown>) =>
  new SignJWT(claims).setProtectedHeader({ alg: "RS256", kid: "k1" }).setIssuer("https://accounts.google.com")
    .setAudience(GOOGLE_ID).setIssuedAt().setExpirationTime("1h").sign(privateKey);

async function start() {
  const app = express();
  app.use(express.json());
  registerIdentityLinkRoutes(app, identityDeps({ providers, env: {}, production: false }));
  app.use("/api/auth", authRouter);
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  return { server, base: `http://localhost:${(server.address() as AddressInfo).port}` };
}

type Jar = { cookie: string; csrf: string };
const cookiesOf = (res: Response) => (res.headers.getSetCookie?.() || []).map(c => c.split(";")[0]).join("; ");

async function login(base: string, email: string, password = pw()): Promise<Jar> {
  const res = await fetch(`${base}/api/auth/login`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ email, password }) });
  assert.equal(res.status, 200, `login ${email}`);
  return { cookie: cookiesOf(res), csrf: ((await res.json()) as { csrfToken: string }).csrfToken };
}
const post = (base: string, url: string, body: unknown, jar?: Jar) =>
  fetch(`${base}${url}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...(jar ? { cookie: jar.cookie, "x-csrf-token": jar.csrf } : {}) },
    body: JSON.stringify(body),
  });

async function link(base: string, jar: Jar, sub: string, email?: string) {
  const started = await post(base, "/api/auth/identity/link/start", { provider: "google" }, jar);
  assert.equal(started.status, 200, "link/start");
  const { url, bind } = (await started.json()) as { url: string; bind: string };
  const u = new URL(url);
  const token = await idToken({ sub, nonce: u.searchParams.get("nonce"), ...(email ? { email, email_verified: true } : {}) });
  const done = (await (await post(base, "/api/auth/identity/google/complete", { state: u.searchParams.get("state"), id_token: token, bind })).json()) as { ticket: string; kind: string };
  assert.equal(done.kind, "link");
  return (await (await post(base, "/api/auth/identity/link/confirm", { ticket: done.ticket }, jar)).json()) as { outcome: string };
}

async function signInWith(base: string, sub: string, email?: string) {
  const started = await post(base, "/api/auth/identity/signin/start", { provider: "google" });
  const { url, bind } = (await started.json()) as { url: string; bind: string };
  const u = new URL(url);
  const token = await idToken({ sub, nonce: u.searchParams.get("nonce"), ...(email ? { email, email_verified: true } : {}) });
  const done = (await (await post(base, "/api/auth/identity/google/complete", { state: u.searchParams.get("state"), id_token: token, bind })).json()) as { ticket?: string; redirect: string };
  if (!done.ticket) return { redirect: done.redirect, redeem: null as Response | null };
  return { redirect: done.redirect, redeem: await post(base, "/api/auth/identity/redeem", { ticket: done.ticket }) };
}

const accountRows = () => openDatabase().prepare("SELECT id, email, role, status FROM accounts ORDER BY created_at").all() as Array<{ id: string; email: string; role: string; status: string }>;
const linksOf = (accountId: string) => sqliteIdentityStore.linksFor(accountId).length;

test("an IdP email equal to the owner/admin address grants nothing; a linked session keeps the account's own role", async () => {
  const owner = await auth.createAccount({ email: OWNER_EMAIL, name: "المالك", password: pw(), role: "owner" });
  const operator = await auth.createAccount({ email: "op@idp.test", name: "مشغّل", password: pw(), role: "operator" });
  const { server, base } = await start();
  try {
    const before = accountRows();

    /* هوية غير مربوطة ببريد المالك أو بريد التهيئة: «غير مربوط»، ولا حساب يُنشأ. */
    for (const email of [OWNER_EMAIL, ADMIN_EMAIL]) {
      const attempt = await signInWith(base, `stranger-${email}`, email);
      assert.equal(attempt.redirect, "/app?idp=not-linked&provider=google");
      assert.equal(attempt.redeem, null);
    }
    assert.deepEqual(accountRows(), before, "no account created or changed");

    /* المشغّل يربط قوقل بريدُه فيها بريدُ المالك نفسه. */
    const jar = await login(base, "op@idp.test");
    assert.equal((await link(base, jar, "op-google-sub", OWNER_EMAIL)).outcome, "linked");
    assert.equal(linksOf(operator.id), 1);

    const { redirect, redeem } = await signInWith(base, "op-google-sub", OWNER_EMAIL);
    assert.equal(redirect, "/app?idp=continue&provider=google");
    assert.equal(redeem!.status, 200);
    const body = (await redeem!.json()) as { account: { id: string; role: string; email: string } };
    assert.equal(body.account.id, operator.id);
    assert.equal(body.account.role, "operator");
    assert.equal(body.account.email, "op@idp.test", "the NAHJ email, never the IdP email");
    const me = await fetch(`${base}/api/auth/me`, { headers: { cookie: cookiesOf(redeem!) } });
    assert.equal(me.status, 200);
    const meBody = (await me.json()) as { account: { role: string } };
    assert.equal(meBody.account.role, "operator");

    assert.deepEqual(accountRows(), before, "linking and signing in change no account row");
    assert.equal(auth.ensureOwnerAccount()?.id, owner.id, "owner resolution is unchanged");
    await auth.bootstrapFirstAccount();
    assert.equal(accountRows().length, before.length, "bootstrap does nothing once accounts exist");

    /* المالك لا يربط أصلاً. */
    const ownerJar = await login(base, OWNER_EMAIL);
    const refused = await post(base, "/api/auth/identity/link/start", { provider: "google" }, ownerJar);
    assert.equal(refused.status, 403);
    assert.equal(((await refused.json()) as { code: string }).code, "admin-excluded");
  } finally {
    server.close();
  }
});

test("links are revoked on password change, admin reset, deletion request and deletion completion", async () => {
  resetDeletionRateLimit();
  const admin = await auth.createAccount({ email: "adm@idp.test", name: "مشرف", password: pw(), role: "admin" });
  const a = await auth.createAccount({ email: "a@idp.test", name: "موظف أول", password: pw(), role: "manager" });
  const b = await auth.createAccount({ email: "b@idp.test", name: "موظف ثان", password: pw(), role: "viewer" });
  const { server, base } = await start();
  try {
    let jar = await login(base, "a@idp.test");
    assert.equal((await link(base, jar, "a-sub")).outcome, "linked");
    await auth.changeOwnPassword(a.id, pw(), pw2());
    assert.equal(linksOf(a.id), 0, "own password change");
    assert.equal((await signInWith(base, "a-sub")).redirect, "/app?idp=not-linked&provider=google");

    jar = await login(base, "a@idp.test", pw2());
    assert.equal((await link(base, jar, "a-sub")).outcome, "linked");
    await auth.adminSetPassword(a.id, pw(), admin.id);
    assert.equal(linksOf(a.id), 0, "admin reset");

    jar = await login(base, "a@idp.test");
    assert.equal((await link(base, jar, "a-sub")).outcome, "linked");
    await requestAccountDeletion(auth.findAccountById(a.id)!, pw(), "test");
    assert.equal(linksOf(a.id), 0, "deletion request");
    assert.equal((await signInWith(base, "a-sub")).redirect, "/app?idp=not-linked&provider=google");

    const bJar = await login(base, "b@idp.test");
    assert.equal((await link(base, bJar, "b-sub")).outcome, "linked");
    /* ربطٌ أُدرج بعد الطلب (قبل الإتمام) يسقط مع الإتمام كذلك. */
    const request = await requestAccountDeletion(auth.findAccountById(b.id)!, pw(), "test");
    const subHash = "f".repeat(64);
    sqliteIdentityStore.putLink({ id: `google.${subHash}`, provider: "google", subHash, accountId: b.id, label: "x", linkedAt: new Date().toISOString(), linkedAtMs: Date.now() + 10_000 });
    completeDeletionRequest(request.id, auth.findAccountById(admin.id)!);
    assert.equal(linksOf(b.id), 0, "deletion completion");
  } finally {
    server.close();
  }
});
