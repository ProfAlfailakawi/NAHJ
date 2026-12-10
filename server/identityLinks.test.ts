/**
 * «حسابٌ واحد» — مسارات الربط والدخول بحساب أبل أو قوقل (server/identityLinks.ts) على تطبيق
 * Express حقيقي، بمفاتيح RSA محلية بدل مفاتيح المزوّد، وبحساباتٍ ومخزنٍ في الذاكرة.
 * لا شبكة ولا قاعدة بيانات. منقولٌ من tests/identity-links.test.ts في مِراس.
 */
import test from "node:test";
import assert from "node:assert/strict";
import express from "express";
import type { AddressInfo } from "node:net";
import { createHash, randomBytes } from "node:crypto";
import { SignJWT, exportJWK, generateKeyPair, createLocalJWKSet, type JWK } from "jose";
import {
  IDENTITY_RATE_LIMITS,
  IDENTITY_ROUTES,
  LINK_ATTEMPT_LIMIT,
  identityOriginFor,
  linkId,
  providersFromEnv,
  registerIdentityLinkRoutes,
  subjectHash,
  type IdentityAccount,
  type IdentityRateLimits,
  type ProviderSet,
  type SessionInfo,
} from "./identityLinks.ts";
import { revokeIdentityLinks, type IdentityLinkRecord, type IdentityStore } from "./identityStore.ts";
import { IDENTITY_OUTCOMES, identityMessage } from "../src/lib/linkedSignIn.ts";

/* ── ما يُرصد في السجلات: لا يظهر فيه رمزٌ ولا معرّف ── */
const logged: string[] = [];
for (const level of ["log", "warn", "error", "info"] as const) {
  (console as any)[level] = (...args: unknown[]) => {
    logged.push(args.map((a) => (typeof a === "string" ? a : JSON.stringify(a))).join(" "));
  };
}

const GOOGLE_ID = "123456789-abcdefg.apps.googleusercontent.com";
const APPLE_ID = "com.dralfailakawi.nahj.signin";
const HOST = "nahj-os.web.app";

const { privateKey, publicKey } = await generateKeyPair("RS256");
const jwk: JWK = { ...(await exportJWK(publicKey)), kid: "k1", alg: "RS256", use: "sig" };
const keys = createLocalJWKSet({ keys: [jwk] });
const other = await generateKeyPair("RS256");

const baseProviders = (): ProviderSet => {
  const set = providersFromEnv({ IDENTITY_GOOGLE_CLIENT_ID: GOOGLE_ID, IDENTITY_APPLE_SERVICES_ID: APPLE_ID });
  set.google!.keys = keys;
  set.apple!.keys = keys;
  return set;
};

const unlimited = (): IdentityRateLimits =>
  Object.fromEntries(Object.keys(IDENTITY_RATE_LIMITS).map((k) => [k, 100_000])) as IdentityRateLimits;

type Harness = Awaited<ReturnType<typeof harness>>;
async function harness(options: { demo?: boolean; production?: boolean; providers?: ProviderSet; limits?: Partial<IdentityRateLimits> | null; env?: Record<string, string> } = {}) {
  const links = new Map<string, IdentityLinkRecord>();
  const revoked = new Map<string, number>();
  const accounts = new Map<string, IdentityAccount>();
  const passwords = new Map<string, string>();
  const audits: any[] = [];
  let passwordChecks = 0;
  let signIns = 0;
  const addAccount = (id: string, password: string, extra: Partial<IdentityAccount> = {}) => {
    accounts.set(id, { id, name: `اسم ${id}`, role: "operator", active: true, ...extra });
    passwords.set(id, password);
  };
  const store: IdentityStore = {
    getLink: (id) => links.get(id),
    linksFor: (accountId) => [...links.values()].filter((row) => row.accountId === accountId),
    putLink: (row) => void links.set(row.id, { ...row }),
    deleteLink: (id) => links.delete(id),
    revokedAt: (accountId) => revoked.get(accountId) || 0,
    markRevoked: (accountId, at) => void revoked.set(accountId, at),
  };
  /* الجلسة في ترويسة الاختبار: x-test-session = JSON */
  const sessionOf = (req: express.Request): SessionInfo | null => {
    const raw = String(req.headers["x-test-session"] || "");
    return raw ? (JSON.parse(raw) as SessionInfo) : null;
  };
  const app = express();
  app.use(express.json());
  const runtime = registerIdentityLinkRoutes(app, {
    store,
    production: options.production ?? false,
    sessionOf,
    findAccount: (id) => accounts.get(id) || null,
    verifyPassword: async (id, password) => {
      passwordChecks += 1;
      await new Promise((r) => setTimeout(r, 5));
      return passwords.get(id) === password;
    },
    signIn: (_req, _res, id) => {
      signIns += 1;
      const account = accounts.get(id)!;
      if (account.name.includes("مقفل")) throw Object.assign(new Error("locked"), { status: 429, code: "locked" });
      return { account: { id, role: account.role }, csrfToken: `csrf-for-${id}` };
    },
    isDemoRequest: () => options.demo === true,
    audit: (_req, entry) => void audits.push(entry),
    providers: options.providers ?? baseProviders(),
    env: options.env ?? {},
    limits: options.limits === null ? undefined : options.limits ?? unlimited(),
  });
  const server = app.listen(0);
  await new Promise<void>((resolve) => server.once("listening", () => resolve()));
  const base = `http://localhost:${(server.address() as AddressInfo).port}`;
  const call = async (method: string, path: string, body?: unknown, headers: Record<string, string> = {}) => {
    const res = await fetch(base + path, {
      method,
      redirect: "manual",
      headers: { ...(body === undefined ? {} : { "content-type": "application/json" }), ...headers },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let json: any = null;
    try { json = JSON.parse(text); } catch { json = null; }
    return { status: res.status, json, text, headers: res.headers };
  };
  return {
    app, server, base, call, store, links, revoked, accounts, audits, runtime, addAccount,
    get passwordChecks() { return passwordChecks; },
    get signIns() { return signIns; },
    close: () => new Promise<void>((resolve) => server.close(() => resolve())),
  };
}

const sessionHeader = (accountId: string, extra: Partial<SessionInfo> = {}) => ({
  "x-test-session": JSON.stringify({ accountId, issuedAt: Date.now(), csrfOk: true, ...extra }),
});
const staleSession = (accountId: string) => sessionHeader(accountId, { issuedAt: Date.now() - 60 * 60 * 1000 });

async function idToken(claims: Record<string, unknown>, opts: { key?: any; aud?: string | string[]; iss?: string; iat?: number } = {}) {
  const now = Math.floor(Date.now() / 1000);
  return new SignJWT({ ...claims })
    .setProtectedHeader({ alg: "RS256", kid: "k1" })
    .setIssuer(opts.iss ?? "https://accounts.google.com")
    .setAudience(opts.aud ?? GOOGLE_ID)
    .setIssuedAt(opts.iat ?? now)
    .setExpirationTime((opts.iat ?? now) + 3600)
    .sign(opts.key || privateKey);
}

async function startWeb(h: Harness, kind: "signin" | "link", provider = "google", headers: Record<string, string> = {}, body: Record<string, unknown> = {}) {
  const res = await h.call("POST", `/api/auth/identity/${kind}/start`, { provider, ...body }, headers);
  assert.equal(res.status, 200, JSON.stringify(res.json));
  const url = new URL(res.json.url);
  return { url, state: url.searchParams.get("state")!, nonce: url.searchParams.get("nonce")!, bind: res.json.bind as string };
}
const complete = (h: Harness, provider: string, body: Record<string, unknown>) => h.call("POST", `/api/auth/identity/${provider}/complete`, body);

const ALICE = "acc_alice";
const BOB = "acc_bob";
const ADMIN = "acc_admin";
const OWNER = "acc_owner";

async function linkViaWeb(h: Harness, accountId: string, sub: string, email?: string, password?: string) {
  const flow = await startWeb(h, "link", "google", sessionHeader(accountId), password ? { password } : {});
  const token = await idToken({ sub, nonce: flow.nonce, ...(email ? { email, email_verified: true } : {}) });
  const done = await complete(h, "google", { state: flow.state, id_token: token, bind: flow.bind });
  assert.equal(done.status, 200);
  assert.equal(done.json.kind, "link", JSON.stringify(done.json));
  return h.call("POST", "/api/auth/identity/link/confirm", { ticket: done.json.ticket }, sessionHeader(accountId));
}
async function signInViaWeb(h: Harness, sub: string, extraClaims: Record<string, unknown> = {}) {
  const flow = await startWeb(h, "signin");
  const token = await idToken({ sub, nonce: flow.nonce, ...extraClaims });
  return complete(h, "google", { state: flow.state, id_token: token, bind: flow.bind });
}

test("messages: every outcome has Arabic and English text; not-linked says «غير مربوط»", () => {
  for (const outcome of IDENTITY_OUTCOMES) {
    assert.ok(identityMessage(outcome, "google").length > 5, outcome);
    assert.ok(identityMessage(outcome, "apple", "en").length > 5, outcome);
    assert.doesNotMatch(identityMessage(outcome, "google"), /[A-Za-z]/, `Arabic copy has no English terms: ${outcome}`);
  }
  assert.match(identityMessage("not-linked", "google"), /غير مربوط/);
  assert.match(identityMessage("not-linked", "apple"), /غير مربوط/);
});

test("providers: off until configured; malformed IDs are refused", () => {
  assert.deepEqual(providersFromEnv({}), {});
  assert.deepEqual(providersFromEnv({ IDENTITY_GOOGLE_CLIENT_ID: "not-a-client", IDENTITY_APPLE_SERVICES_ID: "nodots" }), {});
  const set = providersFromEnv({ IDENTITY_GOOGLE_CLIENT_ID: GOOGLE_ID, IDENTITY_APPLE_SERVICES_ID: APPLE_ID });
  assert.equal(set.google?.responseType, "id_token");
  assert.equal(set.google?.extraParams.response_mode, "fragment");
  assert.equal(set.apple?.responseType, "code id_token");
  assert.equal(set.apple?.scope, "");
  assert.equal(set.apple?.extraParams.response_mode, "fragment");
});

test("origins: exact allowlist; localhost only outside production", () => {
  assert.equal(identityOriginFor(HOST, { production: true, env: {} }), "https://nahj-os.web.app");
  assert.equal(identityOriginFor("evil.example", { production: true, env: {} }), null);
  assert.equal(identityOriginFor("nahj-os.web.app.evil.example", { production: true, env: {} }), null);
  assert.equal(identityOriginFor("localhost:3000", { production: true, env: {} }), null);
  assert.equal(identityOriginFor("localhost:3000", { production: false, env: {} }), "http://localhost:3000");
  assert.equal(identityOriginFor("nahj-a27a4.firebaseapp.com", { production: true, env: {} }), null);
  assert.equal(
    identityOriginFor("nahj-a27a4.firebaseapp.com", { production: true, env: { IDENTITY_EXTRA_ORIGINS: "https://nahj-a27a4.firebaseapp.com" } }),
    "https://nahj-a27a4.firebaseapp.com",
  );
  assert.equal(identityOriginFor("bad host", { production: false, env: {} }), null);
});

test("route list is exact: nothing registered beyond IDENTITY_ROUTES", async () => {
  const h = await harness();
  try {
    const registered = new Set<string>();
    for (const layer of (h.app as any)._router.stack) {
      if (!layer.route) continue;
      for (const method of Object.keys(layer.route.methods)) registered.add(`${method.toUpperCase()} ${layer.route.path}`);
    }
    assert.deepEqual([...registered].sort(), IDENTITY_ROUTES.map(([m, p]) => `${m} ${p}`).sort());
    for (const [method, path] of [["POST", "/api/auth/identity/link"], ["GET", "/api/auth/identity/evil/return"], ["POST", "/api/auth/identity/evil/complete"], ["DELETE", "/api/auth/identity/links/evil"], ["POST", "/api/auth/identity/links/google"]] as const) {
      const res = await h.call(method, path, method === "GET" ? undefined : {});
      assert.equal(res.status, 404, `${method} ${path}`);
    }
  } finally { await h.close(); }
});

test("providers endpoint: on for configured providers on an allowed host; off in demo, off on a foreign host", async () => {
  const h = await harness();
  try {
    assert.deepEqual((await h.call("GET", "/api/auth/identity/providers")).json, { apple: true, google: true });
    assert.deepEqual((await h.call("GET", "/api/auth/identity/providers", undefined, { "x-forwarded-host": "evil.example" })).json, { apple: false, google: false });
  } finally { await h.close(); }
  const demo = await harness({ demo: true });
  try {
    assert.deepEqual((await demo.call("GET", "/api/auth/identity/providers")).json, { apple: false, google: false });
    assert.equal((await demo.call("POST", "/api/auth/identity/signin/start", { provider: "google" })).json.code, "demo");
    assert.equal((await demo.call("GET", "/api/auth/identity/links", undefined, sessionHeader(ALICE))).json.reason, "demo");
  } finally { await demo.close(); }
  const prod = await harness({ production: true });
  try {
    assert.deepEqual((await prod.call("GET", "/api/auth/identity/providers")).json, { apple: false, google: false });
    assert.deepEqual((await prod.call("GET", "/api/auth/identity/providers", undefined, { "x-forwarded-host": HOST })).json, { apple: true, google: true });
  } finally { await prod.close(); }
  const none = await harness({ providers: {} });
  try {
    assert.deepEqual((await none.call("GET", "/api/auth/identity/providers")).json, { apple: false, google: false });
    const res = await none.call("POST", "/api/auth/identity/signin/start", { provider: "google" });
    assert.equal(res.status, 400);
    assert.equal(res.json.code, "unavailable");
  } finally { await none.close(); }
});

test("authorize URLs: Google id_token fragment; Apple code id_token fragment without scopes; exact return URL", async () => {
  const h = await harness();
  try {
    const g = await startWeb(h, "signin", "google", { "x-forwarded-host": HOST });
    assert.equal(g.url.origin + g.url.pathname, "https://accounts.google.com/o/oauth2/v2/auth");
    assert.equal(g.url.searchParams.get("response_type"), "id_token");
    assert.equal(g.url.searchParams.get("response_mode"), "fragment");
    assert.equal(g.url.searchParams.get("scope"), "openid email");
    assert.equal(g.url.searchParams.get("client_id"), GOOGLE_ID);
    assert.equal(g.url.searchParams.get("redirect_uri"), "https://nahj-os.web.app/api/auth/identity/google/return");
    for (const value of [g.state, g.nonce, g.bind]) assert.match(value, /^[A-Za-z0-9_-]{43}$/);
    const a = await startWeb(h, "signin", "apple", { "x-forwarded-host": HOST });
    assert.equal(a.url.origin + a.url.pathname, "https://appleid.apple.com/auth/authorize");
    assert.equal(a.url.searchParams.get("response_type"), "code id_token");
    assert.equal(a.url.searchParams.has("scope"), false);
    assert.equal(a.url.searchParams.get("redirect_uri"), "https://nahj-os.web.app/api/auth/identity/apple/return");
  } finally { await h.close(); }
});

test("an identity that is not linked is refused as «غير مربوط» and creates nothing", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    const before = h.accounts.size;
    const res = await signInViaWeb(h, "google-sub-stranger", { email: "owner@nahj.example", email_verified: true });
    assert.equal(res.status, 200);
    assert.equal(res.json.redirect, "/app?idp=not-linked&provider=google");
    assert.equal(res.json.ticket, undefined);
    assert.equal(h.accounts.size, before);
    assert.equal(h.links.size, 0);
    assert.equal(h.signIns, 0);
    assert.equal(h.audits.at(-1).action, "IDENTITY_SIGNIN_REFUSED");
  } finally { await h.close(); }
});

test("token checks: foreign key, wrong audience, issuer, nonce, HS256, stale token, foreign azp, alg:none are all refused", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    assert.equal((await linkViaWeb(h, ALICE, "sub-alice")).json.outcome, "linked");
    const cases: Array<[string, (nonce: string) => Promise<string>]> = [
      ["foreign key", (nonce) => idToken({ sub: "sub-alice", nonce }, { key: other.privateKey })],
      ["audience", (nonce) => idToken({ sub: "sub-alice", nonce }, { aud: "999999-x.apps.googleusercontent.com" })],
      ["issuer", (nonce) => idToken({ sub: "sub-alice", nonce }, { iss: "https://evil.example" })],
      ["nonce", () => idToken({ sub: "sub-alice", nonce: "A".repeat(43) })],
      ["hs256", (nonce) => new SignJWT({ sub: "sub-alice", nonce }).setProtectedHeader({ alg: "HS256" }).setIssuer("https://accounts.google.com").setAudience(GOOGLE_ID).setIssuedAt().setExpirationTime("1h").sign(randomBytes(32))],
      ["stale", (nonce) => idToken({ sub: "sub-alice", nonce }, { iat: Math.floor(Date.now() / 1000) - 3600 })],
      ["azp", (nonce) => idToken({ sub: "sub-alice", nonce, azp: "other-client" })],
      ["multi-aud without azp", (nonce) => idToken({ sub: "sub-alice", nonce }, { aud: [GOOGLE_ID, "other"] })],
    ];
    for (const [name, make] of cases) {
      const flow = await startWeb(h, "signin");
      const res = await complete(h, "google", { state: flow.state, id_token: await make(flow.nonce), bind: flow.bind });
      assert.equal(res.json.redirect, "/app?idp=failed&provider=google", name);
      assert.equal(res.json.ticket, undefined, name);
    }
    const flow = await startWeb(h, "signin");
    const unsigned = `${Buffer.from('{"alg":"none"}').toString("base64url")}.${Buffer.from(JSON.stringify({ sub: "sub-alice", nonce: flow.nonce })).toString("base64url")}.`;
    assert.equal((await complete(h, "google", { state: flow.state, id_token: unsigned, bind: flow.bind })).json.redirect, "/app?idp=failed&provider=google");
    assert.equal(h.signIns, 0);
  } finally { await h.close(); }
});

test("state is single-use and bound to the starting tab; a planted return in another browser completes nothing", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    await linkViaWeb(h, ALICE, "sub-alice");
    const flow = await startWeb(h, "signin");
    const token = await idToken({ sub: "sub-alice", nonce: flow.nonce });
    assert.equal((await complete(h, "google", { state: flow.state, id_token: token })).json.redirect, "/app?idp=expired&provider=google");
    assert.equal((await complete(h, "google", { state: flow.state, id_token: token, bind: flow.bind })).json.redirect, "/app?idp=expired&provider=google");
    const flow2 = await startWeb(h, "signin");
    const wrongBind = await complete(h, "google", { state: flow2.state, id_token: await idToken({ sub: "sub-alice", nonce: flow2.nonce }), bind: "B".repeat(43) });
    assert.equal(wrongBind.json.redirect, "/app?idp=expired&provider=google");
    const flow3 = await startWeb(h, "signin", "apple");
    assert.equal((await complete(h, "google", { state: flow3.state, id_token: token, bind: flow3.bind })).json.redirect, "/app?idp=expired&provider=google");
    const cancelled = await startWeb(h, "signin");
    assert.equal((await complete(h, "google", { state: cancelled.state, error: "access_denied", bind: cancelled.bind })).json.redirect, "/app?idp=cancelled&provider=google");
    assert.equal(h.signIns, 0);
  } finally { await h.close(); }
});

test("linked sign-in: ticket redeems once into the normal sign-in payload, with the account's own role", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw", { role: "manager" });
  try {
    assert.equal((await linkViaWeb(h, ALICE, "sub-alice", "al.person@gmail.com")).json.outcome, "linked");
    const done = await signInViaWeb(h, "sub-alice");
    assert.equal(done.json.redirect, "/app?idp=continue&provider=google");
    assert.equal(done.json.kind, "signin");
    const redeemed = await h.call("POST", "/api/auth/identity/redeem", { ticket: done.json.ticket });
    assert.equal(redeemed.status, 200);
    assert.deepEqual(redeemed.json.account, { id: ALICE, role: "manager" }, "role comes from the NAHJ account, unchanged");
    const replay = await h.call("POST", "/api/auth/identity/redeem", { ticket: done.json.ticket });
    assert.equal(replay.status, 400);
    assert.equal(replay.json.code, "expired");
    const another = await signInViaWeb(h, "sub-alice");
    assert.equal((await h.call("POST", "/api/auth/identity/link/confirm", { ticket: another.json.ticket }, sessionHeader(ALICE))).json.code, "expired");
    const links = await h.call("GET", "/api/auth/identity/links", undefined, sessionHeader(ALICE));
    assert.equal(links.json.links.length, 1);
    assert.equal(links.json.links[0].label, "al•••@gmail.com");
    assert.ok(links.json.links[0].lastUsedAt);
  } finally { await h.close(); }
});

test("sign-in gates still apply: suspended and locked accounts do not get in", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw", { name: "حساب مقفل" });
  try {
    assert.equal((await linkViaWeb(h, ALICE, "sub-alice")).json.outcome, "linked");
    const done = await signInViaWeb(h, "sub-alice");
    const redeemed = await h.call("POST", "/api/auth/identity/redeem", { ticket: done.json.ticket });
    assert.equal(redeemed.status, 429);
    assert.equal(redeemed.json.code, "locked");
    h.accounts.get(ALICE)!.active = false;
    assert.equal((await signInViaWeb(h, "sub-alice")).json.redirect, "/app?idp=inactive&provider=google");
  } finally { await h.close(); }
});

test("linking: needs the owner's session with CSRF; a stale session confirms the password", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google" })).json.code, "session-ended");
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google" }, sessionHeader(ALICE, { csrfOk: false }))).json.code, "session-ended");
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google" }, staleSession(ALICE))).json.code, "password-required");
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google", password: "nope" }, staleSession(ALICE))).json.code, "password-wrong");
    const ok = await h.call("POST", "/api/auth/identity/link/start", { provider: "google", password: "pw" }, staleSession(ALICE));
    assert.equal(ok.status, 200);
    assert.ok(ok.json.url && ok.json.bind);
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google" }, sessionHeader(ALICE))).status, 200);
    h.accounts.get(ALICE)!.active = false;
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google" }, sessionHeader(ALICE))).json.code, "inactive");
  } finally { await h.close(); }
});

test("wrong-password counter is checked and reserved atomically: 12 parallel tries → exactly 5 checked", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    const results = await Promise.all(
      Array.from({ length: 12 }, () => h.call("POST", "/api/auth/identity/link/start", { provider: "google", password: "wrong" }, staleSession(ALICE))),
    );
    assert.equal(h.passwordChecks, LINK_ATTEMPT_LIMIT);
    assert.equal(results.filter((r) => r.status === 403).length, LINK_ATTEMPT_LIMIT);
    assert.equal(results.filter((r) => r.status === 429).length, 12 - LINK_ATTEMPT_LIMIT);
    assert.equal((await h.call("POST", "/api/auth/identity/link/start", { provider: "google", password: "pw" }, staleSession(ALICE))).status, 429);
  } finally { await h.close(); }
});

test("link confirm: only the same account's session; one identity → one account; one identity per provider", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  h.addAccount(BOB, "pw2");
  try {
    const flow = await startWeb(h, "link", "google", sessionHeader(ALICE));
    const done = await complete(h, "google", { state: flow.state, id_token: await idToken({ sub: "sub-1", nonce: flow.nonce }), bind: flow.bind });
    const hijack = await h.call("POST", "/api/auth/identity/link/confirm", { ticket: done.json.ticket }, sessionHeader(BOB));
    assert.equal(hijack.status, 401);
    assert.equal(h.links.size, 0);
    assert.equal((await linkViaWeb(h, ALICE, "sub-1")).json.outcome, "linked");
    assert.equal((await linkViaWeb(h, ALICE, "sub-1")).json.outcome, "already-linked");
    const elsewhere = await linkViaWeb(h, BOB, "sub-1");
    assert.equal(elsewhere.status, 409);
    assert.equal(elsewhere.json.outcome, "linked-elsewhere");
    assert.equal((await linkViaWeb(h, ALICE, "sub-2")).json.outcome, "provider-taken");
    assert.equal(h.links.size, 1);
    assert.equal(h.links.get(linkId("google", subjectHash("google", "sub-1")))!.accountId, ALICE);
  } finally { await h.close(); }
});

test("revocation: tickets and link flows started before it die with it; relinking works after", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    await linkViaWeb(h, ALICE, "sub-1");
    const pending = await signInViaWeb(h, "sub-1");
    const linkFlow = await startWeb(h, "link", "apple", sessionHeader(ALICE));
    await new Promise((r) => setTimeout(r, 5));
    assert.equal(revokeIdentityLinks(h.store, ALICE), 1);
    assert.equal((await h.call("POST", "/api/auth/identity/redeem", { ticket: pending.json.ticket })).json.code, "not-linked");
    assert.equal((await signInViaWeb(h, "sub-1")).json.redirect, "/app?idp=not-linked&provider=google");
    const appleToken = await idToken({ sub: "apple-sub", nonce: linkFlow.nonce }, { iss: "https://appleid.apple.com", aud: APPLE_ID });
    const done = await complete(h, "apple", { state: linkFlow.state, id_token: appleToken, bind: linkFlow.bind });
    assert.equal((await h.call("POST", "/api/auth/identity/link/confirm", { ticket: done.json.ticket }, sessionHeader(ALICE))).json.outcome, "session-ended");
    assert.equal(h.links.size, 0);
    assert.equal((await linkViaWeb(h, ALICE, "sub-1")).json.outcome, "linked");
    /* سجلٌّ بقي بعد علامة إسقاطٍ أحدث منه ساقطٌ ولو لم يُحذف. */
    h.revoked.set(ALICE, Date.now() + 1000);
    assert.equal((await signInViaWeb(h, "sub-1")).json.redirect, "/app?idp=not-linked&provider=google");
    assert.equal((await h.call("GET", "/api/auth/identity/links", undefined, sessionHeader(ALICE))).json.links.length, 0);
  } finally { await h.close(); }
});

test("unlink removes the door and needs CSRF", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    await linkViaWeb(h, ALICE, "sub-1");
    assert.equal((await h.call("DELETE", "/api/auth/identity/links/google", undefined, sessionHeader(ALICE, { csrfOk: false }))).status, 401);
    assert.equal((await h.call("DELETE", "/api/auth/identity/links/google", undefined, sessionHeader(ALICE))).json.outcome, "unlinked");
    assert.equal((await h.call("DELETE", "/api/auth/identity/links/google", undefined, sessionHeader(ALICE))).status, 404);
    assert.equal((await signInViaWeb(h, "sub-1")).json.redirect, "/app?idp=not-linked&provider=google");
    assert.equal((await h.call("DELETE", "/api/auth/identity/links/google")).status, 401);
  } finally { await h.close(); }
});

test("owner and admin accounts are password-only: no link start, old links refused, roles untouched", async () => {
  const h = await harness();
  h.addAccount(ADMIN, "admin-pw", { role: "admin" });
  h.addAccount(OWNER, "owner-pw", { role: "owner" });
  try {
    for (const id of [ADMIN, OWNER]) {
      const start = await h.call("POST", "/api/auth/identity/link/start", { provider: "google" }, sessionHeader(id));
      assert.equal(start.status, 403);
      assert.equal(start.json.code, "admin-excluded");
      const list = await h.call("GET", "/api/auth/identity/links", undefined, sessionHeader(id));
      assert.equal(list.json.reason, "admin-excluded");
      assert.equal(list.json.links.length, 0);
      /* ربطٌ كُتب باليد أو قبل القاعدة لا يُدخل */
      const subHash = subjectHash("google", `sub-${id}`);
      h.store.putLink({ id: linkId("google", subHash), provider: "google", subHash, accountId: id, label: "x", linkedAt: new Date().toISOString(), linkedAtMs: Date.now() });
      assert.equal((await signInViaWeb(h, `sub-${id}`)).json.redirect, "/app?idp=not-linked&provider=google");
    }
    assert.equal(h.accounts.get(ADMIN)!.role, "admin");
    assert.equal(h.accounts.get(OWNER)!.role, "owner");
    assert.equal(h.signIns, 0);
  } finally { await h.close(); }
});

test("iPhone app sheet: PKCE-bound tickets in the fragment of our https done URL", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    await linkViaWeb(h, ALICE, "sub-1");
    const verifier = randomBytes(32).toString("base64url");
    const challenge = createHash("sha256").update(verifier).digest("base64url");
    const host = { "x-forwarded-host": HOST };
    assert.deepEqual((await h.call("POST", "/api/auth/identity/signin/start", { provider: "google", native: { challenge } }, host)).json, { native: true });
    assert.equal((await h.call("POST", "/api/auth/identity/signin/start", { provider: "google", native: { challenge: "short" } }, host)).json.code, "expired");
    const sheet = await h.call("GET", `/api/auth/identity/app/start?challenge=${challenge}`, undefined, host);
    assert.equal(sheet.status, 200);
    assert.match(sheet.headers.get("content-security-policy") || "", /script-src 'self'/);
    assert.doesNotMatch(sheet.text, /<script>/);
    const bind = /data-bind="([A-Za-z0-9_-]{43})"/.exec(sheet.text)![1];
    const url = new URL(/data-url="([^"]+)"/.exec(sheet.text)![1].replace(/&amp;/g, "&"));
    assert.equal(url.searchParams.get("redirect_uri"), "https://nahj-os.web.app/api/auth/identity/google/return");
    const again = await h.call("GET", `/api/auth/identity/app/start?challenge=${challenge}`, undefined, host);
    assert.equal(again.status, 302);
    assert.equal(again.headers.get("location"), "https://nahj-os.web.app/app-handoff/done#error=expired");
    const done = await complete(h, "google", { state: url.searchParams.get("state"), id_token: await idToken({ sub: "sub-1", nonce: url.searchParams.get("nonce") }), bind });
    const m = /^https:\/\/nahj-os\.web\.app\/app-handoff\/done#code=([A-Za-z0-9_-]{43})$/.exec(done.json.redirect);
    assert.ok(m, done.json.redirect);
    assert.equal(done.json.ticket, undefined);
    assert.equal((await h.call("POST", "/api/auth/identity/redeem", { ticket: m![1] })).json.code, "expired", "no verifier, no redeem");
    const run = async () => {
      await h.call("POST", "/api/auth/identity/signin/start", { provider: "google", native: { challenge } }, host);
      const s = await h.call("GET", `/api/auth/identity/app/start?challenge=${challenge}`, undefined, host);
      const b = /data-bind="([A-Za-z0-9_-]{43})"/.exec(s.text)![1];
      const u = new URL(/data-url="([^"]+)"/.exec(s.text)![1].replace(/&amp;/g, "&"));
      const d = await complete(h, "google", { state: u.searchParams.get("state"), id_token: await idToken({ sub: "sub-1", nonce: u.searchParams.get("nonce") }), bind: b });
      return /#code=(.+)$/.exec(d.json.redirect)![1];
    };
    assert.equal((await h.call("POST", "/api/auth/identity/redeem", { ticket: await run(), verifier: randomBytes(32).toString("base64url") })).json.code, "expired");
    const right = await h.call("POST", "/api/auth/identity/redeem", { ticket: await run(), verifier });
    assert.equal(right.status, 200);
    assert.equal(right.json.account.id, ALICE);
  } finally { await h.close(); }
});

test("iPhone app sheet linking: confirm needs the verifier", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    const verifier = randomBytes(32).toString("base64url");
    const challenge = createHash("sha256").update(verifier).digest("base64url");
    assert.deepEqual((await h.call("POST", "/api/auth/identity/link/start", { provider: "google", native: { challenge } }, sessionHeader(ALICE))).json, { native: true });
    const s = await h.call("GET", `/api/auth/identity/app/start?challenge=${challenge}`);
    const b = /data-bind="([A-Za-z0-9_-]{43})"/.exec(s.text)![1];
    const u = new URL(/data-url="([^"]+)"/.exec(s.text)![1].replace(/&amp;/g, "&"));
    const d = await complete(h, "google", { state: u.searchParams.get("state"), id_token: await idToken({ sub: "sub-native", nonce: u.searchParams.get("nonce") }), bind: b });
    const code = /#code=(.+)$/.exec(d.json.redirect)![1];
    assert.equal((await h.call("POST", "/api/auth/identity/link/confirm", { ticket: code }, sessionHeader(ALICE))).json.code, "expired");
    assert.equal(h.links.size, 0);
  } finally { await h.close(); }
});

test("pages: return and done pages load no inline script; scripts never log or keep the token", async () => {
  const h = await harness();
  try {
    const ret = await h.call("GET", "/api/auth/identity/google/return");
    assert.equal(ret.status, 200);
    assert.equal(ret.headers.get("cache-control"), "no-store");
    assert.match(ret.headers.get("content-security-policy") || "", /default-src 'none'; script-src 'self'/);
    assert.doesNotMatch(ret.text, /<script>/);
    const js = await h.call("GET", "/api/auth/identity/return.js");
    assert.match(js.text, /history\.replaceState/);
    assert.match(js.text, /sessionStorage/);
    assert.doesNotMatch(js.text, /console\./);
    assert.doesNotMatch(js.text, /localStorage/);
    const done = await h.call("GET", "/app-handoff/done");
    assert.equal(done.status, 200);
    assert.doesNotMatch(done.text, /<script/);
  } finally { await h.close(); }
});

test("no token, sub, ticket or IdP email ever reaches the logs, the audit trail or the stored link", async () => {
  const h = await harness();
  h.addAccount(ALICE, "pw");
  try {
    const marker = "sub-SECRET-marker-123";
    await linkViaWeb(h, ALICE, marker, "secret.person@gmail.com");
    const flow = await startWeb(h, "signin");
    const token = await idToken({ sub: marker, nonce: flow.nonce });
    const done = await complete(h, "google", { state: flow.state, id_token: token, bind: flow.bind });
    await h.call("POST", "/api/auth/identity/redeem", { ticket: done.json.ticket });
    const badFlow = await startWeb(h, "signin");
    const badToken = await idToken({ sub: marker, nonce: badFlow.nonce }, { key: other.privateKey });
    await complete(h, "google", { state: badFlow.state, id_token: badToken, bind: badFlow.bind });
    const haystack = [...logged, ...h.audits.map((a) => JSON.stringify(a))].join("\n");
    for (const secret of [marker, token, badToken, done.json.ticket, flow.state, flow.nonce, flow.bind, "secret.person@gmail.com", subjectHash("google", marker)]) {
      assert.equal(haystack.includes(secret), false, `leaked: ${String(secret).slice(0, 12)}…`);
    }
    const stored = JSON.stringify([...h.links.values()]);
    assert.equal(stored.includes(marker), false);
    assert.equal(stored.includes("secret.person@gmail.com"), false);
  } finally { await h.close(); }
});

test("rate limits: generous defaults; each route has its own budget; /redeem counts failures only", async () => {
  for (const route of ["providers", "signinStart", "complete", "redeemFailures", "linkConfirm"] as const) assert.ok(IDENTITY_RATE_LIMITS[route] >= 60, route);
  const h = await harness({ limits: { ...unlimited(), signinStart: 2, redeemFailures: 3 } });
  h.addAccount(ALICE, "pw");
  try {
    await linkViaWeb(h, ALICE, "sub-1");
    for (let i = 0; i < 2; i += 1) assert.equal((await h.call("POST", "/api/auth/identity/signin/start", { provider: "google" })).status, 200);
    assert.equal((await h.call("POST", "/api/auth/identity/signin/start", { provider: "google" })).status, 429);
    assert.equal((await h.call("GET", "/api/auth/identity/providers")).status, 200);
    for (let i = 0; i < 3; i += 1) assert.equal((await h.call("POST", "/api/auth/identity/redeem", { ticket: "A".repeat(43) })).status, 400);
    assert.equal((await h.call("POST", "/api/auth/identity/redeem", { ticket: "A".repeat(43) })).status, 429);
    for (const path of ["/api/auth/identity/start.js", "/api/auth/identity/return.js", "/app-handoff/done"]) {
      assert.equal((await h.call("GET", path)).status, 200, path);
    }
  } finally { await h.close(); }
});

test("origin check: cross-site browser POSTs are refused; same-origin and allowlisted origins pass", async () => {
  const h = await harness({ production: true, env: { IDENTITY_EXTRA_ORIGINS: "https://nahj-a27a4.firebaseapp.com" } });
  const host = { "x-forwarded-host": HOST };
  try {
    const post = (headers: Record<string, string>) => h.call("POST", "/api/auth/identity/signin/start", { provider: "google" }, { ...host, ...headers });
    assert.equal((await post({ "sec-fetch-site": "same-origin", origin: "https://nahj-os.web.app" })).status, 200);
    assert.equal((await post({ "sec-fetch-site": "same-site", origin: "https://nahj-a27a4.firebaseapp.com" })).status, 200);
    assert.equal((await post({})).status, 200);
    assert.equal((await post({ "sec-fetch-site": "cross-site", origin: "https://evil.example" })).status, 403);
    assert.equal((await post({ "sec-fetch-site": "cross-site" })).status, 403);
    assert.equal((await post({ origin: "https://evil.example" })).status, 403);
    assert.equal((await post({ origin: "http://localhost:3000" })).status, 403);
    assert.equal((await post({ origin: "null" })).status, 403);
    for (const [method, path] of [["POST", "/api/auth/identity/google/complete"], ["POST", "/api/auth/identity/redeem"], ["POST", "/api/auth/identity/link/confirm"], ["POST", "/api/auth/identity/link/start"], ["DELETE", "/api/auth/identity/links/google"]] as const) {
      const res = await h.call(method, path, method === "DELETE" ? undefined : {}, { ...host, "sec-fetch-site": "cross-site", origin: "https://evil.example" });
      assert.equal(res.status, 403, `${method} ${path}`);
    }
  } finally { await h.close(); }
});
