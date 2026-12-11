import assert from "node:assert/strict";
import test from "node:test";

/*
 * When the host (Firebase Hosting) strips Set-Cookie for everything but `__session`, the page keeps the CSRF token
 * it received in the login body in its own readable cookie, so `X-CSRF-Token` and the native shell keep working.
 */

const doc = { cookie: "", documentElement: { lang: "ar" } };
const jar = new Map<string, string>();
Object.defineProperty(doc, "cookie", {
  get: () => [...jar].map(([k, v]) => `${k}=${v}`).join("; "),
  set: (line: string) => {
    const [pair, ...attrs] = line.split(";").map(p => p.trim());
    const [k, ...v] = pair.split("=");
    if (attrs.some(a => /^Max-Age=0$/i.test(a))) jar.delete(k); else jar.set(k, v.join("="));
    lastCookieLine = line;
  },
});
let lastCookieLine = "";
(globalThis as Record<string, unknown>).document = doc;
(globalThis as Record<string, unknown>).window = { dispatchEvent: () => true };
(globalThis as Record<string, unknown>).location = { protocol: "https:" };
(globalThis as Record<string, unknown>).fetch = async () =>
  new Response(JSON.stringify({ account: { id: "a" }, csrfToken: "issued-token", expiresAt: new Date(Date.now() + 3600_000).toISOString() }),
    { status: 200, headers: { "content-type": "application/json" } });

const { authApi, csrfToken, adoptCsrfToken } = await import("../src/lib/api.ts");

test("login keeps the issued CSRF token readable when the server's Set-Cookie never arrived", async () => {
  assert.equal(csrfToken(), "");
  await authApi.login("a@b.c", "x");
  assert.equal(csrfToken(), "issued-token");
  assert.match(lastCookieLine, /SameSite=Strict/); assert.match(lastCookieLine, /Secure/);
  assert.match(lastCookieLine, /Max-Age=(3[56]\d\d)\b/, "expiry follows the session");
});

test("a cookie the server did set is the reference and is not overwritten", () => {
  jar.set("nahj_csrf", "from-server");
  lastCookieLine = "";
  adoptCsrfToken("from-server");
  assert.equal(lastCookieLine, "", "nothing written when it already matches");
});

test("logout forgets the token", async () => {
  jar.set("nahj_csrf", "issued-token");
  (globalThis as Record<string, unknown>).fetch = async () => new Response(null, { status: 204 });
  await authApi.logout();
  assert.equal(csrfToken(), "");
});
