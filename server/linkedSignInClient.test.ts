/**
 * «حسابٌ واحد» في الواجهة: أين تظهر الأزرار، وقراءة معاملات العودة وتذكرة الجلسة (src/lib/linkedSignInClient.ts).
 */
import assert from "node:assert/strict";
import test from "node:test";
import {
  identitySurface, parseIdentityReturn, takeStoredTicket, createPkcePair,
  LINKED_PROVIDERS_STORAGE_KEY, readLinkedProviders, setLinkedProviders, rememberLinkedProvider, forgetLinkedProvider, signInButtonsFor,
} from "../src/lib/linkedSignInClient.ts";
import { IDENTITY_TICKET_STORAGE_KEY } from "../src/lib/linkedSignIn.ts";
import { createHash } from "node:crypto";

const env = (over: Partial<Parameters<typeof identitySurface>[0]> = {}) => ({ userAgent: "Mozilla/5.0 Safari", capacitorNative: false, macApp: false, iosSheetBridge: false, ...over });

test("surface: browser shows the buttons; iPhone app only with the 17.4+ sheet bridge; Android and Mac shells hide them", () => {
  assert.equal(identitySurface(env()), "web");
  assert.equal(identitySurface(env({ capacitorNative: true, iosSheetBridge: true })), "ios-sheet");
  assert.equal(identitySurface(env({ capacitorNative: true })), "none", "Android shell, or iPhone below 17.4");
  assert.equal(identitySurface(env({ macApp: true })), "none");
  assert.equal(identitySurface(env({ userAgent: "Mozilla/5.0 NahjMac/1.0" })), "none");
  assert.equal(identitySurface(env({ macApp: true, iosSheetBridge: true })), "none");
});

test("return params: only known outcomes and providers are accepted", () => {
  assert.deepEqual(parseIdentityReturn("?idp=not-linked&provider=google"), { outcome: "not-linked", provider: "google", kind: "signin" });
  assert.deepEqual(parseIdentityReturn("?idp=continue&provider=apple&kind=link"), { outcome: "continue", provider: "apple", kind: "link" });
  assert.equal(parseIdentityReturn("?idp=<script>"), null);
  assert.equal(parseIdentityReturn("?section=accounts"), null);
  assert.equal(parseIdentityReturn("?idp=failed&provider=evil")?.provider, null);
});

function memoryStorage(initial: Record<string, string> = {}) {
  const map = new Map(Object.entries(initial));
  return { getItem: (k: string) => map.get(k) ?? null, setItem: (k: string, v: string) => void map.set(k, v), removeItem: (k: string) => void map.delete(k), map } as unknown as Storage & { map: Map<string, string> };
}

test("stored ticket is read once and validated", () => {
  const ticket = "T".repeat(43);
  const storage = memoryStorage({ [IDENTITY_TICKET_STORAGE_KEY]: JSON.stringify({ ticket, kind: "link", provider: "google" }) });
  assert.deepEqual(takeStoredTicket(storage), { ticket, kind: "link", provider: "google" });
  assert.equal(takeStoredTicket(storage), null, "single use");
  assert.equal(takeStoredTicket(memoryStorage({ [IDENTITY_TICKET_STORAGE_KEY]: JSON.stringify({ ticket: "short", provider: "google" }) })), null);
  assert.equal(takeStoredTicket(memoryStorage({ [IDENTITY_TICKET_STORAGE_KEY]: "{not json" })), null);
  assert.equal(takeStoredTicket(null), null);
});

test("PKCE pair: S256 of a 43-char verifier", async () => {
  const { verifier, challenge } = await createPkcePair();
  assert.match(verifier, /^[A-Za-z0-9_-]{43}$/);
  assert.equal(challenge, createHash("sha256").update(verifier).digest("base64url"));
});

/* قرار المالك: أزرار شاشة الدخول لا تظهر إلا لمزوّدٍ مربوطٍ على هذا الجهاز. */
const bothOn = { apple: true, google: true };

test("device flag: no flag → no sign-in buttons, even with both providers enabled", () => {
  const storage = memoryStorage();
  assert.deepEqual(readLinkedProviders(storage), []);
  assert.deepEqual(signInButtonsFor(bothOn, readLinkedProviders(storage)), []);
  assert.deepEqual(signInButtonsFor(bothOn, readLinkedProviders(null)), [], "storage unavailable");
});

test("device flag: set after linking or linked sign-in → only that provider's button shows, and only if the server enables it", () => {
  const storage = memoryStorage();
  rememberLinkedProvider("google", storage);
  assert.deepEqual(signInButtonsFor(bothOn, readLinkedProviders(storage)), ["google"]);
  assert.deepEqual(signInButtonsFor({ apple: true, google: false }, readLinkedProviders(storage)), [], "server switch still wins");
  rememberLinkedProvider("apple", storage);
  rememberLinkedProvider("apple", storage);
  assert.deepEqual(readLinkedProviders(storage), ["apple", "google"], "no duplicates");
  assert.deepEqual(signInButtonsFor(bothOn, readLinkedProviders(storage)), ["apple", "google"]);
});

test("device flag: unlinking removes the button; an empty links list clears the flag", () => {
  const storage = memoryStorage();
  setLinkedProviders(["apple", "google"], storage);
  forgetLinkedProvider("google", storage);
  assert.deepEqual(signInButtonsFor(bothOn, readLinkedProviders(storage)), ["apple"]);
  forgetLinkedProvider("apple", storage);
  assert.deepEqual(signInButtonsFor(bothOn, readLinkedProviders(storage)), []);
  assert.equal(storage.map.has(LINKED_PROVIDERS_STORAGE_KEY), false, "flag removed, not left as []");
  setLinkedProviders(["google"], storage);
  setLinkedProviders([], storage);
  assert.equal(storage.map.has(LINKED_PROVIDERS_STORAGE_KEY), false, "links list came back empty");
});

test("device flag holds provider names only — never an id, email, sub or token", () => {
  const storage = memoryStorage();
  setLinkedProviders(["google", "a@b.example", "sub-123", "T".repeat(43), "apple", "evil"], storage);
  assert.equal(storage.map.get(LINKED_PROVIDERS_STORAGE_KEY), JSON.stringify(["apple", "google"]));
  storage.map.set(LINKED_PROVIDERS_STORAGE_KEY, JSON.stringify([{ provider: "google", sub: "x" }, "google", "x@y.z"]));
  assert.deepEqual(readLinkedProviders(storage), ["google"], "tampered values are ignored on read");
  storage.map.set(LINKED_PROVIDERS_STORAGE_KEY, "{broken");
  assert.deepEqual(readLinkedProviders(storage), []);
});
