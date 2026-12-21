import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";

/*
 * المظهر: «تلقائي» (يتبع الجهاز) هو الأصل في كل الصفحات، و«نهاري» و«ليلي» باختيار المستخدم.
 *   T1) سكربت الإقلاع نفسه في index.html وفي الصفحات التسويقية، في الرأس قبل أي رسم، ومع لونَي theme-color.
 *   T2) سلوكه: بلا اختيار يتبع الجهاز، والاختيار يُحفظ بالمفتاح نفسه ويغلب الجهاز، ويُعلَن لغلاف Apple.
 *   T3) الصفحات التسويقية: مبدّل «المظهر» بثلاثة خيارات، ورموز ليلية، والشعار ثابت الألوان.
 *   T4) index.html يُرسل نصّاً (لا ملفاً) فيحمل سكربته nonce الطلب تحت CSP.
 */

const { THEME_BOOT_SCRIPT, THEME_KEY } = await import("../src/lib/themeBoot.ts");
const { renderLandingPage, renderTermsPage, renderPrivacyPage, THEME_PICKER } = await import("./marketingPages.ts");
const read = (file: string) => fs.readFileSync(path.resolve(file), "utf8");

test("T1 سكربت المظهر واحدٌ في البرنامج والصفحات التسويقية، في الرأس", () => {
  const index = read("index.html");
  assert.ok(index.includes(`<script>${THEME_BOOT_SCRIPT}</script>`), "index.html يحمل نصّ src/lib/themeBoot.ts حرفياً");
  const head = index.slice(0, index.indexOf("</head>"));
  assert.ok(head.indexOf(THEME_BOOT_SCRIPT) > head.indexOf('name="theme-color"'), "بعد meta theme-color (يضبط لونه)");
  assert.match(index, /name="theme-color" content="#f4f1e8" data-light="#f4f1e8" data-dark="#14130f"/);
  for (const html of [renderLandingPage(), renderTermsPage(), renderPrivacyPage()]) {
    const h = html.slice(0, html.indexOf("</head>"));
    assert.ok(h.includes(`<script>${THEME_BOOT_SCRIPT}</script>`));
    assert.match(h, /name="theme-color" content="#f4f1e8" data-light="#f4f1e8" data-dark="#0e1814"/);
  }
  assert.equal(THEME_KEY, "nahj-theme");
});

function run(stored: string | null, deviceDark: boolean) {
  const attrs: Record<string, string> = {};
  const meta: Record<string, string> = { content: "#f4f1e8", "data-light": "#f4f1e8", "data-dark": "#0e1814" };
  const store = new Map<string, string>(stored === null ? [] : [[THEME_KEY, stored]]);
  const events: string[] = [];
  const listeners: Record<string, () => void> = {};
  const mq = { matches: deviceDark, addEventListener: (_: string, fn: () => void) => { listeners.media = fn; } };
  const window: any = {
    matchMedia: () => mq,
    localStorage: { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => store.set(k, v) },
    addEventListener: () => {},
    dispatchEvent: (e: { type: string }) => events.push(e.type),
  };
  const document = {
    documentElement: { setAttribute: (k: string, v: string) => { attrs[k] = v; }, getAttribute: (k: string) => attrs[k] ?? null, style: {} as any },
    querySelector: () => ({ getAttribute: (k: string) => meta[k] ?? null, setAttribute: (k: string, v: string) => { meta[k] = v; } }),
  };
  vm.runInNewContext(THEME_BOOT_SCRIPT, { window, document, Event: class { constructor(public type: string) {} } });
  return { attrs, meta, store, events, window, mq, listeners, document };
}

test("T2 تلقائي يتبع الجهاز، والاختيار يُحفظ ويغلب، ويُعلَن لغلاف Apple", () => {
  let r = run(null, true);
  assert.equal(r.attrs["data-theme"], "dark", "جهاز ليلي بلا اختيار ← ليلي");
  assert.equal(r.attrs["data-theme-pref"], "auto");
  assert.equal(r.document.documentElement.style.colorScheme, "dark");
  assert.equal(r.meta.content, "#0e1814");
  assert.equal(r.window.__nativeNav.themePref, "auto");

  r = run(null, false);
  assert.equal(r.attrs["data-theme"], "light");
  assert.equal(r.meta.content, "#f4f1e8");

  r = run("light", true);
  assert.equal(r.attrs["data-theme"], "light", "اختيار «نهاري» يغلب الجهاز الليلي");
  assert.equal(r.document.documentElement.style.colorScheme, "only light", "بلا only يعيد Safari تلوين النهاري على جهاز ليلي");
  r = run("dark", false);
  assert.equal(r.attrs["data-theme"], "dark");
  r = run("garbage", true);
  assert.equal(r.attrs["data-theme-pref"], "auto", "قيمة مجهولة ← تلقائي");

  r = run(null, false);
  r.window.nahjTheme.set("dark");
  assert.equal(r.store.get(THEME_KEY), "dark");
  assert.equal(r.attrs["data-theme"], "dark");
  assert.equal(r.window.__nativeNav.themePref, "dark");
  assert.ok(r.events.includes("nahj:theme") && r.events.includes("native-nav"));
  r.window.nahjTheme.set("auto");
  r.mq.matches = true; r.listeners.media();
  assert.equal(r.attrs["data-theme"], "dark", "تحت «تلقائي» يتبع تغيّر الجهاز");
  r.window.nahjTheme.set("light");
  r.mq.matches = false; r.listeners.media(); r.mq.matches = true; r.listeners.media();
  assert.equal(r.attrs["data-theme"], "light", "اختيارٌ صريح لا يتبع الجهاز");
});

test("T3 الصفحات التسويقية: «المظهر» بثلاثة خيارات، ورموز ليلية، والشعار ثابت", () => {
  const html = renderLandingPage();
  assert.ok(html.includes(THEME_PICKER));
  assert.match(THEME_PICKER, /<span id="theme-pick-label">المظهر<\/span>/);
  for (const [pref, label] of [["auto", "تلقائي"], ["light", "نهاري"], ["dark", "ليلي"]]) {
    assert.ok(THEME_PICKER.includes(`data-theme-choice="${pref}"`) && THEME_PICKER.includes(`>${label}</button>`));
  }
  assert.match(html, /:root\[data-theme="dark"\] \{ color-scheme:dark;/);
  assert.match(html, /:root\[data-theme="dark"\] \.brand svg \{ --card:#fffdf7; --line:#e2e8e4; --ink:#10251f; --moss:#2f7d65; \}/, "ألوان الشعار نفسها في الليلي");
  assert.match(html, /:root\[data-theme="dark"\] \.final \{/, "الخاتمة ليست جزيرةً بيضاء في الليلي");
});

test("T4 index.html يُرسل نصّاً قبل الملفات الثابتة فيحمل سكربتُ المظهر nonce الطلب", () => {
  const server = read("server.ts");
  const route = server.indexOf('app.get(["/", "/index.html"], sendIndex)');
  assert.ok(route > 0 && route < server.indexOf("app.use(express.static(distPath))"));
  assert.ok(!/res\.sendFile\(indexPath\)/.test(server), "sendFile يتجاوز nonceScripts");
});
