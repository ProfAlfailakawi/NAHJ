import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import express from "express";
import type { AddressInfo } from "node:net";

/*
 * احترافية الموقع الحيّ (مراجعة 9 ديسمبر):
 *   ١. روابط التطبيق: ملفٌ حقيقي، والنسخة الثابتة في Firebase Hosting مطابقةٌ له.
 *   ٢. لا ملفات وهمية: llms.txt نصٌّ حقيقي، وأي ملفٍ غائب 404 لا صفحة التطبيق.
 *   ٣. الأيقونة والـmanifest: نسخٌ مطابقة لأيقونة التطبيق المجمّدة، لا رسم جديد.
 */
import { androidAssetLinks, ANDROID_PACKAGE, appleAppSiteAssociation, APPLE_APP_ID } from "./appLinks.ts";
import { PERMISSIONS_POLICY } from "./securityHeaders.ts";

const root = path.resolve(import.meta.dirname, "..");

test("روابط التطبيق: معرّف التطبيق الصحيح والمسارات التي يفتحها التطبيق فعلاً", () => {
  assert.equal(APPLE_APP_ID, "55V8UB9X3H.com.dralfailakawi.nahj");
  const details = appleAppSiteAssociation.applinks.details;
  assert.equal(details.length, 1);
  assert.deepEqual(details[0].appIDs, [APPLE_APP_ID]);
  const paths = details[0].components.map(c => `${c["/"]}${"#" in c ? "#" + c["#"] : ""}`);
  assert.deepEqual(paths, ["/app", "/app/*", "/#approval=*"]);
  assert.deepEqual(appleAppSiteAssociation.webcredentials.apps, [APPLE_APP_ID]);
});

test("النسخة الثابتة في Firebase Hosting مطابقةٌ لملف الخادم، ولا يتجاهلها النشر", () => {
  const expected = JSON.stringify(appleAppSiteAssociation, null, 2) + "\n";
  for (const file of ["public-empty/.well-known/apple-app-site-association", "public-empty/apple-app-site-association"]) {
    assert.equal(fs.readFileSync(path.join(root, file), "utf8"), expected, file);
  }
  const hosting = JSON.parse(fs.readFileSync(path.join(root, "firebase.json"), "utf8")).hosting;
  assert.equal(hosting.public, "public-empty");
  assert.ok(hosting.ignore.includes("**/.!(well-known)"), "مجلد .well-known يُرفع مع النشر");
  const aasa = hosting.headers.find((h: { source: string }) => h.source.includes("apple-app-site-association"));
  assert.ok(aasa.headers.some((h: { key: string; value: string }) => h.key === "Content-Type" && h.value === "application/json"));
});

test("Android App Links: الحزمة والبصمة، والنسخة الثابتة مطابقة، والبيان يفتح /app فقط بتحقّق تلقائي", () => {
  assert.equal(ANDROID_PACKAGE, "kw.edu.nahj.app");
  assert.deepEqual(androidAssetLinks[0].relation, ["delegate_permission/common.handle_all_urls"]);
  const prints = androidAssetLinks[0].target.sha256_cert_fingerprints;
  assert.equal(prints.length, 2, "مفتاح الرفع ومفتاح توقيع Google Play");
  for (const fp of prints) assert.match(fp, /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/);
  assert.ok(prints.includes("B3:CC:54:8C:71:14:1F:C0:42:A9:B4:B0:76:7E:FC:BB:11:6A:00:9A:7E:2D:8A:33:24:B6:69:C1:78:DB:18:E2"), "مفتاح توقيع Google Play");
  assert.equal(fs.readFileSync(path.join(root, "public-empty/.well-known/assetlinks.json"), "utf8"), JSON.stringify(androidAssetLinks, null, 2) + "\n");
  const manifest = fs.readFileSync(path.join(root, "google/android/app/src/main/AndroidManifest.xml"), "utf8");
  assert.match(manifest, /<intent-filter android:autoVerify="true">/);
  assert.match(manifest, /android:host="nahj-os\.web\.app"/);
  assert.deepEqual(manifest.match(/android:path(Prefix|Pattern)?="[^"]*"/g), ['android:path="/app"', 'android:pathPrefix="/app/"']);
});

test("استحقاق التطبيق يذكر النطاق الحيّ لروابط التطبيق وكلمات المرور", () => {
  const ent = fs.readFileSync(path.join(root, "apple/ios/App/App/App.entitlements"), "utf8");
  assert.match(ent, /com\.apple\.developer\.associated-domains/);
  assert.match(ent, /<string>applinks:nahj-os\.web\.app<\/string>/);
  assert.match(ent, /<string>webcredentials:nahj-os\.web\.app<\/string>/);
});

test("الخادم: الملف JSON بحالة 200، وllms.txt نصّ، والملف الغائب 404", async () => {
  process.env.NAHJ_DATABASE_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "nahj-links-")), "t.sqlite");
  const { publicRouter, spaFallbackAllowed } = await import("./publicPages.ts");
  const app = express();
  app.use(publicRouter);
  const server = app.listen(0);
  await new Promise(resolve => server.once("listening", resolve));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  try {
    for (const p of ["/.well-known/apple-app-site-association", "/apple-app-site-association"]) {
      const res = await fetch(base + p);
      assert.equal(res.status, 200, p);
      assert.match(res.headers.get("content-type") || "", /^application\/json/);
      assert.deepEqual(await res.json(), appleAppSiteAssociation);
    }
    const links = await fetch(`${base}/.well-known/assetlinks.json`);
    assert.equal(links.status, 200);
    assert.match(links.headers.get("content-type") || "", /^application\/json/);
    assert.deepEqual(await links.json(), androidAssetLinks);
    const llms = await fetch(`${base}/llms.txt`);
    assert.equal(llms.status, 200);
    assert.match(llms.headers.get("content-type") || "", /^text\/plain/);
    const text = await llms.text();
    assert.ok(text.startsWith("# نهج | NAHJ\n"));
    assert.ok(!/<html/i.test(text));
    process.env.NAHJ_MARKETING = "off";
    assert.equal((await fetch(`${base}/llms.txt`)).status, 404, "نشر العميل بلا llms.txt");
  } finally {
    delete process.env.NAHJ_MARKETING;
    server.close();
  }

  for (const p of ["/", "/app", "/try/clinic", "/index.html"]) assert.equal(spaFallbackAllowed(p), true, p);
  for (const p of ["/favicon.ico", "/manifest.json", "/assets/index-old.js", "/x.png"]) assert.equal(spaFallbackAllowed(p), false, p);
});

test("Permissions-Policy: الميكروفون للإملاء من أصل نهج وحده، والباقي مغلق", () => {
  assert.match(PERMISSIONS_POLICY, /(^|, )microphone=\(self\)/);
  for (const off of ["camera=()", "geolocation=()", "payment=()"]) assert.ok(PERMISSIONS_POLICY.includes(off), off);
  assert.match(fs.readFileSync(path.join(root, "server.ts"), "utf8"), /setHeader\("Permissions-Policy", PERMISSIONS_POLICY\)/);
});

test("manifest والأيقونات: نسخٌ مطابقة لأيقونة التطبيق المجمّدة، ومربوطة في الصفحتين", () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(root, "public/manifest.webmanifest"), "utf8"));
  assert.equal(manifest.lang, "ar");
  assert.equal(manifest.dir, "rtl");
  for (const icon of manifest.icons) assert.ok(fs.existsSync(path.join(root, "public", icon.src)), icon.src);
  const appIcon = fs.readFileSync(path.join(root, "apple/ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"));
  assert.ok(fs.readFileSync(path.join(root, "public/icon-1024.png")).equals(appIcon));
  assert.ok(fs.readFileSync(path.join(root, "public/apple-touch-icon.png")).equals(appIcon));
  assert.ok(fs.readFileSync(path.join(root, "public/icon-192.png")).equals(
    fs.readFileSync(path.join(root, "google/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png"))));
  const index = fs.readFileSync(path.join(root, "index.html"), "utf8");
  assert.match(index, /<link rel="manifest" href="\/manifest\.webmanifest"/);
  assert.match(index, /<link rel="apple-touch-icon" href="\/apple-touch-icon\.png"/);
  assert.match(index, /<html lang="ar" dir="rtl">/);
});
