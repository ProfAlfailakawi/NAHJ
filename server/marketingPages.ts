import { NATIVE_POLISH_INLINE } from "./nativePolishInline.ts";
import { listSectors, getSectorPack, EDUCATION_CODE } from "./packs/index.ts";
import { escapeHtml, publicPlans, CUSTOM_PRICE } from "./publicPages.ts";
import { sectorGlyph } from "./sectorIcons.ts";
import { FONT_FACE_CSS, FONT_PRELOAD_LINK } from "./fontFace.ts";
import { THEME_BOOT_SCRIPT, THEME_COLOR } from "../src/lib/themeBoot.ts";

/*
 * الصفحات التسويقية: الهبوط، والشروط، والخصوصية.
 *
 * كان الرابط الرئيسي يفتح نموذج دخولٍ مباشرة. فمن يصله رابط نهج في رسالة يرى
 * «البريد الإلكتروني / كلمة المرور» ولا يعرف ما المنتج، ولا لأي قطاع هو،
 * ولا أن بوسعه تجربته بلا حساب. والصفحة هنا تقول ذلك في الشاشة الأولى، وتُدخل
 * كل زائرٍ إلى طلب عرضٍ على قطاعه هو. والعرض التجريبي نفسه أداةٌ يعرضها المالك
 * (روابط /try في لوحته)، لا بابٌ مفتوح لكل زائر.
 *
 * صفحاتٌ مكتفية بذاتها: لا إطار عمل، لا طلب شبكة بعد التحميل، وكل نصٍّ متغيّر
 * يُهرَّب.
 */

/* ------------------------------------------------- سُلّم الصلاحية المصغّر */

/**
 * سُلّم L0..L6 مصغّر يُضاء حتى سقفٍ حقيقي (`<ol class="jr" data-cap="N">`).
 *
 * الحالة الافتراضية مكتملة (بلا سكربت أو مع «تقليل الحركة»)؛ والسكربت يُطفئ
 * الدرجات ثم يُضيئها واحدةً واحدة عند ظهور كل سُلّم في الشاشة، مرة واحدة،
 * ولا يتجاوز السقف أبداً. نصٌّ خالص بلا إطار عمل، فيصلح للصفحات المرسومة من الخادم.
 */
export const JOURNEY_CSS = `
  .jr { display:flex; margin:14px 0 2px; padding:0; list-style:none; }
  .jr li { position:relative; flex:1; min-width:0; display:flex; flex-direction:column; align-items:center; gap:3px; font-size:13px; font-weight:800; line-height:1.3; color:var(--muted); transition:color .3s .2s; }
  .jr li.lit { color:var(--ink); }
  .jr .n { position:relative; display:block; width:16px; height:16px; border-radius:50%; background:var(--card); box-shadow:inset 0 0 0 2px var(--line); transition:background-color .3s .2s, box-shadow .3s .2s; }
  .jr .n::after { content:""; position:absolute; inset-inline-start:5px; top:2px; width:4px; height:8px; border:solid var(--bg); border-width:0 2px 2px 0; transform:rotate(45deg); opacity:0; transition:opacity .3s .2s; }
  .jr li.lit .n { background:var(--moss); box-shadow:none; }
  .jr li.lit .n::after { opacity:1; }
  .jr li.lit.cap .n { box-shadow:0 0 0 3px color-mix(in srgb, var(--moss) 22%, transparent); }
  .jr li + li::before, .jr li + li::after { content:""; position:absolute; top:7px; inset-inline-start:calc(-50% + 11px); width:calc(100% - 22px); height:2px; border-radius:2px; background:var(--line); }
  .jr li + li::after { background:var(--moss); transform:scaleX(0); transform-origin:left center; transition:transform .45s cubic-bezier(.5,.1,.2,1); }
  [dir="rtl"] .jr li + li::after { transform-origin:right center; }
  [dir="rtl"] [dir="ltr"] .jr li + li::after { transform-origin:left center; }
  [dir="ltr"] [dir="rtl"] .jr li + li::after { transform-origin:right center; }
  .jr li + li:dir(ltr)::after { transform-origin:left center; }
  .jr li + li:dir(rtl)::after { transform-origin:right center; }
  .jr li + li.lit::after { transform:scaleX(1); }
  .jr li.just .n { animation:jrHalo 1.5s ease-out .2s 1; }
  @keyframes jrHalo { 0% { box-shadow:0 0 0 0 color-mix(in srgb, var(--moss) 40%, transparent); } 100% { box-shadow:0 0 0 9px color-mix(in srgb, var(--moss) 0%, transparent); } }
  @media (prefers-reduced-motion:reduce) { .jr *, .jr li, .jr li::before, .jr li::after { transition:none !important; animation:none !important; } }
`;

export const JOURNEY_SCRIPT = `
  (function () {
    var lists = document.querySelectorAll(".jr[data-cap]");
    if (!lists.length || !window.IntersectionObserver) return;
    if (window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    Array.prototype.forEach.call(lists, function (el) {
      var cells = el.children, cap = Math.min(+el.getAttribute("data-cap") || 0, cells.length - 1);
      var h = el.getBoundingClientRect().height;
      if (!h) return;
      Array.prototype.forEach.call(cells, function (c) { c.classList.remove("lit", "just"); });
      var step = Math.min(750, Math.max(350, 4000 / (cap + 1)));
      var need = Math.max(.05, Math.min(.6, .9 * window.innerHeight / h));
      var io = new IntersectionObserver(function (entries) {
        if (!entries[0].isIntersecting || entries[0].intersectionRatio < need - .01) return;
        io.disconnect();
        var k = 0;
        (function next() {
          if (k > cap) return;
          if (k) cells[k - 1].classList.remove("just");
          cells[k].classList.add("lit", "just");
          k++;
          setTimeout(next, step);
        })();
      }, { threshold: need });
      io.observe(el);
    });
  })();
`;

/** بريد التواصل التجاري إن ضُبط. */
export function contactEmail(): string {
  const value = (process.env.NAHJ_CONTACT_EMAIL || "").trim();
  return /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/.test(value) ? value : "";
}

/** رقم واتساب للتواصل التجاري (أرقام فقط بالصيغة الدولية) إن ضُبط. */
export function contactWhatsapp(): string {
  const digits = (process.env.NAHJ_CONTACT_WHATSAPP || "").replace(/[^\d]/g, "");
  return digits.length >= 8 && digits.length <= 15 ? digits : "";
}

/** الاسم القانوني لمشغّل المنصة كما يُكتب في الشروط والخصوصية. */
function legalName(): string {
  return (process.env.NAHJ_LEGAL_NAME || "").trim() || "مشغّل منصة نهج";
}

/* ------------------------------------------------------------ ركن الودجت (iPhone Duo) */

/*
 * «ركن الودجت» في الصفحات المصيَّرة من الخادم: صفر. هذه الصفحات لا تحمّل حزمة الواجهة ولا علامات Duo، والتفعيل بحجم
 * النافذة وحده كان يطابق كل iPhone عادي ونافذة الحاسوب الضيقة فيترك شريطاً فارغاً على اليمين. يحرسها server/duoLayout.test.ts.
 */
export const DUO_WIDGET_CSS = `
  :root { --duo-widget-w:0px; --duo-widget-gap:0px; --duo-widget-h:0px; --duo-widget-clear:calc(var(--duo-widget-w) + var(--duo-widget-gap)); }
  /* الترويسة لاصقة بارتفاعها المعتاد؛ الشعار (أول عنصر عند اليمين الفيزيائي) يتراجع عن الودجت، وما تحتها يبدأ تحته. */
  .top .wrap { padding-right:max(20px, calc(env(safe-area-inset-right, 0px) + 8px), var(--duo-widget-clear)); }
  .top + * { margin-top:max(0px, calc(var(--duo-widget-h) - 66px)); }
  /* الداخلية طولًا (≈669×951): الساعة شريطٌ علوي (safe-area-inset-top ≈ 82px في التطبيق)، فتنزل الترويسة تحته بدل أن تقع في الشريط.
     حدّها حجمُ الشاشة (669–720 عرضًا، نسبتها ≤ 1.5) فلا يتغيّر iPhone ولا iPad. */
  @media screen and (orientation:portrait) and (min-width:600px) and (max-width:720px) and (max-aspect-ratio:3/2) {
    .top { padding-top:env(safe-area-inset-top, 0px); }
  }
  /* At the narrow portrait Duo pose the reserved corner leaves little header
     width. Keep the primary login and demo actions reachable without pushing
     the navigation beyond the physical left edge. */
  @media screen and (orientation: portrait) and (max-width: 430px) and (min-height: 360px) and (min-aspect-ratio: 4/7) {
    .top .wrap { gap:8px; }
    .top nav { gap:0; }
    .top nav a.keep[href="/pricing"] { display:none; }
    .top nav a.keep[href="/app"] { padding-inline:8px; }
  }
`;

/* ------------------------------------------------------------ الإطار */

export const BASE_STYLE = `${FONT_FACE_CSS}
  :root { color-scheme:only light; --ink:#10251f; --muted:#5d716b; --line:#e2e8e4; --moss:#2f7d65; --moss-soft:#e7f1ec; --moss-ink:#276b56; --amber:#b9852f; --amber-soft:#f6ecd6; --amber-ink:#7d5712; --sky:#4a63cf; --sky-soft:#e8ecfb; --sky-ink:#3a4fb0; --coral:#c2553f; --violet:#7357c4; --err:#b3392b; --bg:#f4f1e8; --card:#fffdf7; --foot:#4a5c56; --shade:#000; --top-shadow:rgba(16,37,31,.5); --r:20px; --shadow:0 18px 40px -26px rgba(16,37,31,.45); }
  /* الليلي: سطوحٌ من حبرٍ وطحلبٍ عميق لا قلبٌ آلي للألوان. يضعه سكربت المظهر (src/lib/themeBoot.ts) قبل أول رسم. */
  :root[data-theme="dark"] { color-scheme:dark; --ink:#e8eee9; --muted:#a3b6ae; --line:#26372f; --moss:#5fc29e; --moss-soft:#173629; --moss-ink:#93dcbd; --amber:#e3a653; --amber-soft:#382a14; --amber-ink:#f0c584; --sky:#93a6f4; --sky-soft:#1c2545; --sky-ink:#b9c5f8; --coral:#ef9079; --violet:#b39cf1; --err:#f2978a; --bg:#0e1814; --card:#14231e; --foot:#b4c4bd; --shade:#fff; --top-shadow:rgba(0,0,0,.7); --shadow:0 18px 40px -24px rgba(0,0,0,.85); }
  /* الشعار ثابتٌ في المظهرين: ألوانه هي نفسها (لا يتبع رموز الليلي). */
  /* الإجراء الأساسي في الليلي طحلبيٌّ مضيء بحبرٍ داكن — لا زرٌّ أبيض يبهر العين. */
  :root[data-theme="dark"] .btn.primary, :root[data-theme="dark"] .top nav a.cta { background:var(--moss); color:#06120d; border-color:var(--moss); }
  :root[data-theme="dark"] .top nav a.cta:hover { background:#79d3b1; }
  :root[data-theme="dark"] .brand svg { --card:#fffdf7; --line:#e2e8e4; --ink:#10251f; --moss:#2f7d65; }
    * { box-sizing:border-box; }
  html { scroll-behavior:smooth; }
  body { margin:0; background:var(--bg); color:var(--ink); font-family:"Cairo",system-ui,"Segoe UI",Tahoma,sans-serif; line-height:1.85; font-size:17px; }
  a { color:inherit; }
  .wrap { max-width:1120px; margin:0 auto; padding:0 20px; }
  .top { position:sticky; top:0; z-index:5; background:var(--bg); box-shadow:0 8px 22px -20px var(--top-shadow); border-bottom:1px solid var(--line); }
  .top .wrap { display:flex; align-items:center; gap:18px; height:66px; }
  .brand { display:flex; align-items:center; min-height:44px; gap:10px; font-weight:900; font-size:21px; text-decoration:none; }
  .brand svg { width:34px; height:34px; }
  .top nav { margin-inline-start:auto; display:flex; align-items:center; gap:6px; }
  .top nav a { text-decoration:none; padding:8px 12px; min-height:44px; display:inline-flex; align-items:center; border-radius:10px; font-weight:700; font-size:15px; color:var(--muted); }
  .top nav a:hover { color:var(--ink); background:var(--card); }
  .top nav a.cta { background:var(--ink); color:var(--bg); }
  .top nav a { white-space:nowrap; }
  ${DUO_WIDGET_CSS}
  /* الترويسة لاصقة: القفز إلى قسمٍ لا يُخفي عنوانه تحتها. */
  [id] { scroll-margin-top:84px; }
  .btn { display:inline-flex; align-items:center; justify-content:center; gap:8px; padding:14px 22px; border-radius:14px; font-weight:800; text-decoration:none; border:1px solid var(--line); background:var(--card); color:var(--ink); font-size:16px; font-family:inherit; cursor:pointer; transition:transform .2s, box-shadow .2s, border-color .2s, background .2s; }
  .btn:hover { transform:translateY(-2px); box-shadow:var(--shadow); border-color:var(--moss); }
  .btn.primary { background:var(--ink); color:var(--bg); border-color:var(--ink); }
  .btn.primary:hover { border-color:var(--ink); }
  .btn:disabled { opacity:.6; cursor:progress; transform:none; box-shadow:none; }
  .chip { display:inline-flex; align-items:center; gap:6px; font-weight:800; font-size:13.5px; line-height:1.4; padding:3px 12px; border-radius:999px; background:var(--moss-soft); color:var(--moss-ink); white-space:nowrap; }
  .chip::before { content:""; width:7px; height:7px; border-radius:50%; background:currentColor; }
  .chip.sim { background:var(--amber-soft); color:var(--amber-ink); }
  .chip.soon { background:var(--sky-soft); color:var(--sky-ink); }
  .honest { background:var(--card); border:1px solid var(--line); border-radius:var(--r); padding:24px; }
  .honest ul { margin:12px 0 0; padding:0; list-style:none; display:grid; gap:12px; }
  .honest li { display:grid; grid-template-columns:auto 1fr; gap:4px 14px; align-items:start; }
  .honest li > strong { grid-column:1; }
  @media (max-width:560px) { .honest li { grid-template-columns:1fr; } }
  .btn:focus-visible, .top nav a:focus-visible, .sector a:focus-visible { outline:3px solid var(--moss); outline-offset:2px; }
  footer { border-top:1px solid var(--line); margin-top:72px; padding:32px 0 48px; color:var(--muted); font-size:15px; }
  footer .wrap { display:flex; flex-wrap:wrap; gap:14px 26px; align-items:center; }
  footer nav { display:flex; flex-wrap:wrap; gap:4px 18px; }
  footer nav a { display:inline-flex; align-items:center; min-height:44px; }
  footer a { text-decoration:none; font-weight:700; display:inline-flex; align-items:center; min-height:32px; color:var(--foot); }
  footer a:hover { color:var(--ink); }
  /* «المظهر»: تلقائي · نهاري · ليلي. يظهر حين يعمل السكربت فقط (بلا سكربت لا اختيار يُحفظ). */
  .theme-pick { margin-inline-start:auto; display:flex; align-items:center; gap:10px; }
  html:not([data-theme-pref]) .theme-pick { display:none; }
  .theme-pick > span { font-weight:800; color:var(--foot); }
  .theme-pick .seg { display:inline-flex; gap:2px; padding:3px; border:1px solid var(--line); border-radius:999px; background:var(--card); }
  .theme-pick button { min-height:44px; padding:0 14px; border:0; border-radius:999px; background:transparent; color:var(--foot); font:inherit; font-size:14px; font-weight:800; cursor:pointer; }
  .theme-pick button:hover { color:var(--ink); }
  .theme-pick button[aria-pressed="true"] { background:var(--ink); color:var(--bg); }
  .theme-pick button:focus-visible { outline:3px solid var(--moss); outline-offset:2px; }
  @media (max-width:720px) { .theme-pick { margin-inline-start:0; } }
  @media (max-width:720px) {
    body { font-size:16px; }
    .top nav a:not(.cta):not(.keep) { display:none; }
    .top .wrap { gap:10px; }
    .top nav { gap:2px; }
    .top nav a { padding:7px 9px; font-size:14px; min-height:44px; display:inline-flex; align-items:center; }
    /* الجوال: صفحةٌ أقصر — تُطوى التفاصيل المكرِّرة، ويبقى المعنى في العناوين والخطوات. */
    .levels, #how > .sub { display:none; }
    .trust p { display:none; }
    .sectors .sector p, .sectors .sector ul, .sectors .sector .acts .more { display:none; }
    .hero figure.pv { display:none; }
    html body .sectors { grid-template-columns:1fr 1fr !important; gap:10px; }
    .sectors .sector, .sectors .sector:first-child { grid-column:auto; display:flex; flex-direction:column; padding:14px; gap:10px; }
    .sectors .sector .head { flex-direction:column; align-items:flex-start; gap:8px; }
    .sectors .sector .org { display:none; }
    .sectors .sector .acts a.try { width:100%; justify-content:center; padding-inline:8px; font-size:14px; }
    .trust h3 { margin-bottom:0; }
    .step p { font-size:15px; }
    section { padding-block:clamp(28px,7vw,40px); }
  }
  @media (max-width:900px) { footer nav { gap:4px 8px; } footer nav a { display:inline-flex; align-items:center; min-height:44px; padding:0 6px; } }
  @media (max-width:380px) { .top nav a.keep[href="/pricing"] { display:none; } }
  /* داخل تطبيق iOS (يضيف السكربت أدناه الصنف ios-shell): لا أسعار ولا باقات ولا روابط إليها. */
  .ios-only { display:none; }
  html.ios-shell .ios-hide { display:none !important; }
  html.ios-shell .ios-only { display:revert; }
  /* iPhone Duo / آيفون عرضي: الصفحة تمتد حتى الحافة (viewport-fit=cover) — الخلفيات والترويسة
     اللاصقة من حافة لحافة، والمحتوى وحده يبتعد عن الكاميرا بجهتيه الفعليتين (لا inline: RTL يعكسها). */
  body .wrap, body .doc-layout { padding-left:max(20px, calc(env(safe-area-inset-left, 0px) + 8px)); padding-right:max(20px, calc(env(safe-area-inset-right, 0px) + 8px)); }
  footer { padding-bottom:max(48px, calc(env(safe-area-inset-bottom, 0px) + 24px)); }
  @media (prefers-reduced-motion:reduce) { html { scroll-behavior:auto; } *, *::before, *::after { transition-duration:.01ms !important; animation-duration:.01ms !important; animation-iteration-count:1 !important; } }
`;

export const MARK = `<svg viewBox="0 0 72 72" fill="none" aria-hidden="true"><rect x="2" y="2" width="68" height="68" rx="23" fill="var(--card)" stroke="var(--line)"/><path d="M19.4 51.94H27.5A8.5 8.5 0 0 0 36 43.44V28.56A8.5 8.5 0 0 1 44.5 20.06H52.6" stroke="var(--moss)" stroke-width="6.64" stroke-linecap="round"/><circle cx="19.4" cy="51.94" r="7.44" fill="#5e79f2"/><circle cx="36.0" cy="36.0" r="1.99" fill="#fffdf6"/><circle cx="52.6" cy="20.06" r="9.3" fill="#f2a444"/></svg>`;

/* تشخيص ركن الودجت: يُحمَّل public/duo-debug.js فقط مع ?duo-debug=1. */
export const DUO_DEBUG_LOADER = `if(/[?&]duo-debug=1(&|$)/.test(location.search)){var s=document.createElement('script');s.src='/duo-debug.js';document.head.appendChild(s);}`;

/*
 * تطبيق iOS هو هذا الموقع نفسه داخل غلاف Capacitor (الوضع المُستضاف)، فلا يعرف الخادم أن الطلب
 * منه. الغلاف يحقن window.Capacitor قبل سكربتات الصفحة، فيُضاف الصنف ios-shell قبل أول رسم.
 * ثم يُزال كل عنصرٍ معلَّم ios-hide من الشجرة نفسها، فلا يبقى سعرٌ في الصفحة ولو مخفياً.
 * الموقع (غير iOS) لا يتغيّر فيه حرف.
 */
export const IOS_SHELL_HEAD_SCRIPT = `try{var c=window.Capacitor;if(window.__nahjMacApp===true||(c&&c.isNativePlatform&&c.isNativePlatform()&&c.getPlatform&&c.getPlatform()==='ios')){document.documentElement.classList.add('ios-shell');}}catch(e){}`;
/*
 * تطبيق Apple وعرضٌ كان مفتوحاً وانتهت كعكته (ساعة): «/» تعيد هذه الصفحة الثابتة، فلا يعمل التطبيق الذي
 * يستأنف العرض ويضيع اختصار الشاشة الرئيسية. تُسلَّم إلى `/app` بعد وصول الصفحة كاملةً (DOMContentLoaded):
 * القفزُ وهي ما زالت تصل يُلغي بقيّتها، وغلافُ iOS كان يحسب الإلغاء انقطاعاً فيعرض «أعد المحاولة» والاتصال سليم.
 * المفتاح والمهلة كما في src/lib/appDemoMemory.ts.
 */
export const IOS_APP_DEMO_HANDOFF_SCRIPT = `try{if(document.documentElement.classList.contains('ios-shell')){var m=JSON.parse(localStorage.getItem('nahj_app_demo_v1')||'null');if(m&&Date.now()-Number(m.at)<604800000){var go=function(){location.replace('/app');};document.documentElement.style.visibility='hidden';if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',go);else go();}}}catch(e){}`;
export const IOS_SHELL_STRIP_SCRIPT = `if(document.documentElement.classList.contains('ios-shell')){document.querySelectorAll('.ios-hide').forEach(function(n){n.remove();});}`;

/* مبدّل «المظهر» في تذييل كل صفحة — المفتاح نفسه في البرنامج (src/components/wave/InkToggle.tsx). */
export const THEME_PICKER = `<div class="theme-pick" role="group" aria-labelledby="theme-pick-label"><span id="theme-pick-label">المظهر</span><span class="seg">${
  [["auto", "تلقائي"], ["light", "نهاري"], ["dark", "ليلي"]].map(([pref, label]) => `<button type="button" data-theme-choice="${pref}" aria-pressed="${pref === "auto"}">${label}</button>`).join("")
}</span></div>`;
export const THEME_PICKER_SCRIPT = `(function(){var t=window.nahjTheme;if(!t)return;var bs=document.querySelectorAll("[data-theme-choice]");function sync(){var p=t.get();Array.prototype.forEach.call(bs,function(b){b.setAttribute("aria-pressed",String(b.getAttribute("data-theme-choice")===p))})}Array.prototype.forEach.call(bs,function(b){b.addEventListener("click",function(){t.set(b.getAttribute("data-theme-choice"))})});window.addEventListener("nahj:theme",sync);sync()})();`;

export function page(options: { title: string; description: string; path: string; body: string; style?: string; index?: boolean; head?: string }): string {
  // العنوان الافتراضي نفسه في sitemapBaseUrl (publicPages.ts): صورة المشاركة لا تظهر في واتساب بعنوان نسبي.
  const base = ((process.env.NAHJ_PUBLIC_URL || "").trim() || "https://nahj-os.web.app").replace(/\/+$/, "");
  const contact = contactEmail();
  return `<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="apple-itunes-app" content="app-id=6834584202">
<title>${escapeHtml(options.title)}</title>
<meta name="description" content="${escapeHtml(options.description)}">
<meta name="theme-color" content="${THEME_COLOR.marketing.light}" data-light="${THEME_COLOR.marketing.light}" data-dark="${THEME_COLOR.marketing.dark}">
<script>${THEME_BOOT_SCRIPT}</script>
<meta property="og:type" content="website">
<meta property="og:locale" content="ar_KW">
<meta property="og:title" content="${escapeHtml(options.title)}">
<meta property="og:description" content="${escapeHtml(options.description)}">
<meta property="og:image" content="${escapeHtml(base)}/og.png?v=2">
<meta name="twitter:card" content="summary_large_image">
${base ? `<link rel="canonical" href="${escapeHtml(base + options.path)}">` : ""}
${options.index === false ? `<meta name="robots" content="noindex">` : ""}
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/manifest.webmanifest">
${FONT_PRELOAD_LINK}
<style>${BASE_STYLE}${options.style || ""}</style>
<script>${IOS_SHELL_HEAD_SCRIPT}</script>
${options.head || ""}
<script>${DUO_DEBUG_LOADER}</script>
<script>${NATIVE_POLISH_INLINE}</script>
</head>
<body>
<header class="top"><div class="wrap">
  <a class="brand" href="/" aria-label="نهج — الصفحة الرئيسية">${MARK}<span>نهج</span></a>
  <nav aria-label="التنقّل الرئيسي">
    <a href="/#sectors">القطاعات</a>
    <a href="/#how">كيف يعمل</a>
    <a class="keep ios-hide" href="/pricing">الأسعار</a>
    <a class="keep" href="/app">دخول</a>
    <a class="cta" href="/#contact">اطلب عرضاً</a>
  </nav>
</div></header>
<main>${options.body}</main>
<footer><div class="wrap">
  <span>© ${new Date().getFullYear()} ${escapeHtml(legalName())}</span>
  <nav aria-label="روابط الموقع">
    <a class="ios-hide" href="/pricing">الأسعار</a>
    <a href="/terms">شروط الاستخدام</a>
    <a href="/privacy">سياسة الخصوصية</a>
    ${contact ? `<a href="mailto:${escapeHtml(contact)}">${escapeHtml(contact)}</a>` : ""}
  </nav>
  ${THEME_PICKER}
</div></footer>
<script>${IOS_SHELL_STRIP_SCRIPT}</script>
<script>${THEME_PICKER_SCRIPT}</script>
</body>
</html>`;
}

/* ------------------------------------------------------------ الهبوط */

/* أمثلة حزمة التعليم — مبذورةٌ في seedData لا في حزمة، فتُكتب هنا بالاسم. */
const EDUCATION_EXAMPLES = ["التسجيل والقبول", "الرسوم والاستثناءات", "حجز المقابلات"];

/* لون كل قطاع من رموز الصفحة نفسها (يتبدّل في الوضع الداكن تلقائياً). */
const SECTOR_ACCENT: Record<string, string> = {
  education: "var(--sky)", clinic: "var(--moss)", law: "var(--violet)", retail: "var(--coral)",
  logistics: "var(--amber)", realestate: "var(--sky)", general: "var(--muted)",
};
const accentOf = (code: string) => SECTOR_ACCENT[code] || "var(--moss)";

const ARROW = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M19 12H5"/><path d="m12 19-7-7 7-7"/></svg>`;
const icon = (paths: string) => `<span class="ico" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">${paths}</svg></span>`;
const TRUST_ICONS = {
  approve: icon('<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/><path d="m9 12 2 2 4-4"/>'),
  ledger: icon('<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z"/><path d="M14 2v5h6"/><path d="M8 13h8"/><path d="M8 17h5"/>'),
  arabic: icon('<path d="m5 8 6 6"/><path d="m4 14 6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="m22 22-5-10-5 10"/><path d="M14 18h6"/>'),
  data: icon('<path d="M12 15V3"/><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/>'),
};
const LOCK = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect width="18" height="11" x="3" y="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>`;

const LANDING_STYLE = `
  .hero { padding:64px 0 32px; display:grid; grid-template-columns:minmax(0,1.15fr) minmax(0,.85fr); gap:24px 40px; align-items:center; }
  /* مربّع الأقمار الدوّار تمتدّ زواياه خارج عمود الجوال أثناء الدوران فيتّسع عرض الصفحة: يُقصّ أفقياً على غلاف الرسم نفسه (لا على الصفحة). */
  .hero-visual { display:flex; justify-content:center; overflow-x:clip; }
  .pv { --pv-track:#ecebe4; --pv-tick:#b8bfb9; --pv-soft:#f5f4ee; --lime:#e8f05a; position:relative; margin:0; width:min(100%, 560px); padding:0 14px 150px; overflow:hidden; }
  .hero h1 .hl { color:var(--moss); }
  .pv-flag { position:absolute; top:0; inset-inline-start:14px; z-index:2; font-size:12.5px; font-weight:800; color:color-mix(in srgb, var(--amber) 58%, var(--shade)); background:var(--amber-soft); padding:4px 12px; border-radius:999px; }
  .pv-panel { margin-top:14px; padding-bottom:60px !important; background:var(--card); border-radius:32px; padding:26px 28px 24px; box-shadow:0 40px 80px -40px rgba(16,37,31,.35); border:1px solid var(--line); }
  .pv-head { display:flex; align-items:center; gap:12px; }
  .pv-head small { display:block; font-size:13px; color:var(--muted); line-height:1.4; } .pv-head b { font-size:21px; }
  .pv-live { margin-inline-start:auto; font-size:13px; font-weight:800; color:var(--moss-ink); background:var(--moss-soft); padding:5px 12px; border-radius:12px; }
  .pv-trust { position:relative; display:grid; place-items:center; margin-top:-4px; }
  .pv-gauge { width:min(240px, 62vw); height:auto; }
  .pv-val { position:absolute; inset:0; display:flex; flex-direction:column; align-items:center; justify-content:center; line-height:1.2; }
  .pv-val small { font-size:13px; color:var(--muted); } .pv-val b { font-size:68px; font-weight:700; line-height:1.05; font-variant-numeric:lining-nums; } .pv-val b span { font-size:24px; color:var(--muted); }
  .pv-val em { font-style:normal; font-size:13px; background:var(--ink); color:var(--lime); padding:4px 12px; border-radius:12px; font-weight:800; }
  .pv-lv { display:flex; gap:6px; } .pv-lv i { flex:1; height:8px; border-radius:4px; background:var(--pv-track); } .pv-lv .d { background:var(--moss); } .pv-lv .n { background:var(--lime); box-shadow:0 0 0 3px rgba(232,240,90,.35); }
  .pv-lvl { display:flex; justify-content:space-between; font-size:12px; color:var(--muted); margin-top:6px; }
  .pv-rows { margin-top:16px; display:grid; gap:10px; }
  .pv-row { display:flex; align-items:center; gap:12px; padding:11px 14px; border-radius:18px; background:var(--pv-soft); line-height:1.5; }
  .pv-row i { flex:none; width:38px; height:38px; border-radius:12px; background:var(--ink); color:var(--lime); display:grid; place-items:center; font-style:normal; }
  .pv-row b { font-size:15.5px; } .pv-row small { display:block; font-size:12px; color:var(--muted); }
  .pv-row em { margin-inline-start:auto; font-style:normal; font-size:13px; font-weight:800; color:var(--moss-ink); white-space:nowrap; }
  .pv-ap { position:absolute; bottom:28px; inset-inline-start:0; inset-inline-end:10%; background:#11221d; color:#fff; border-radius:26px; padding:18px 22px; box-shadow:0 30px 60px -20px rgba(16,37,31,.6); line-height:1.5; }
  .pv-ah { display:flex; align-items:center; gap:8px; font-size:13px; color:#e8f05a; font-weight:800; }
  .pv-dot { width:8px; height:8px; border-radius:50%; background:#e8f05a; box-shadow:0 0 0 4px rgba(232,240,90,.25); }
  .pv-ap > b { display:block; font-size:19px; margin-top:4px; } .pv-ap > small { font-size:13px; color:#9fb1aa; }
  .pv-ab { display:flex; gap:8px; margin-top:12px; } .pv-ab span { padding:8px 16px; border-radius:12px; font-weight:800; font-size:14px; }
  .pv-ab .y { background:#e8f05a; color:#11221d; } .pv-ab .n { background:rgba(255,255,255,.1); } .pv-ab .w { color:#9fb1aa; }
  .pv-cap { position:absolute; bottom:0; inset-inline:0; text-align:center; font-size:12.5px; color:var(--muted); }
  .hero-sec { margin-top:28px; padding-top:20px; border-top:1px solid var(--line); }
  .hero-sec small { font-size:13px; font-weight:800; color:var(--muted); }
  .hero-sec div { display:flex; flex-wrap:wrap; gap:8px; margin-top:10px; }
  .hero-sec a { display:inline-flex; align-items:center; gap:6px; min-height:40px; padding:0 14px; border-radius:14px; background:var(--card); color:var(--ink); text-decoration:none; font-size:14.5px; font-weight:700; box-shadow:0 4px 12px -8px rgba(0,0,0,.25); border:1px solid var(--line); }
  .hero-sec a span { color:var(--accent); display:inline-grid; } .hero-sec a svg { width:18px; height:18px; }
  .hero-sec a:focus-visible { outline:3px solid var(--moss); outline-offset:2px; }
  @media (max-width:560px) { .hero .actions .btn { flex:1 1 100%; } }
  /* iPhone Duo مفتوحاً عرضاً: البطل صفحتان متساويتان والحشوة متناظرة، فلا يعبر العنوانُ المفصل. */
  @media screen and (min-width:721px) and (max-width:1000px) and (min-height:520px) and (max-height:960px) and (orientation:landscape) {
    body main > .wrap:has(> .hero), body .wrap:has(> .hero) {
      padding-left:max(20px, calc(env(safe-area-inset-left, 0px) + 12px), calc(env(safe-area-inset-right, 0px) + 12px));
      padding-right:max(20px, calc(env(safe-area-inset-left, 0px) + 12px), calc(env(safe-area-inset-right, 0px) + 12px)); }
    /* لا فراغ فوق البطل: يبدأ تحت الترويسة، والمعاينة أقصر كي تظهر كاملةً قدر الإمكان. */
    .hero { grid-template-columns:repeat(2, minmax(0,1fr)); column-gap:48px; align-items:start; padding-block:16px 24px; }
    .hero h1 { margin-top:12px !important; font-size:36px !important; }
    .pv-gauge { width:180px; } .pv-val b { font-size:52px; } .pv-rows { margin-top:12px; gap:8px; }
  }
  @media (max-width:900px) { .hero { grid-template-columns:1fr; padding-top:40px; } .hero-visual { order:2; } }
  /* iPhone Duo نصف مفتوح كتاباً طولياً (640–720 × ≥760، انظر docs/IPHONE-DUO-FINAL-ACCEPTANCE.md): البطل صفحتان وكعبٌ 32px في المنتصف فلا يقطع المفصلَ نصٌّ. */
  @media screen and (min-width:640px) and (max-width:720px) and (min-height:760px) and (orientation:portrait) {
    body main > .wrap:has(> .hero), body .wrap:has(> .hero) {
      padding-left:max(24px, calc(env(safe-area-inset-left, 0px) + 8px)); padding-right:max(24px, calc(env(safe-area-inset-right, 0px) + 8px)); }
    .hero { padding-top:24px !important; }
    /* في العمود الضيق تأتي بطاقة «بانتظار موافقتك» بعد المعاينة لا فوقها. */
    .pv { padding-bottom:0 !important; } .pv-ap { position:static !important; margin-top:12px; } .pv-panel { padding-bottom:20px !important; } .pv-cap { position:static; margin-top:8px; }
    .hero { grid-template-columns:repeat(2, minmax(0,1fr)); column-gap:32px; align-items:start; }
    .hero-visual { order:0; }
    .hero h1 { font-size:28px; } .hero p.lead { font-size:16px; } .hero .actions .btn { flex:1 1 100%; padding-inline:12px; }
    .pv { padding-inline:0; } .pv-flag { inset-inline-start:0; } .pv-panel { padding:20px 16px 56px !important; } .pv-ap { inset-inline-end:0; padding:14px 16px; }
    .pv-row em { display:none; }
  }
  .hero .eyebrow { display:inline-block; font-size:14px; font-weight:800; color:var(--moss-ink); background:var(--moss-soft); padding:6px 12px; border-radius:999px; }
  @media (min-width:700px) and (max-height:700px) { .hero { padding-block:36px 16px; } .hero h1 { font-size:clamp(32px, 4.6vw, 46px) !important; margin:12px 0 10px !important; } }
  .contact textarea { resize:vertical; min-height:96px; }
  .hero h1 { font-size:clamp(32px, 4.4vw, 54px); line-height:1.25; margin:18px 0 16px; font-weight:900; letter-spacing:-.5px; max-width:900px; }
  .hero p.lead { font-size:clamp(18px, 2.4vw, 21px); color:var(--muted); max-width:720px; margin:0 0 28px; }
  .hero .actions { display:flex; flex-wrap:wrap; gap:12px; }
  .hero .note { margin-top:14px; font-size:14px; color:var(--muted); }
  section { padding:44px 0; }
  h2 { font-size:clamp(26px, 4vw, 36px); margin:0 0 10px; font-weight:900; }
  .sub { color:var(--muted); margin:0 0 28px; max-width:720px; }
  .sectors { display:grid; grid-template-columns:repeat(auto-fill, minmax(260px, 1fr)); gap:16px; }
  .sector { --accent:var(--moss); position:relative; display:flex; flex-direction:column; gap:10px; background:linear-gradient(to bottom, color-mix(in srgb, var(--accent) 9%, var(--card)), var(--card) 62%); border:1px solid var(--line); border-radius:var(--r); padding:22px; transition:transform .25s, box-shadow .25s, border-color .25s; }
  .sector:hover, .sector:focus-within { transform:translateY(-4px); box-shadow:var(--shadow); border-color:color-mix(in srgb, var(--accent) 55%, var(--line)); }
  .sector .head { display:flex; align-items:center; gap:12px; }
  .sector .logo { line-height:0; }
  .sector .sector-icon { display:grid; place-items:center; width:52px; height:52px; border-radius:16px; color:var(--accent); background:color-mix(in srgb, var(--accent) 14%, var(--card)); border:1px solid color-mix(in srgb, var(--accent) 22%, var(--line)); }
  .sector h3 { margin:0; font-size:20px; font-weight:900; }
  .sector .org { font-size:14px; color:var(--muted); }
  .sector p { margin:0; color:var(--muted); font-size:15.5px; }
  .sector ul { margin:0; padding:0; list-style:none; display:flex; flex-wrap:wrap; gap:6px; }
  .sector li { font-size:13.5px; font-weight:700; background:color-mix(in srgb, var(--accent) 12%, var(--card)); color:color-mix(in srgb, var(--accent) 55%, var(--shade)); padding:4px 10px; border-radius:999px; }
  .sector a.try { position:relative; z-index:2; align-self:flex-start; display:inline-flex; align-items:center; gap:8px; min-height:44px; padding:0 14px; border:1.5px solid color-mix(in srgb, var(--accent) 45%, var(--line)); border-radius:999px; font-weight:800; font-size:15px; color:color-mix(in srgb, var(--accent) 60%, var(--ink)); text-decoration:none; background:var(--card); }
  .sector a.try svg { width:18px; height:18px; }
  .sector a.try:hover { background:color-mix(in srgb, var(--accent) 10%, var(--card)); }
  .sector a.try:focus-visible { outline:3px solid var(--moss); outline-offset:2px; }
  .sector a.more { margin-top:auto; min-height:44px; padding-top:6px; display:inline-flex; align-items:center; gap:8px; font-weight:800; font-size:15.5px; color:var(--accent); text-decoration:none; }
  /* إجراءٌ واحد واضح لكل بطاقة: «شاهده الآن» زرٌّ ممتلئ بلون القطاع، وطلب العرض رابطٌ هادئ بجانبه. */
  .sector .acts { margin-top:auto; display:flex; align-items:center; justify-content:space-between; gap:12px; flex-wrap:wrap; padding-top:6px; }
  .sector:has(a.try) a.more { margin-top:0; font-size:14px; font-weight:700; color:var(--muted); text-decoration:underline; text-underline-offset:4px; text-decoration-color:color-mix(in srgb, var(--accent) 45%, transparent); }
  .sector .acts a.try { background:color-mix(in srgb, var(--accent) 72%, #000); color:#fff; border-color:transparent; box-shadow:0 8px 20px color-mix(in srgb, var(--accent) 28%, transparent); }
  .sector .acts a.try:hover { background:color-mix(in srgb, var(--accent) 62%, #000); }
  /* تنويع التركيب: القطاع الأول بطاقةٌ عريضة بأمثلة بجانب الوصف، والبقية أبسط بلا خلفية متدرّجة. */
  @media (min-width: 900px) {
    .sectors .sector:first-child { grid-column:span 2; display:grid; grid-template-columns:1.1fr .9fr; column-gap:24px; align-content:start; }
    .sectors .sector:first-child .head, .sectors .sector:first-child p { grid-column:1; }
    .sectors .sector:first-child ul { grid-column:2; grid-row:1 / span 2; align-self:center; flex-direction:column; align-items:flex-start; }
    .sectors .sector:first-child .acts { grid-column:1 / -1; }
  }
  .sectors .sector:nth-child(n+2) { background:var(--card); border-top:3px solid color-mix(in srgb, var(--accent) 60%, var(--line)); }
  .sector a.more svg { width:18px; height:18px; transition:transform .2s; }
  .sector:hover a.more svg { transform:translateX(-5px); }
  .sector a.more:focus-visible { outline:3px solid var(--moss); outline-offset:2px; border-radius:6px; }
  .steps { display:grid; grid-template-columns:repeat(auto-fit, minmax(230px, 1fr)); gap:16px; counter-reset:step; }
  .step { background:linear-gradient(180deg, color-mix(in srgb, var(--moss) 7%, var(--card)), var(--card) 55%); border:1px solid var(--line); border-radius:20px; padding:22px; box-shadow:0 12px 28px -22px var(--moss); }
  .step b { display:grid; place-items:center; width:40px; height:40px; border-radius:12px; background:linear-gradient(145deg, var(--ink), color-mix(in srgb, var(--moss) 55%, var(--ink))); color:var(--bg); font-size:22px; font-weight:900; font-variant-numeric:lining-nums; box-shadow:0 8px 18px -8px var(--moss); margin-bottom:12px; }
  .step h3 { margin:0 0 6px; font-size:19px; }
  .step p { margin:0; color:var(--muted); font-size:15.5px; }
  /* مسار الثقة: رمزٌ يصعد درجات الصلاحية ويقف عند بوابة موافقتك. الحالة الافتراضية مكتملة؛ السكربت وحده يبدأ الحركة. */
  .trail { position:relative; margin:6px 0 30px; padding:30px 8px 8px; }
  .trail-line { position:relative; height:44px; margin:0 22px; }
  .trail-line::before { content:""; position:absolute; inset-inline:0; top:20px; height:4px; border-radius:2px; background:var(--line); }
  .trail-fill { position:absolute; inset-inline-start:0; top:20px; height:4px; border-radius:2px; background:linear-gradient(to left, var(--moss), var(--amber)); width:100%; transition:width .9s cubic-bezier(.5,.1,.2,1); }
  .trail-node { position:absolute; top:10px; width:24px; height:24px; margin-inline-start:-12px; border-radius:50%; background:var(--card); border:3px solid var(--line); transition:border-color .5s, background .5s, transform .5s; }
  .trail-node.lit { border-color:var(--moss); background:var(--moss-soft); }
  .trail-node.now { transform:scale(1.25); background:var(--moss); border-color:var(--moss); }
  .trail-node span { position:absolute; top:34px; inset-inline-start:50%; transform:translateX(-50%); font-size:13px; font-weight:800; color:var(--muted); direction:ltr; }
  .trail-node.lit span { color:var(--ink); }
  .trail-node:nth-child(3) { inset-inline-start:0%; } .trail-node:nth-child(4) { inset-inline-start:16.666%; } .trail-node:nth-child(5) { inset-inline-start:33.333%; }
  .trail-node:nth-child(6) { inset-inline-start:50%; } .trail-node:nth-child(7) { inset-inline-start:66.666%; } .trail-node:nth-child(8) { inset-inline-start:83.333%; } .trail-node:nth-child(9) { inset-inline-start:100%; }
  .trail-gate { position:absolute; top:-26px; inset-inline-start:58.333%; margin-inline-start:-14px; width:28px; height:70px; opacity:1; transition:opacity .4s; }
  .trail-gate::before { content:""; position:absolute; inset-inline-start:12px; top:0; width:4px; height:100%; border-radius:2px; background:var(--amber); }
  .trail-gate::after { content:""; position:absolute; top:-6px; inset-inline-start:4px; width:20px; height:10px; border-radius:6px; background:var(--amber); }
  .trail.live .trail-gate { opacity:.28; }
  .trail.live .trail-gate.hold { opacity:1; animation:gatePulse 1.1s ease-in-out 1; }
  @keyframes gatePulse { 50% { transform:scale(1.12); } }
  .trail-say { margin:34px 0 0; min-height:3.4em; text-align:center; font-weight:800; font-size:clamp(18px, 2.6vw, 22px); transition:opacity .35s; }
  .trail-say.out { opacity:0; }
  .trail.reset .trail-fill, .trail.reset .trail-node { transition:none; }
  .step { transition:border-color .5s, transform .5s, box-shadow .5s; }
  .trail.live ~ .steps .step { opacity:.55; }
  .trail.live ~ .steps .step.on { opacity:1; border-color:var(--moss); transform:translateY(-4px); box-shadow:0 10px 24px -14px var(--moss); }
  .trail.live ~ .steps .step.on b { background:var(--moss); }
  @media (max-width:560px) { .trail-node span { font-size:12px; } .trail-line { margin:0 16px; } }
  @media (prefers-reduced-motion:reduce) { .trail *, .step { transition:none !important; animation:none !important; } }
  .levels { display:flex; flex-wrap:wrap; gap:8px; margin-top:18px; }
  .levels span { font-size:14px; padding:6px 12px; border-radius:10px; border:1px solid var(--line); background:var(--card); }
  .levels span b { color:var(--moss); margin-inline-end:6px; }
  .trust { display:grid; grid-template-columns:repeat(auto-fit, minmax(240px, 1fr)); gap:14px; }
  .trust > div { background:var(--card); border:1px solid var(--line); border-radius:var(--r); padding:20px; transition:transform .25s, box-shadow .25s; }
  .trust > div:hover { transform:translateY(-3px); box-shadow:var(--shadow); }
  .trust .ico { display:grid; place-items:center; width:46px; height:46px; border-radius:14px; background:var(--moss-soft); color:var(--moss); margin-bottom:12px; }
  .trust .ico svg { width:24px; height:24px; }
  .trust h3 { margin:0 0 4px; font-size:18px; }
  .trust p { margin:0; color:var(--muted); font-size:15.5px; }
  .honest h2 { font-size:clamp(22px, 3vw, 28px); }
  .faq details { background:var(--card); border:1px solid var(--line); border-radius:16px; margin-bottom:10px; transition:border-color .2s, box-shadow .2s; }
  .faq details[open] { border-color:color-mix(in srgb, var(--moss) 45%, var(--line)); box-shadow:var(--shadow); }
  .faq summary { position:relative; list-style:none; font-weight:800; cursor:pointer; font-size:17px; padding:16px 20px; padding-inline-end:58px; border-radius:16px; }
  .faq summary::-webkit-details-marker { display:none; }
  .faq summary::before, .faq summary::after { content:""; position:absolute; inset-inline-end:22px; top:50%; width:16px; height:2.5px; margin-top:-1.25px; border-radius:2px; background:var(--moss); transition:transform .3s; }
  .faq summary::after { transform:rotate(90deg); }
  .faq details[open] summary::after { transform:rotate(180deg); }
  .faq details[open] summary::before { transform:rotate(180deg); }
  .faq summary:focus-visible { outline:3px solid var(--moss); outline-offset:2px; }
  .faq p { margin:0; padding:0 20px 18px; color:var(--muted); animation:faqIn .3s ease; }
  @keyframes faqIn { from { opacity:0; transform:translateY(-6px); } }
  .contact { display:grid; grid-template-columns:1fr 1.2fr; gap:28px; align-items:start; background:var(--card); border:1px solid var(--line); border-radius:24px; padding:32px; margin-top:24px; box-shadow:var(--shadow); }
  .contact .direct { font-weight:700; }
  .contact .direct a { color:var(--moss); }
  .contact form { display:grid; gap:12px; }
  .contact label { display:grid; gap:6px; font-weight:700; font-size:15px; }
  .contact label small { color:var(--muted); font-weight:600; }
  .contact input, .contact select, .contact textarea { font:inherit; font-size:16px; font-weight:500; padding:12px 14px; border-radius:12px; border:1.5px solid var(--line); background:color-mix(in srgb, var(--bg) 70%, var(--card)); color:var(--ink); width:100%; transition:border-color .2s, box-shadow .2s, background .2s; }
  .contact input:hover, .contact select:hover, .contact textarea:hover { border-color:color-mix(in srgb, var(--moss) 45%, var(--line)); }
  .contact input:focus, .contact select:focus, .contact textarea:focus { outline:none; border-color:var(--moss); background:var(--card); box-shadow:0 0 0 4px color-mix(in srgb, var(--moss) 22%, transparent); }
  .contact input:focus-visible, .contact select:focus-visible, .contact textarea:focus-visible { outline:2px solid transparent; }
  .contact .trust-cue { display:flex; align-items:center; gap:8px; margin:0; font-size:14px; color:var(--muted); }
  .contact .trust-cue a { font-weight:700; color:var(--muted); display:inline-flex; align-items:center; min-height:44px; padding-inline:4px; }
  .contact .trust-cue svg { width:18px; height:18px; flex:none; color:var(--moss); }
  .contact .hp { position:absolute; inset-inline-start:-9999px; width:1px; height:1px; overflow:hidden; }
  .form-status { margin:0; min-height:1.6em; font-weight:700; }
  .form-status.ok { color:var(--moss); }
  .form-status.err { color:var(--err); }
  @media (max-width:820px) { .contact { grid-template-columns:1fr; padding:20px; } }
  .final { position:relative; overflow:hidden; text-align:center; background:var(--ink); color:var(--bg); border-radius:28px; padding:64px 24px; margin-top:24px; }
  .final::before { content:""; position:absolute; inset:-40% 20% auto; height:90%; border-radius:50%; background:radial-gradient(closest-side, color-mix(in srgb, var(--moss) 42%, transparent), transparent); pointer-events:none; }
  .final > * { position:relative; }
  .final h2 { color:var(--bg); font-size:clamp(28px, 4.4vw, 42px); }
  .final p { opacity:.82; margin:0 auto 28px; max-width:620px; }
  .final .btn { background:var(--bg); color:var(--ink); border-color:var(--bg); padding:18px 40px; font-size:19px; border-radius:16px; }
  .final .btn:hover { border-color:var(--bg); }
  /* ظهور الأقسام عند التمرير: يبدأ السكربت وحده؛ بلا سكربت أو مع تقليل الحركة تبقى كلها ظاهرة. */
  html.rv .rv-hide { opacity:0; transform:translateY(22px); }
  @media print { html.rv .rv-hide, html.rv .rv-in { opacity:1 !important; transform:none !important; transition:none !important; } }
  html.rv .rv-hide, html.rv .rv-in { transition:opacity .7s ease, transform .7s cubic-bezier(.2,.7,.2,1); }
  /* الليلي: المعاينة والخطوات والخاتمة كانت سطوحاً من --ink الداكن، فتصير جُزراً بيضاء لو تبعت الرموز. لكلٍّ سطحه الليلي. */
  :root[data-theme="dark"] .pv { --pv-track:#2a3c35; --pv-tick:#55685f; --pv-soft:#1a2c26; }
  :root[data-theme="dark"] .pv-panel { box-shadow:0 40px 80px -40px rgba(0,0,0,.9); }
  :root[data-theme="dark"] .pv-val em, :root[data-theme="dark"] .pv-row i { background:#0a1310; box-shadow:inset 0 0 0 1px rgba(232,240,90,.18); }
  :root[data-theme="dark"] .pv-ap { background:#1c3a30; box-shadow:0 30px 60px -20px rgba(0,0,0,.85), inset 0 0 0 1px rgba(255,255,255,.07); }
  :root[data-theme="dark"] .pv-ap > small, :root[data-theme="dark"] .pv-ab .w { color:#b3c6be; }
  :root[data-theme="dark"] .step { box-shadow:0 12px 28px -22px #000; }
  :root[data-theme="dark"] .step b { background:linear-gradient(145deg, #2f7d65, #1d5745); color:#fff; box-shadow:0 8px 18px -8px rgba(0,0,0,.8); }
  :root[data-theme="dark"] .trail.live ~ .steps .step.on b { background:var(--moss); color:#08130f; }
  :root[data-theme="dark"] .sector .acts a.try { background:color-mix(in srgb, var(--accent) 24%, var(--card)); color:color-mix(in srgb, var(--accent) 35%, #fff); border-color:color-mix(in srgb, var(--accent) 50%, transparent); box-shadow:none; }
  :root[data-theme="dark"] .sector .acts a.try:hover { background:color-mix(in srgb, var(--accent) 34%, var(--card)); }
  :root[data-theme="dark"] .final { background:radial-gradient(120% 140% at 50% -20%, #1f4a3b, #12271f 60%, #0f1f19); color:var(--ink); box-shadow:inset 0 0 0 1px var(--line); }
  :root[data-theme="dark"] .contact input, :root[data-theme="dark"] .contact select, :root[data-theme="dark"] .contact textarea { border-color:#3d544a; background:#0f1b17; }
  :root[data-theme="dark"] .final h2 { color:var(--ink); }
  :root[data-theme="dark"] .final .btn { background:var(--moss); color:#06120d; border-color:var(--moss); }
`;

export function renderLandingPage(): string {
  const sectors = listSectors();
  const plans = publicPlans();
  const priced = plans.filter(plan => plan.monthly !== CUSTOM_PRICE);
  const from = priced[0]?.monthly;

  const contact = contactEmail();
  const whatsapp = contactWhatsapp();
  const contactLinks = contact || whatsapp
    ? `<p class="direct">أو تواصل مباشرة: ${[
        whatsapp ? `<a href="https://wa.me/${whatsapp}" rel="noopener">واتساب</a>` : "",
        contact ? `<a href="mailto:${escapeHtml(contact)}">${escapeHtml(contact)}</a>` : "",
      ].filter(Boolean).join(" · ")}</p>`
    : "";
  const sectorOptions = sectors.map(sector => `<option value="${escapeHtml(sector.code)}">${escapeHtml(sector.nameAr)}</option>`).join("");

  /* رابط /try يُعرض فقط ما دام العرض التجريبي مفعّلاً (نفس شرط مسار /try في server.ts). */
  const tryEnabled = process.env.NAHJ_DEMO_ENABLED !== "false";
  const sectorCards = sectors.map(sector => {
    const examples = sector.code === EDUCATION_CODE
      ? EDUCATION_EXAMPLES
      : (getSectorPack(sector.code)?.skills || []).slice(0, 3).map(skill => skill.name);
    return `
    <article class="sector" style="--accent:${accentOf(sector.code)}">
      <div class="head"><span class="logo" aria-hidden="true"><span class="sector-icon">${sectorGlyph(sector.code)}</span></span>
        <div><h3>${escapeHtml(sector.nameAr)}</h3><div class="org">مثال: ${escapeHtml(sector.organizationName)}</div></div></div>
      <p>${escapeHtml(sector.descriptionAr)}</p>
      <ul aria-label="أمثلة على ما يتولّاه">${examples.map(example => `<li>${escapeHtml(example)}</li>`).join("")}</ul>
      <div class="acts">
      ${tryEnabled ? `<a class="try" href="/try/${encodeURIComponent(sector.code)}" aria-label="شاهد تجربة قطاع ${escapeHtml(sector.nameAr)} الآن">شاهده الآن ${ARROW}</a>` : ""}
      <a class="more" href="?sector=${encodeURIComponent(sector.code)}#contact" data-sector="${escapeHtml(sector.code)}" aria-label="اطلب عرضاً لقطاع ${escapeHtml(sector.nameAr)}">اطلب عرضاً ${tryEnabled ? "" : ARROW}</a>
      </div>
    </article>`;
  }).join("");

  const heroChips = sectors.slice(0, 6).map(sector =>
    `<a href="#sectors" style="--accent:${accentOf(sector.code)}"><span aria-hidden="true">${sectorGlyph(sector.code)}</span>${escapeHtml(sector.nameAr)}</a>`).join("");

  const body = `
<div class="wrap">
  <section class="hero">
    <div class="hero-copy">
    <span class="eyebrow">لكل مؤسسة — عيادة، مكتب، متجر، شركة، مدرسة</span>
    <h1>موظفوك يعرفون كيف يُنجَز العمل.<br><span class="hl">نهج يتعلّمه منهم،</span> ثم يُنجزه معهم.</h1>
    <p class="lead">نهج نظامٌ عربيّ يراقب كيف يعمل فريقك، ويحوّل خبرته إلى إجراءاتٍ مكتوبة، ثم يتدرّب عليها حتى يُثبت أنه يُتقنها — ولا ينفّذ إلا ما أذنتَ له به، ويطلب موافقتك في كل قرارٍ حسّاس.</p>
    <div class="actions">
      <a class="btn primary" href="#contact">اطلب عرضاً توضيحياً</a>
      <a class="btn ios-hide" href="/pricing">الباقات والأسعار</a>
    </div>
    <div class="note">نعرضه عليك على مثالٍ من قطاعك، ثم نُعِدّ مؤسستك ونبدأ${from ? `<span class="ios-hide"> · الباقات تبدأ من ${escapeHtml(from)} شهرياً</span>` : ""}<span class="ios-only"> · تُرتَّب الباقات مع مؤسستك.</span></div>
    <div class="hero-sec"><small>مبنيّ لقطاعك</small><div>${heroChips}</div></div>
    </div>
    <div class="hero-visual">
      <figure class="pv" aria-label="معاينة توضيحية لواجهة نهج — مثال، لا بيانات حقيقية">
        <span class="pv-flag">معاينة توضيحية · مثال</span>
        <div class="pv-panel">
          <div class="pv-head"><div><small>مثال توضيحي</small><b>عيادة الشفاء</b></div><span class="pv-live">معاينة</span></div>
          <div class="pv-trust" aria-hidden="true"><svg class="pv-gauge" viewBox="0 0 270 270" aria-hidden="true" focusable="false"><defs><linearGradient id="pvg" x1="0" x2="1"><stop offset="0" stop-color="var(--moss)" stop-opacity=".25"/><stop offset="1" stop-color="var(--moss)"/></linearGradient></defs><path d="M66.3 203.7A97.2 97.2 0 1 1 203.7 203.7" fill="none" stroke="var(--pv-track)" stroke-width="6" stroke-linecap="round"/><path d="M66.3 203.7A97.2 97.2 0 0 1 203.7 66.3" fill="none" stroke="url(#pvg)" stroke-width="6" stroke-linecap="round"/><g stroke="var(--pv-tick)"><line x1="54.8" y1="215.2" x2="48.1" y2="221.9" stroke-width="1.6" opacity="0.9"/><line x1="45.9" y1="205.2" x2="41.7" y2="208.5" stroke-width="0.8" opacity="0.55"/><line x1="38.3" y1="194.3" x2="33.7" y2="197.1" stroke-width="0.8" opacity="0.55"/><line x1="32.0" y1="182.5" x2="27.1" y2="184.7" stroke-width="0.8" opacity="0.55"/><line x1="27.2" y1="170.0" x2="22.0" y2="171.7" stroke-width="0.8" opacity="0.55"/><line x1="23.8" y1="157.1" x2="18.5" y2="158.2" stroke-width="0.8" opacity="0.55"/><line x1="21.9" y1="143.9" x2="16.6" y2="144.3" stroke-width="0.8" opacity="0.55"/><line x1="21.7" y1="130.5" x2="16.3" y2="130.3" stroke-width="0.8" opacity="0.55"/><line x1="23.0" y1="117.3" x2="17.7" y2="116.4" stroke-width="0.8" opacity="0.55"/><line x1="25.9" y1="104.2" x2="20.7" y2="102.8" stroke-width="0.8" opacity="0.55"/><line x1="30.2" y1="91.6" x2="21.5" y2="88.0" stroke-width="1.6" opacity="0.9"/><line x1="36.1" y1="79.6" x2="31.3" y2="77.0" stroke-width="0.8" opacity="0.55"/><line x1="43.3" y1="68.3" x2="38.9" y2="65.2" stroke-width="0.8" opacity="0.55"/><line x1="51.7" y1="58.0" x2="47.8" y2="54.4" stroke-width="0.8" opacity="0.55"/><line x1="61.4" y1="48.8" x2="57.8" y2="44.7" stroke-width="0.8" opacity="0.55"/><line x1="72.0" y1="40.7" x2="69.0" y2="36.2" stroke-width="0.8" opacity="0.55"/><line x1="83.5" y1="34.0" x2="81.1" y2="29.1" stroke-width="0.8" opacity="0.55"/><line x1="95.8" y1="28.6" x2="93.9" y2="23.5" stroke-width="0.8" opacity="0.55"/><line x1="108.5" y1="24.7" x2="107.3" y2="19.5" stroke-width="0.8" opacity="0.55"/><line x1="121.7" y1="22.4" x2="121.0" y2="17.0" stroke-width="0.8" opacity="0.55"/><line x1="135.0" y1="21.6" x2="135.0" y2="12.2" stroke-width="1.6" opacity="0.9"/><line x1="148.3" y1="22.4" x2="149.0" y2="17.0" stroke-width="0.8" opacity="0.55"/><line x1="161.5" y1="24.7" x2="162.7" y2="19.5" stroke-width="0.8" opacity="0.55"/><line x1="174.2" y1="28.6" x2="176.1" y2="23.5" stroke-width="0.8" opacity="0.55"/><line x1="186.5" y1="34.0" x2="188.9" y2="29.1" stroke-width="0.8" opacity="0.55"/><line x1="198.0" y1="40.7" x2="201.0" y2="36.2" stroke-width="0.8" opacity="0.55"/><line x1="208.6" y1="48.8" x2="212.2" y2="44.7" stroke-width="0.8" opacity="0.55"/><line x1="218.3" y1="58.0" x2="222.2" y2="54.4" stroke-width="0.8" opacity="0.55"/><line x1="226.7" y1="68.3" x2="231.1" y2="65.2" stroke-width="0.8" opacity="0.55"/><line x1="233.9" y1="79.6" x2="238.7" y2="77.0" stroke-width="0.8" opacity="0.55"/><line x1="239.8" y1="91.6" x2="248.5" y2="88.0" stroke-width="1.6" opacity="0.9"/><line x1="244.1" y1="104.2" x2="249.3" y2="102.8" stroke-width="0.8" opacity="0.55"/><line x1="247.0" y1="117.3" x2="252.3" y2="116.4" stroke-width="0.8" opacity="0.55"/><line x1="248.3" y1="130.5" x2="253.7" y2="130.3" stroke-width="0.8" opacity="0.55"/><line x1="248.1" y1="143.9" x2="253.4" y2="144.3" stroke-width="0.8" opacity="0.55"/><line x1="246.2" y1="157.1" x2="251.5" y2="158.2" stroke-width="0.8" opacity="0.55"/><line x1="242.8" y1="170.0" x2="248.0" y2="171.7" stroke-width="0.8" opacity="0.55"/><line x1="238.0" y1="182.5" x2="242.9" y2="184.7" stroke-width="0.8" opacity="0.55"/><line x1="231.7" y1="194.3" x2="236.3" y2="197.1" stroke-width="0.8" opacity="0.55"/><line x1="224.1" y1="205.2" x2="228.3" y2="208.5" stroke-width="0.8" opacity="0.55"/><line x1="215.2" y1="215.2" x2="221.9" y2="221.9" stroke-width="1.6" opacity="0.9"/></g><circle cx="203.7" cy="66.3" r="12.2" fill="var(--moss)" opacity=".18"/><circle cx="203.7" cy="66.3" r="5.4" fill="var(--moss)"/></svg><div class="pv-val"><small>مستوى الثقة</small><b>4<span>/6</span></b><em>يُنجز بموافقتك</em></div></div>
          <div class="pv-lv" aria-hidden="true"><i class="d"></i><i class="d"></i><i class="d"></i><i class="d"></i><i class="n"></i><i></i><i></i></div>
          <div class="pv-lvl" aria-hidden="true"><span>يراقب</span><span>يقترح</span><span>يُنجز وحده</span></div>
          <div class="pv-rows">
            <div class="pv-row"><i aria-hidden="true">✎</i><div><b>تعلّم «حجز موعد»</b><small>من موظفة الاستقبال · الأحد</small></div><em>41 مرة</em></div>
            <div class="pv-row"><i aria-hidden="true">✓</i><div><b>أتقن «مطالبة تأمين»</b><small>بلا أخطاء في 12 محاولة</small></div><em>ارتقى</em></div>
          </div>
        </div>
        <div class="pv-ap">
          <div class="pv-ah"><span class="pv-dot" aria-hidden="true"></span>بانتظار موافقتك</div>
          <b>استرجاع مبلغ لمريض</b><small>قرار حسّاس · السياسة تتطلب إذنك</small>
          <div class="pv-ab" aria-hidden="true"><span class="y">وافق</span><span class="n">ارفض</span><span class="w">لماذا؟</span></div>
        </div>
        <figcaption class="pv-cap">مثال توضيحي للواجهة — الأزرار هنا للعرض فقط.</figcaption>
      </figure>
    </div>
  </section>

  <section id="sectors" aria-labelledby="sectors-title">
    <h2 id="sectors-title">مبنيّ لقطاعك — لا لقطاعٍ واحد</h2>
    <p class="sub">كل قطاع يبدأ بقوالب مهاراته وسياساته ومن يعتمد قراراته، تُراجعها مؤسستك وتعدّلها وتعلّم نهج ما ينقصها. وإن لم يكن قطاعك هنا فنهج يتعلّم عملك من موظفيك مباشرة.</p>
    <div class="sectors">${sectorCards}</div>
  </section>

  <section id="how" aria-labelledby="how-title">
    <h2 id="how-title">كيف يعمل — في أربع خطوات</h2>
    <p class="sub">لا يُمنح نهج الثقة؛ يكسبها خطوةً بخطوة، وتبقى أنت صاحب القرار في كل مرحلة.</p>
    <figure class="trail" id="trail" aria-label="نهج يصعد درجات الصلاحية من المستوى 0 إلى 6، ويقف عند بوابة موافقتك قبل القرارات الحسّاسة">
      <div class="trail-line" aria-hidden="true">
        <div class="trail-fill"></div>
        <i class="trail-gate"></i>
        <i class="trail-node lit"><span>0</span></i><i class="trail-node lit"><span>1</span></i><i class="trail-node lit"><span>2</span></i><i class="trail-node lit"><span>3</span></i><i class="trail-node lit"><span>4</span></i><i class="trail-node lit"><span>5</span></i><i class="trail-node lit"><span>6</span></i>
      </div>
      <figcaption class="trail-say" aria-live="off">يكسب الثقة درجةً درجة، وتبقى البوابة بيدك.</figcaption>
    </figure>
    <div class="steps">
      <div class="step"><b>1</b><h3>يتعلّم</h3><p>موظفك يُريه كيف يُنجز مهمةً مرة واحدة، ونهج يكتبها إجراءً واضحاً ويسأل عمّا لم يفهمه.</p></div>
      <div class="step"><b>2</b><h3>يتدرّب</h3><p>يُختبر على حالاتٍ مكتوبة، ثم يعمل «في الظل» بجوار الموظف: يقترح ولا ينفّذ، ويُقارَن قراره بقرار الإنسان.</p></div>
      <div class="step"><b>3</b><h3>يُؤذَن له</h3><p>حين تثبت دقّته ترفع صلاحيته درجة. والقرارات الحسّاسة — المبالغ، والاستثناءات — تبقى بموافقتك دائماً.</p></div>
      <div class="step"><b>4</b><h3>يعمل ويُسجِّل</h3><p>كل ما يفعله يُكتب في سجلٍّ لا يُعدَّل: من فعل، ولماذا، وبأي سياسة. وزرّ إيقافٍ واحد يوقفه فوراً.</p></div>
    </div>
    <div class="levels" aria-label="درجات الصلاحية">
      <span><b>مستوى 0–1</b>يراقب ويقترح</span>
      <span><b>مستوى 2–3</b>يُنجز بموافقتك</span>
      <span><b>مستوى 4–5</b>يُنجز وحده ضمن حدود</span>
      <span><b>مستوى 6</b>تشغيل كامل لما أثبت إتقانه</span>
    </div>
  </section>

  <section aria-labelledby="trust-title">
    <h2 id="trust-title">لماذا تثق به</h2>
    <div class="trust">
      <div>${TRUST_ICONS.approve}<h3>أنت من يعتمد</h3><p>كل قرارٍ حسّاس يصل إلى الشخص الذي تحدّده لائحتك، ولا يُنفَّذ قبل موافقته.</p></div>
      <div>${TRUST_ICONS.ledger}<h3>سجلٌّ لا يُعدَّل</h3><p>كل إجراء له أثرٌ مكتوب يُراجَع في أي وقت — للتدقيق والالتزام.</p></div>
      <div>${TRUST_ICONS.arabic}<h3>عربيّ أولاً</h3><p>مبنيّ للعربية ولهجات المنطقة من أول يوم، لا مترجماً عن منتجٍ أجنبي.</p></div>
      <div>${TRUST_ICONS.data}<h3>بياناتك لك</h3><p>تصدّر كل بياناتك متى شئت، ونسخٌ احتياطية دورية.</p></div>
    </div>
  </section>

  <section aria-labelledby="honest-title">
    <div class="honest">
      <h2 id="honest-title">ما هو جاهز اليوم، وما ليس بعد</h2>
      <ul>
        <li><strong class="chip">جاهز:</strong><span> التعلّم من العمل، والتدرّب والظل، والموافقات ودرجات الصلاحية، وسجلّ التدقيق، ولوحة الأثر، والاشتراك والفوترة، والتصدير.</span></li>
        <li><strong class="chip sim">محاكاة معلنة:</strong><span>الربط بأنظمتكم القائمة (أنظمة المواعيد، والطلبات، والملفات) يظهر في المنتج بوسم «محاكاة». أول ربطٍ حقيقي يُبنى مع أول عميلٍ في قطاعه وبقراره.</span></li>
        <li><strong class="chip soon">قريباً:</strong><span> قناة واتساب الحقيقية، والدخول الموحّد، والواجهة البرمجية.</span></li>
      </ul>
    </div>
  </section>

  <section class="faq" aria-labelledby="faq-title">
    <h2 id="faq-title">أسئلة شائعة</h2>
    <details><summary>هل يناسب مؤسستي إن لم تكن مدرسة؟</summary><p>نعم. نهج عامّ في قلبه: يتعلّم أيّ عملٍ متكرّر له خطوات وقرارات. والقطاعات أعلاه نقاط بداية جاهزة، ويمكن أن يتعلّم نهج عمل أي قطاعٍ آخر من موظفيه مباشرة.</p></details>
    <details><summary>هل يحتاج فريقي إلى خبرة تقنية؟</summary><p>لا. من يعرف كيف يُنجز عمله يستطيع أن يعلّمه لنهج بكلامه، والشاشات بالعربية وواضحة.</p></details>
    <details><summary>هل سيستبدل موظفيّ؟</summary><p>لا. يتولّى المتكرّر ويترك للموظف ما يحتاج حكماً بشرياً، ولا يتّخذ قراراً حسّاساً بلا موافقة إنسان.</p></details>
    <details><summary>ماذا لو أخطأ؟</summary><p>لا يعمل وحده إلا فيما أثبت دقّته فيه بالاختبار والظل، ويمكن إيقافه فوراً بزرّ واحد، وكل ما فعله مسجَّل.</p></details>
    <details><summary>كيف نبدأ؟</summary><p>اطلب عرضاً من النموذج أدناه، فنعرض عليك نهج على مثالٍ من قطاعك. ثم نُنشئ حساب مؤسستك، وتكتب اسمها وتختار قطاعها، فتبدأ بقوالب القطاع وتعلّم نهج عملكم خطوةً بخطوة.</p></details>
    <details><summary>هل تبقى بياناتنا لنا؟</summary><p>نعم. تصدّر كل بيانات مؤسستك متى شئت، ولا تُستعمل لغير تشغيل خدمتكم.</p></details>
  </section>

  <section id="contact" class="contact" aria-labelledby="contact-title">
    <div>
      <h2 id="contact-title">اطلب عرضاً توضيحياً</h2>
      <p class="sub">اترك بياناتك ونتواصل معك لنعرض نهج على مثالٍ من قطاعك.</p>
      ${contactLinks}
    </div>
    <form id="lead-form" novalidate>
      <label>الاسم<input name="name" autocomplete="name" required maxlength="120"></label>
      <label>اسم المؤسسة<input name="organization" autocomplete="organization" required maxlength="160"></label>
      <label>القطاع<select name="sector">${sectorOptions}<option value="other">قطاع آخر</option></select></label>
      <label>البريد أو رقم الهاتف<input name="contact" required maxlength="160" inputmode="email" dir="ltr"></label>
      <label>ما الذي تريد أن يتولّاه نهج؟ <small>(اختياري)</small><textarea name="message" rows="3" maxlength="1000"></textarea></label>
      <label class="hp" aria-hidden="true">الموقع<input name="website" tabindex="-1" autocomplete="off"></label>
      <button class="btn primary" type="submit">أرسل الطلب</button>
      <p class="trust-cue">${LOCK}<a href="/privacy">سياسة الخصوصية</a></p>
      <p class="form-status" role="status" aria-live="polite"></p>
    </form>
  </section>

  <section class="final">
    <h2>شاهده يعمل على قطاعك</h2>
    <p>عرضٌ قصير على مثالٍ من قطاعك: كيف يتعلّم، وكيف يطلب موافقتك، وكيف يسجّل كل شيء.</p>
    <a class="btn" href="#contact">اطلب عرضاً</a>
  </section>
</div>
<script>
  (function () {
    var trail = document.getElementById("trail");
    if (!trail || !window.IntersectionObserver) return;
    if (window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    var nodes = trail.querySelectorAll(".trail-node"), fill = trail.querySelector(".trail-fill"), gate = trail.querySelector(".trail-gate");
    var say = trail.querySelector(".trail-say"), cards = document.querySelectorAll("#how .step");
    /* كل مرحلة: أعلى درجة وصل إليها، وهل البوابة مغلقة، وما يُقال بكلامٍ بسيط. */
    var stages = [
      { at: 1, hold: false, text: "يبدأ بالمراقبة فقط. لا ينفّذ شيئاً." },
      { at: 2, hold: false, text: "يتدرّب بجانب موظفك، ويقارن قراره بقراره." },
      { at: 3, hold: true,  text: "قبل أي قرارٍ حسّاس، ينتظر موافقتك." },
      { at: 6, hold: false, text: "يعمل ضمن حدوده، ويسجّل كل شيء. وزرّ واحد يوقفه." }
    ];
    var rest = say.textContent;
    /* يُعرض مرة واحدة ثم يستقر على الحالة الكاملة (كل الدرجات مضاءة والبوابة قائمة): لا حلقة لا نهائية. */
    function show(k) {
      var st = stages[k];
      /* أول مرحلة تبدأ من الصفر فوراً: لا تراجعٌ متحرك من L6 إلى L1. */
      if (k === 0) { trail.classList.add("reset"); fill.style.width = "0%"; nodes.forEach(function (n) { n.classList.remove("lit", "now"); }); void trail.offsetWidth; trail.classList.remove("reset"); }
      trail.classList.add("live");
      nodes.forEach(function (n, j) { n.classList.toggle("lit", j <= st.at); n.classList.toggle("now", j === st.at); });
      fill.style.width = (st.at / 6 * 100) + "%";
      gate.classList.toggle("hold", st.hold);
      cards.forEach(function (c, j) { c.classList.toggle("on", j === k); });
      say.classList.add("out");
      setTimeout(function () { say.textContent = st.text; say.classList.remove("out"); }, 250);
    }
    function settle() {
      nodes.forEach(function (n) { n.classList.add("lit"); n.classList.remove("now"); });
      fill.style.width = "100%";
      gate.classList.remove("hold");
      cards.forEach(function (c) { c.classList.remove("on"); });
      trail.classList.remove("live");
      say.classList.add("out");
      setTimeout(function () { say.textContent = rest; say.classList.remove("out"); }, 250);
    }
    function play(k) { if (k >= stages.length) { settle(); return; } show(k); setTimeout(function () { play(k + 1); }, k === stages.length - 1 ? 1200 : 1100); }
    var need = Math.max(.05, Math.min(.4, .9 * window.innerHeight / (trail.getBoundingClientRect().height || 1)));
    var io = new IntersectionObserver(function (entries) {
      if (!entries[0].isIntersecting || entries[0].intersectionRatio < need - .01) return;
      io.disconnect();
      play(0);
    }, { threshold: need });
    io.observe(trail);
  })();
</script>
<script>
  (function () {
    /* ظهور الأقسام عند التمرير. الإخفاء لا يُطبَّق إلا بعد التأكد من وجود المراقب؛ وبلا سكربت أو مع «تقليل الحركة» أو الطباعة تبقى الأقسام ظاهرة. */
    if (!("IntersectionObserver" in window)) return;
    if (window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    var list = Array.prototype.slice.call(document.querySelectorAll("main section:not(.hero)"));
    var below = list.filter(function (el) { return el.getBoundingClientRect().top > window.innerHeight * 0.9; });
    if (!below.length) return;
    var fired = false;
    function revealAll() { below.forEach(function (el) { el.classList.remove("rv-hide"); el.classList.add("rv-in"); }); }
    var io;
    try {
      io = new IntersectionObserver(function (entries) {
        fired = true;
        entries.forEach(function (entry) {
          if (!entry.isIntersecting) return;
          entry.target.classList.remove("rv-hide"); entry.target.classList.add("rv-in"); io.unobserve(entry.target);
        });
      }, { threshold: .08 });
    } catch (e) { return; }
    document.documentElement.classList.add("rv");
    below.forEach(function (el) { el.classList.add("rv-hide"); io.observe(el); });
    /* احتياط: إن لم يُطلق المراقب ردّه قط فلا قسمَ يبقى مخفياً. */
    setTimeout(function () { if (!fired) revealAll(); }, 2000);
    window.addEventListener("beforeprint", revealAll);
  })();
</script>
<script>
  (function () {
    var form = document.getElementById("lead-form");
    if (!form) return;
    /* القطاع من البطاقة التي ضُغطت — يوفّر على الزائر اختياره مرة ثانية. */
    var preset = new URLSearchParams(location.search).get("sector");
    if (preset && form.sector.querySelector('option[value="' + preset.replace(/[^a-z]/g, "") + '"]')) form.sector.value = preset;
    document.querySelectorAll("[data-sector]").forEach(function (link) {
      link.addEventListener("click", function () { form.sector.value = link.getAttribute("data-sector"); });
    });
    var status = form.querySelector(".form-status");
    form.addEventListener("submit", function (event) {
      event.preventDefault();
      var button = form.querySelector("button");
      var data = {};
      new FormData(form).forEach(function (value, key) { data[key] = value; });
      button.disabled = true;
      status.textContent = "جارٍ الإرسال...";
      fetch("/api/public/leads", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(data) })
        .then(function (res) { return res.json().then(function (body) { return { ok: res.ok, body: body }; }); })
        .then(function (result) {
          if (result.ok) { form.reset(); status.textContent = "وصلنا طلبك، وسنتواصل معك قريباً. شكراً لك."; status.className = "form-status ok"; }
          else { status.textContent = (result.body && result.body.error) || "تعذّر الإرسال. حاول مجدداً."; status.className = "form-status err"; }
        })
        .catch(function () { status.textContent = "تعذّر الاتصال. حاول مجدداً."; status.className = "form-status err"; })
        .then(function () { button.disabled = false; });
    });
  })();
</script>`;

  return page({
    title: "نهج — عقلٌ تشغيليّ يتعلّم من فريقك، لكل قطاع",
    description: "نهج يتعلّم كيف يعمل فريقك، ويتدرّب حتى يُثبت إتقانه، ولا ينفّذ إلا بإذنك — للعيادات والمكاتب والمتاجر وشركات الشحن والعقار والمدارس.",
    path: "/",
    head: `<script>${IOS_APP_DEMO_HANDOFF_SCRIPT}</script>`,
    body,
    style: LANDING_STYLE,
  });
}

/* ------------------------------------------------- الشروط والخصوصية */

const DOC_STYLE = `
  .doc-layout { max-width:1040px; margin:0 auto; padding:48px 20px 0; display:grid; grid-template-columns:230px minmax(0,1fr); gap:0 44px; align-items:start; }
  .toc { grid-column:1; grid-row:1 / span 2; position:sticky; top:90px; background:var(--card); border:1px solid var(--line); border-radius:var(--r); padding:16px 12px; }
  .doc-head { grid-column:2; grid-row:1; max-width:780px; min-width:0; }
  .doc-layout > article.doc { grid-column:2; grid-row:2; }
  .toc b { display:block; font-size:14px; color:var(--muted); padding:0 10px 8px; }
  .toc ol { list-style:none; margin:0; padding:0; display:grid; gap:2px; }
  .toc a { display:flex; align-items:center; min-height:44px; text-decoration:none; font-weight:700; font-size:15px; line-height:1.5; padding:7px 10px; border-radius:10px; color:var(--ink); }
  .toc a:hover { background:var(--moss-soft); color:var(--moss); }
  .toc a:focus-visible { outline:3px solid var(--moss); outline-offset:1px; }
  article.doc { max-width:780px; min-width:0; }
  .doc-head h1, article.doc h1 { font-size:clamp(28px, 4vw, 38px); margin:0 0 6px; line-height:1.3; }
  .doc-head .updated, article.doc .updated { color:var(--muted); font-size:14px; margin:0 0 28px; }
  article.doc h2 { font-size:22px; margin:34px 0 8px; padding-top:6px; }
  article.doc p, article.doc li { color:var(--ink); }
  article.doc a { color:var(--moss-ink); font-weight:700; }
  article.doc ul { padding-inline-start:22px; }
  article.doc .box { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:16px 20px; margin:18px 0; }
  /* iPhone Duo مفتوحاً عرضاً (كتاب 951–1000): النص كان عموداً واحداً يعبر المفصل. صفحتان متساويتان: العنوان والفهرس
     على اليمنى، والنص على اليسرى، والحشوة متناظرة (بقدر عمود الساعة في التطبيق) فيقع الفاصل على المفصل. */
  @media screen and (min-width:721px) and (max-width:1000px) and (min-height:520px) and (max-height:960px) and (orientation:landscape) {
    body .doc-layout { max-width:none; grid-template-columns:repeat(2, minmax(0,1fr)); grid-template-rows:auto 1fr; gap:0 48px;
      padding-left:max(20px, calc(env(safe-area-inset-left, 0px) + 12px), calc(env(safe-area-inset-right, 0px) + 12px));
      padding-right:max(20px, calc(env(safe-area-inset-left, 0px) + 12px), calc(env(safe-area-inset-right, 0px) + 12px)); }
    .doc-head { grid-column:1; grid-row:1; }
    .toc { grid-column:1; grid-row:2; position:sticky; top:90px; }
    .doc-layout > article.doc { grid-column:2; grid-row:1 / span 2; max-width:none; }
  }
  /* الهاتف واللوحي: العنوان أولاً ثم الفهرس ثم النص — كان الفهرس الطويل يسبق عنوان الصفحة فلا يُعرف أين أنت. */
  @media (max-width:900px) { .doc-layout { grid-template-columns:1fr; gap:0; padding-top:32px; } .doc-head, .toc, .doc-layout > article.doc { grid-column:1; grid-row:auto; } .doc-head .updated { margin-bottom:18px; } .toc { position:static; margin-bottom:8px; } .toc ol { grid-template-columns:repeat(auto-fill, minmax(200px, 1fr)); } }
`;

/** يعطي كل عنوانٍ فرعيّ معرّفاً ويبني فهرساً يقفز إليه — النصّ نفسه لا يتغيّر. */
function withToc(articleHtml: string): string {
  const items: string[] = [];
  const html = articleHtml.replace(/<h2>([^<]+)<\/h2>/g, (_m, title: string) => {
    const id = `s${items.length + 1}`;
    items.push(`<li><a href="#${id}">${title}</a></li>`);
    return `<h2 id="${id}">${title}</h2>`;
  });
  /* العنوان وتاريخ التحديث يخرجان إلى رأسٍ يسبق الفهرس في ترتيب المصدر — على الهاتف يُقرأ العنوان أولاً،
     وعلى الشاشة العريضة يبقى التخطيط كما كان (الفهرس عموداً جانبياً والرأس فوق النص). */
  const head = html.match(/^<article class="doc">\s*(<h1>[^<]*<\/h1>\s*<p class="updated">[^<]*<\/p>)/);
  const toc = `<nav class="toc" aria-label="محتويات الصفحة"><b>محتويات الصفحة</b><ol>${items.join("")}</ol></nav>`;
  if (!head) return `<div class="doc-layout">${toc}${html}</div>`;
  return `<div class="doc-layout"><div class="doc-head">${head[1]}</div>${toc}<article class="doc">${html.slice(head[0].length)}</div>`;
}

const UPDATED = "23 سبتمبر 2026";
// تاريخ آخر تحديث لصفحة الخصوصية وحدها (شروط الاستخدام تبقى على UPDATED).
const PRIVACY_UPDATED = "14 نوفمبر 2026";

export function renderTermsPage(): string {
  const name = escapeHtml(legalName());
  const contact = contactEmail();
  const body = `<article class="doc">
  <h1>شروط الاستخدام</h1>
  <p class="updated">آخر تحديث: ${UPDATED}</p>
  <p>تنظّم هذه الشروط استخدامك منصة «نهج» التي يشغّلها ${name} («نحن»). باستخدامك المنصة أو اشتراكك فيها فأنت توافق عليها نيابةً عن نفسك وعن المؤسسة التي تمثّلها.</p>

  <h2>1. الخدمة</h2>
  <p>نهج منصةٌ برمجية تساعد المؤسسات على توثيق إجراءات عملها، وتدريب مساعدٍ آلي عليها، وتشغيله ضمن صلاحياتٍ وموافقاتٍ تحدّدها المؤسسة. ما يُعرض في المنتج بوسم «محاكاة» لا يتصل بأنظمةٍ خارجية حقيقية.</p>

  <h2>2. الحساب والمسؤولية عنه</h2>
  <ul>
    <li>أنت مسؤول عن سرّية كلمات المرور وعن كل ما يجري من حسابات مؤسستك.</li>
    <li>تحدّد مؤسستك الأدوار والصلاحيات ومستويات الاستقلالية ومن يعتمد القرارات؛ والقرارات المعتمدة من مستخدميها مسؤوليتها.</li>
  </ul>

  <h2>3. الاستخدام المقبول</h2>
  <p>لا يجوز استخدام المنصة في ما يخالف القانون، أو لمعالجة بياناتٍ لا تملك المؤسسة حقّ معالجتها، أو لمحاولة الوصول إلى بيانات مؤسسةٍ أخرى أو تعطيل الخدمة.</p>

  <h2>4. الاشتراك والفوترة</h2>
  <ul>
    <li>تُحسب الرسوم وفق الباقة ودورة الفوترة المختارة <span class="ios-hide"> والمنشورة في صفحة <a href="/pricing">الأسعار</a> أو</span> في عرضٍ مكتوب.</li>
    <li>يتجدّد الاشتراك تلقائياً في نهاية كل دورة ما لم يُلغَ قبلها.</li>
    <li>عند عدم السداد بعد مهلة السماح تُجمَّد الكتابة، وتبقى القراءة والتصدير متاحين لبياناتك.</li>
  </ul>

  <h2>5. بياناتك</h2>
  <p>تبقى بيانات مؤسستك ملكاً لها. نعالجها لتقديم الخدمة فقط وفق <a href="/privacy">سياسة الخصوصية</a>، ويمكنك تصديرها في أي وقت.</p>

  <h2>6. حدود المسؤولية</h2>
  <p>المساعد الآلي أداةٌ تعمل ضمن ما تأذن به مؤسستك؛ وتبقى المؤسسة مسؤولة عن مراجعة القرارات الحسّاسة واعتمادها. ولا نتحمّل الأضرار غير المباشرة أو فوات الأرباح، وتقتصر مسؤوليتنا في جميع الأحوال على ما دفعته المؤسسة خلال الأشهر الاثني عشر السابقة للمطالبة، في حدود ما يسمح به القانون.</p>

  <h2>7. الإنهاء</h2>
  <p>يمكنك إنهاء الاشتراك في أي وقت ويسري الإنهاء بنهاية الدورة المدفوعة. ويمكننا تعليق حسابٍ يخالف هذه الشروط بعد إشعاره متى أمكن.</p>

  <h2>8. التعديل والقانون الحاكم</h2>
  <p>قد نعدّل هذه الشروط ونُشعرك بالتعديل الجوهري قبل سريانه. وتخضع هذه الشروط لقوانين دولة الكويت، وتختص محاكمها بأي نزاع ينشأ عنها ما لم يُتفق كتابةً على غير ذلك.</p>

  <h2>9. التواصل</h2>
  <p>${contact ? `لأي استفسار: <a href="mailto:${escapeHtml(contact)}">${escapeHtml(contact)}</a>.` : "لأي استفسار تواصل معنا عبر القناة المذكورة في عقد اشتراكك."}</p>
</article>`;
  return page({ title: "شروط الاستخدام — نهج", description: "شروط استخدام منصة نهج.", path: "/terms", body: withToc(body), style: DOC_STYLE });
}

export function renderPrivacyPage(): string {
  const name = escapeHtml(legalName());
  const contact = contactEmail();
  const body = `<article class="doc">
  <h1>سياسة الخصوصية</h1>
  <p class="updated">آخر تحديث: ${PRIVACY_UPDATED}</p>
  <p>توضّح هذه السياسة ما يجمعه ${name} عند استخدام منصة «نهج»، ولماذا، وأين يُحفظ، وما حقوقك.</p>

  <h2>1. ما نجمعه</h2>
  <ul>
    <li><strong>بيانات الحساب:</strong> الاسم والبريد الإلكتروني والدور. وتُحفظ كلمات المرور مشفّرةً بتجزئةٍ مملّحة ولا تُحفظ نصّاً أبداً.</li>
    <li><strong>بيانات التشغيل:</strong> ما تُدخله مؤسستك من إجراءات وسياسات وحالات عمل ومحادثات وموافقات، وسجلّ التدقيق.</li>
    <li><strong>طلبات العرض:</strong> ما تكتبه في نموذج «اطلب عرضاً» (الاسم، والمؤسسة، ووسيلة التواصل، ورسالتك) — نستعمله للتواصل معك بشأن طلبك فقط.</li>
    <li><strong>بيانات الفوترة:</strong> الفواتير وحالة السداد. أما بيانات البطاقة فتُدخل في صفحة مزوّد الدفع مباشرة ولا تمرّ بخوادمنا.</li>
  </ul>

  <h2>2. لماذا نستخدمها</h2>
  <p>لتقديم الخدمة وتشغيلها وتأمينها، وإصدار الفواتير، وإرسال الإشعارات الضرورية (فاتورة، تذكير تجديد). لا نبيع البيانات ولا نستخدمها للإعلان.</p>

  <h2>3. أين تُحفظ ومن يعالجها</h2>
  <ul>
    <li>تُحفظ البيانات في قاعدة بيانات الخادم الذي تُشغَّل عليه المنصة، مع نسخٍ احتياطية دورية.</li>
    <li><strong>النموذج اللغوي (اختياري):</strong> إن فُعّل، تُرسل نصوص محدّدة (مثل رسالةٍ في المحادثة) إلى مزوّد النموذج (Google Gemini) لتوليد الردّ فقط.</li>
    <li><strong>المزامنة السحابية (اختيارية):</strong> إن فُعّلت، تُنسخ بيانات التشغيل إلى مشروع Google Firebase خاص بالمنصة.</li>
    <li><strong>مزوّد الدفع والبريد:</strong> ما يلزم لإتمام السداد أو إيصال رسالة فقط.</li>
  </ul>

  <h2>4. ملفات تعريف الارتباط (الكوكيز)</h2>
  <p>نستخدم كوكيز ضرورية فقط: كوكي الجلسة لإبقائك مسجّلاً، وكوكي الحماية من تزوير الطلبات، وكوكي بيئة العرض حين نعرض عليك نهج. لا نستخدم كوكيز تتبّعٍ أو إعلان.</p>

  <h2>5. بيئة العرض التجريبية</h2>
  <p>العرض يعمل ببيانات تجريبية داخل الذاكرة، ولا يُحفظ في قاعدة البيانات، ويُمحى خلال ساعة من آخر استخدام. لا تُدخل فيه بيانات حقيقية.</p>

  <h2>6. مدة الاحتفاظ</h2>
  <p>نحتفظ بالبيانات طوال مدة الاشتراك. وبعد انتهائه تُحذف أو تُسلَّم للمؤسسة عند طلبها، إلا ما يلزم الاحتفاظ به قانوناً كسجلات الفوترة.</p>

  <h2>7. حقوقك</h2>
  <p>لك طلب الاطلاع على بياناتك أو تصحيحها أو تصديرها أو حذفها. ويستطيع مشرف مؤسستك تصدير بياناتها كاملة من داخل المنصة.</p>
  <h3>حذف الحساب من داخل التطبيق</h3>
  <p>من شاشة «الحسابات» اضغط «حذف الحساب» وأعد إدخال كلمة المرور. عندها يُسجَّل الطلب ويُعلَّق حسابك وتُنهى جلساتك فوراً ويُسجَّل خروجك. ويُنفّذ مشرف مؤسستك الحذف خلال 30 يوماً: يُستبدل بريدك واسمك في حسابك وفي سجلّ التدقيق بعبارة «حساب محذوف» وتُبطَل كلمة مرورك. بيانات المؤسسة التشغيلية (حالات العمل والمهارات والموافقات والفواتير) تخصّ المؤسسة ولا تُحذف بحذف حساب فرد منها. وحساب مالك المنصة وآخر مشرف نشط لا يُطلب حذفهما من التطبيق، بل بعد نقل الملكية أو تعيين مشرف آخر.</p>

  <h2>8. التواصل</h2>
  <p>${contact ? `لأي طلب يتعلّق بالخصوصية: <a href="mailto:${escapeHtml(contact)}">${escapeHtml(contact)}</a>.` : "لأي طلب يتعلّق بالخصوصية تواصل معنا عبر القناة المذكورة في عقد اشتراكك."}</p>

  <h2>9. معالجة إضافية للبيانات</h2>
  <ul>
    <li><strong>قاعدة بيانات Neon:</strong> عند ضبط خدمة Neon PostgreSQL، تُنسخ قاعدة بيانات المنصة كاملةً (لقطة كاملة) إلى Neon بصورة دورية، وتُستعاد منها عند بدء تشغيل الخادم.</li>
    <li><strong>الدفع:</strong> تستضيف بوابة الدفع (Tap أو MyFatoorah) صفحة السداد، ولا تصل بيانات البطاقة إلى خوادمنا.</li>
    <li><strong>البريد:</strong> تُرسَل رسائل البريد الإلكتروني التشغيلية (مثل الفاتورة وتذكير التجديد) عبر خدمة Resend أو SendGrid.</li>
  </ul>
</article>`;
  return page({ title: "سياسة الخصوصية — نهج", description: "كيف تجمع منصة نهج البيانات وتستخدمها وتحميها.", path: "/privacy", body: withToc(body), style: DOC_STYLE });
}
