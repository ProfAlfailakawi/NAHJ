import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import { buildNativeData, nativeRequestHeaders } from "../src/native/nativeData.ts";

/* لقطة الصفحة للشاشات الأصلية: صغيرة، بلا أسرار، وتفرّغ عند الخروج. */

test("حسابٌ داخل: المعرّف والدور واللغة وطلب الاعتماد المفتوح", () => {
  const d = buildNativeData({ accountId: "acc-1", role: "manager", authenticated: true, locale: "en", approval: "apr-9" });
  assert.deepEqual(d, { v: 1, account: "acc-1", authenticated: true, role: "manager", locale: "en", approval: "apr-9", demo: false });
});

test("الزائر والخروج لا يتركان أثراً: لا حساب ولا دور ولا طلب اعتماد", () => {
  const d = buildNativeData({ accountId: "acc-1", role: "admin", authenticated: false, locale: "ar", approval: "apr-9" });
  assert.equal(d.account, null);
  assert.equal(d.role, null);
  assert.equal(d.approval, null);
  assert.equal(d.authenticated, false);
});

test("اللغة: «en» وحدها إنجليزية، وغيرها عربية", () => {
  assert.equal(buildNativeData({ authenticated: false, locale: "en" }).locale, "en");
  assert.equal(buildNativeData({ authenticated: false, locale: "fr" }).locale, "ar");
});

test("البيئة التجريبية بلا حساب: مفتاح كاش لكل قطاع، ويُعلَّم العرض", () => {
  const d = buildNativeData({ accountId: null, authenticated: true, locale: "ar", demo: true, demoSector: "clinic" });
  assert.equal(d.account, "demo:clinic");
  assert.equal(d.authenticated, true);
  assert.equal(d.demo, true);
  const other = buildNativeData({ accountId: null, authenticated: true, locale: "ar", demo: true, demoSector: "law" });
  assert.notEqual(other.account, d.account);
});

test("مصادَقٌ بلا مفتاح (لا حساب ولا عرض) = غير مصادَق", () => {
  assert.equal(buildNativeData({ accountId: null, authenticated: true, locale: "ar" }).authenticated, false);
});

test("ترويسات الطلب الأصلي: CSRF ولغة، ولا CSRF فارغ", () => {
  assert.deepEqual(nativeRequestHeaders("tok", "en"), { "X-NAHJ-Lang": "en", "X-CSRF-Token": "tok" });
  assert.deepEqual(nativeRequestHeaders("", "ar"), { "X-NAHJ-Lang": "ar" });
});

test("اللقطة لا تحمل رمزاً ولا كلمة مرور ولا بريداً", () => {
  const json = JSON.stringify(buildNativeData({ accountId: "acc-1", role: "admin", authenticated: true, locale: "ar" }));
  assert.doesNotMatch(json, /csrf|token|password|email|@/i);
});

test("App.tsx ينشر اللقطة ويسجّل ترويسات الطلب الأصلي وأفعاله المغلقة", () => {
  const app = fs.readFileSync("src/App.tsx", "utf8");
  assert.match(app, /publishNativeData\(buildNativeData\(/);
  assert.match(app, /registerNativeAuth\(/);
  assert.match(app, /registerNativeActions\(\{closeApproval/);
});
