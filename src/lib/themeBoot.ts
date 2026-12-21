/*
 * المظهر: «تلقائي» (يتبع الجهاز) هو الأصل، ويختار المستخدم «نهاري» أو «ليلي» إن شاء.
 *
 * سكربتٌ واحد يُضمَّن في رأس كل صفحة (الصفحات التسويقية من server/marketingPages.ts،
 * والبرنامج من index.html — ويحرس server/theme.test.ts أن النصّين متطابقان) فيُطبَّق
 * المظهر قبل أول رسم بلا وميض. المفتاح نفسه في الموقع والبرنامج، فالاختيار ينتقل معك.
 *
 * يضع على الجذر:
 *   data-theme="light" | "dark"        المظهر الفعلي (عليه تُبنى رموز CSS)
 *   data-theme-pref="auto"|"light"|"dark"  اختيار المستخدم
 * ويضبط color-scheme ولون <meta name="theme-color"> من data-light / data-dark،
 * ويتابع تغيّر مظهر الجهاز ما دام الاختيار «تلقائي»، ويُعلم غلاف Apple (window.__nativeNav.themePref).
 *
 * window.nahjTheme = { get(): pref, resolved(): "light"|"dark", set(pref) } — ويُطلق الحدث "nahj:theme".
 * مضمَّنٌ لا ملف: سياسة CSP تعلّمه بـnonce الطلب (server/securityHeaders.ts).
 */
export const THEME_KEY = "nahj-theme";
export type ThemePref = "auto" | "light" | "dark";

/** ألوان شريط المتصفح/النظام لكل مظهر. */
export const THEME_COLOR = {
  marketing: { light: "#f4f1e8", dark: "#0e1814" },
  app: { light: "#f4f1e8", dark: "#14130f" },
} as const;

export const THEME_BOOT_SCRIPT =
  `(function(){var K="nahj-theme",d=document.documentElement,w=window,mq=null;` +
  `try{mq=w.matchMedia&&w.matchMedia("(prefers-color-scheme: dark)")}catch(e){}` +
  `function pref(){var v=null;try{v=w.localStorage.getItem(K)}catch(e){}return v==="light"||v==="dark"?v:"auto"}` +
  `function apply(p){var t=p==="auto"?(mq&&mq.matches?"dark":"light"):p;d.setAttribute("data-theme",t);d.setAttribute("data-theme-pref",p);d.style.colorScheme=t==="dark"?t:"only light";` +
  `var m=document.querySelector('meta[name="theme-color"]');if(m&&m.getAttribute("data-"+t))m.setAttribute("content",m.getAttribute("data-"+t));` +
  `var n=w.__nativeNav;if(n&&typeof n==="object")n.themePref=p;else w.__nativeNav={items:[],themePref:p};return t}` +
  `function tell(){try{w.dispatchEvent(new Event("nahj:theme"));w.dispatchEvent(new Event("native-nav"))}catch(e){}}` +
  `apply(pref());` +
  `if(mq){var on=function(){if(pref()==="auto"){apply("auto");tell()}};if(mq.addEventListener)mq.addEventListener("change",on);else if(mq.addListener)mq.addListener(on)}` +
  `w.addEventListener("storage",function(e){if(e.key===K){apply(pref());tell()}});` +
  `w.nahjTheme={get:pref,resolved:function(){return d.getAttribute("data-theme")==="dark"?"dark":"light"},` +
  `set:function(p){if(p!=="light"&&p!=="dark")p="auto";try{w.localStorage.setItem(K,p)}catch(e){}apply(p);tell()}}})();`;
