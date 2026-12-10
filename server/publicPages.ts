import { Router, Request, Response } from "express";
import { DEFAULT_CURRENCY, formatMoney, listPlans, type Plan, type PlanFeatures } from "./billing.ts";
import { contactEmail, JOURNEY_CSS, JOURNEY_SCRIPT, page, renderLandingPage, renderPrivacyPage, renderTermsPage } from "./marketingPages.ts";
import { authCookieNames } from "./auth.ts";
import { listSectors } from "./packs/index.ts";
import { createLead, LeadError } from "./leads.ts";
import { androidAssetLinksRoute, appleAppSiteAssociationRoute } from "./appLinks.ts";

/*
 * الصفحة العامة — ما يراه من لم يشترِ بعد.
 *
 * كان كل شيء خلف تسجيل الدخول: لا صفحة تُرسل لعميل محتمل، ولا سعرٌ يُقرأ بلا
 * حساب. فيُرسل المالك صورةً من جدول أسعارٍ في ملف، ويُنسى تحديثها فيُقتبس سعرٌ
 * قديم في اجتماع.
 *
 * وهذه الصفحة تُبنى من الباقات المخزَّنة نفسها: تغييرُ السعر في لوحة المالك
 * يُغيّره هنا في اللحظة نفسها. وثلاثة قيود تحكمها:
 *
 *   ١. **العلني وحده.** الباقات الخاصة والمؤرشفة لا تخرج، ولا رقمٌ واحد عن
 *      المؤسسة المشتركة ولا عن المسوّقين ولا عن الإيراد. الصفحة بلا جلسة،
 *      فكل ما تُعيده عامّ بطبيعته.
 *
 *   ٢. **ما ليس مبنياً يُقال إنه ليس مبنياً.** ميزةُ الباقة تُعرض بحالتها
 *      الحقيقية: مبنيّة، أو محاكاة معلنة، أو في خارطة الطريق. ومن يكتشف بعد
 *      الشراء أن «التكامل» لم يكن مبنياً لا يجدّد — والبيع الذي يُنقض في أول
 *      تجديد أغلى من بيعٍ لم يقع.
 *
 *   ٣. **كل نصٍّ يُهرَّب.** أسماء الباقات وأوصافها يكتبها المالك في لوحته،
 *      وتُعرض هنا لزائرٍ بلا حساب. ونصٌّ يُحقن من حقلٍ إداري في صفحة عامة هو
 *      ثغرة XSS مكتملة الأركان.
 */

/* ------------------------------------------------------------ الهروب */

const ENTITIES: Record<string, string> = {
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
};

/** يُهرِّب كل ما يُكتب في الصفحة. لا استثناء ولو بدا النصّ آمناً. */
export const escapeHtml = (value: unknown): string =>
  String(value ?? "").replace(/[&<>"']/g, character => ENTITIES[character]);

/* -------------------------------------------------- حالة بناء الميزات */

export type BuildState = "built" | "simulated" | "planned";

export interface FeatureView {
  key: keyof PlanFeatures;
  label: string;
  state: BuildState;
  note: string;
}

/**
 * ما هو مبنيٌّ فعلاً من ميزات الباقات.
 *
 * موضعٌ واحد للحقيقة: تُقرأ منه صفحة البيع، ويُقرأ منه الفحص. فلا يُعلَن في
 * صفحةٍ ما يخالف ما في الشيفرة.
 */
export const FEATURE_BUILD_STATE: Record<keyof PlanFeatures, { label: string; state: BuildState; note: string }> = {
  teachMode: { label: "وضع التعليم", state: "built", note: "يُركّب المهارة ممّا يفعله موظفوكم فعلاً." },
  shadowEngine: { label: "مقارنة قرار نهج بقرار الموظف", state: "built", note: "يقارن قرار نهج بقرار الموظف قبل أن يُمنح التنفيذ." },
  processIntelligence: { label: "ذكاء العمليات", state: "built", note: "قياسٌ مشتقّ من عملكم، ولا رقم بلا أساس." },
  customPolicies: { label: "سياسات مخصّصة", state: "built", note: "لوائحكم تحكم المحرّك، لا ثوابت مكتوبة." },
  prioritySupport: { label: "دعم بأولوية", state: "built", note: "التزامٌ تعاقدي لا ميزة برمجية." },
  dedicatedSuccessManager: { label: "مدير نجاح مخصّص", state: "built", note: "التزامٌ تعاقدي لا ميزة برمجية." },
  mcp: { label: "ربط وكلاء الذكاء الخارجيين", state: "built", note: "يستطيع أي وكيل ذكاء اصطناعي يدعم معيار MCP أن يستخدم مهارات نهج المعتمدة." },
  externalConnectors: { label: "موصلات الأنظمة الخارجية", state: "simulated", note: "معروضة في المنتج كمحاكاة معلنة. أول وصلة حقيقية تُبنى مع أول عميل." },
  apiAccess: { label: "واجهة برمجية", state: "planned", note: "مسارات المنتج قائمة خلف جلسة؛ مفاتيح التطبيقات لم تُبنَ بعد." },
  sso: { label: "دخول موحّد لموظفيكم", state: "planned", note: "الحسابات اليوم بكلمة مرور وجلسات مُجزَّأة." },
  whiteLabel: { label: "علامة المؤسسة", state: "planned", note: "الهوية اليوم هوية نهج." },
  onPremise: { label: "نشر داخل المؤسسة", state: "built", note: "نشرٌ مستقلّ بقاعدة بياناتكم على خوادمكم." },
};

const STATE_LABEL: Record<BuildState, string> = {
  built: "مبنيّ",
  simulated: "محاكاة معلنة",
  planned: "خارطة الطريق",
};

export function featuresOf(plan: Plan): FeatureView[] {
  return (Object.keys(FEATURE_BUILD_STATE) as Array<keyof PlanFeatures>)
    .filter(key => plan.features?.[key])
    .map(key => ({ key, ...FEATURE_BUILD_STATE[key] }));
}

/* ------------------------------------------------------------ البيانات */

export interface PublicPlanView {
  code: string;
  name: string;
  tagline: string;
  currency: string;
  monthly: string;
  quarterly: string;
  annual: string;
  setupFee: string;
  limits: { seats: string; skills: string; workItems: string; autonomy: string };
  /** سقف الاستقلالية الحقيقي للباقة (0..6) — يرسمه السُّلّم المصغّر. */
  autonomyCap: number;
  features: FeatureView[];
}

export const CUSTOM_PRICE = "سعرٌ مخصّص";

/** «149 د.ك» بدل «149.000 KWD»: الكسر يظهر فقط إن وُجد، والعملة بالعربية. */
export function plainMoney(amountMinor: number, currency: string): string {
  const code = (currency || DEFAULT_CURRENCY).toUpperCase();
  const label = ({ KWD: "د.ك", SAR: "ر.س", AED: "د.إ", QAR: "ر.ق", BHD: "د.ب", OMR: "ر.ع", USD: "دولار", EUR: "يورو" } as Record<string, string>)[code] || code;
  const formatted = formatMoney(amountMinor, code);
  const number = formatted.slice(0, formatted.lastIndexOf(" ")).replace(/\.0+$/, "");
  return `${number} ${label}`;
}

function priceLabel(amount: number, currency: string): string {
  return amount > 0 ? plainMoney(amount, currency) : CUSTOM_PRICE;
}

/** الباقات العلنية وحدها — والخاصة والمؤرشفة لا تخرج من هنا أبداً. */
export function publicPlans(): PublicPlanView[] {
  return listPlans(false)
    .filter(plan => plan.isPublic && !plan.archived)
    .map(plan => ({
      code: plan.code,
      name: plan.nameAr || plan.nameEn,
      tagline: plan.taglineAr || plan.taglineEn || "",
      currency: plan.currency || DEFAULT_CURRENCY,
      /* سعرٌ صفريّ يعني باقةً تُسعَّر بالعقد، لا باقةً مجانية — و«KWD 0.000 شهرياً»
       * على صفحة بيع تقول للزائر العكس تماماً. */
      monthly: priceLabel(plan.priceMonthly, plan.currency),
      quarterly: priceLabel(plan.priceQuarterly, plan.currency),
      annual: priceLabel(plan.priceAnnual, plan.currency),
      setupFee: plan.setupFee > 0 ? plainMoney(plan.setupFee, plan.currency) : "",
      limits: {
        seats: plan.limits.seats === null ? "بلا حدّ" : String(plan.limits.seats),
        skills: plan.limits.skills === null ? "بلا حدّ" : String(plan.limits.skills),
        workItems: plan.limits.workItemsPerMonth === null ? "بلا حدّ" : plan.limits.workItemsPerMonth.toLocaleString("en-US"),
        autonomy: `مستوى ${Math.max(0, Math.min(6, Math.floor(plan.limits.maxAutonomyLevel)))} من 6`,
      },
      autonomyCap: plan.limits.maxAutonomyLevel,
      features: featuresOf(plan),
    }));
}

/* -------------------------------------------------------------- الصفحة */

const STYLE = `
  .pricing { padding:56px 0 8px; }
  .pricing .eyebrow { display:inline-block; font-size:14px; font-weight:800; color:var(--moss-ink); background:var(--moss-soft); padding:6px 12px; border-radius:999px; }
  .pricing h1 { font-size:clamp(32px, 5.4vw, 50px); line-height:1.25; margin:16px 0 12px; font-weight:900; letter-spacing:-.4px; }
  .pricing .lead { color:var(--muted); max-width:720px; margin:0; font-size:clamp(17px, 2.2vw, 20px); }
  .cycle { display:inline-flex; gap:4px; margin:30px 0 22px; padding:5px; border:1px solid var(--line); background:var(--card); border-radius:999px; flex-wrap:wrap; }
  .cycle button { border:0; background:transparent; color:var(--muted); border-radius:999px; padding:9px 22px; font:inherit; font-size:15px; font-weight:800; cursor:pointer; min-height:44px; transition:background .2s, color .2s; }
  .cycle button:hover { color:var(--ink); }
  .cycle button[aria-pressed="true"] { background:var(--ink); color:var(--bg); }
  .cycle button:focus-visible { outline:3px solid var(--moss); outline-offset:2px; }
  .ladder-legend { margin:18px 0 0; color:var(--muted); font-size:15px; line-height:1.8; }
  .ladder-legend b { color:var(--ink); }
  .plans { display:grid; grid-template-columns:repeat(auto-fit, minmax(235px, 1fr)); gap:14px; }
  .plan { display:flex; flex-direction:column; background:var(--card); border:1px solid var(--line); border-radius:var(--r); padding:24px 20px; transition:transform .25s, box-shadow .25s, border-color .25s; }
  .plan { position:relative; overflow:hidden; }
  .plan::before { content:""; position:absolute; inset-inline:0; top:0; height:4px; background:linear-gradient(90deg, var(--moss), #b9892a); opacity:.85; }
  @media (min-width:860px) { .plans:has(.plan:nth-child(4):last-child) { grid-template-columns:repeat(4, minmax(0, 1fr)); gap:12px; } .plans:has(.plan:nth-child(4):last-child) .plan { padding:22px 16px; } .plans:has(.plan:nth-child(4):last-child) .limits li { font-size:14px; } .plans:has(.plan:nth-child(4):last-child) .feat li { font-size:14px; } }
  .plan:hover { transform:translateY(-4px); box-shadow:var(--shadow); border-color:color-mix(in srgb, var(--moss) 50%, var(--line)); }
  .plan h2 { margin:0 0 4px; font-size:24px; font-weight:900; }
  .plan .tag { color:var(--muted); font-size:15px; min-height:26px; }
  .price { font-size:clamp(26px, 2.5vw, 31px); font-weight:900; margin:18px 0 0; line-height:1.2; color:var(--moss); font-variant-numeric:tabular-nums; }
  .per { color:var(--muted); font-size:14px; min-height:22px; }
  .setup { color:var(--muted); font-size:14px; margin-top:6px; }
  .limits { list-style:none; padding:0; margin:18px 0; border-top:1px solid var(--line); }
  .limits li { display:flex; justify-content:space-between; gap:12px; padding:9px 0; border-bottom:1px solid var(--line); font-size:15px; }
  .limits li span { color:var(--muted); }
  .limits b { font-variant-numeric:tabular-nums; white-space:nowrap; }
  .feat { list-style:none; padding:0; margin:0; }
  .feat li { padding:5px 0; font-size:15px; display:flex; gap:10px; align-items:flex-start; line-height:1.7; }
  .dot { width:9px; height:9px; border-radius:50%; margin-top:9px; flex:none; background:var(--moss); }
  .dot.simulated, .dot.planned { background:var(--amber); }
  .state { font-size:13px; color:var(--amber-ink); font-weight:700; }
  .pricing-note { margin:28px 0 0; color:var(--muted); font-size:15px; }
  .honest-wrap { margin-top:36px; }
  .honest h3 { margin:0; font-size:21px; font-weight:900; }
  .honest .why { color:var(--muted); font-size:15px; margin:14px 0 0; }
  .p-cta { display:flex; flex-wrap:wrap; gap:12px; justify-content:center; margin:40px 0 0; }
  /* iPhone Duo مفتوحاً عرضاً (كتاب 951–1000): أربع بطاقات في صفٍّ كان يقع فاصلها الضيّق على المفصل. صفحتان متساويتان:
     بطاقتان في كل صفحة بفجوةٍ عريضة عند المفصل، والعنوان والشرح على الصفحة اليمنى ومبدّل الدورة على اليسرى،
     والنصوص الطويلة لا تعبر المفصل. */
  @media screen and (min-width:721px) and (max-width:1000px) and (min-height:520px) and (max-height:960px) and (orientation:landscape) {
    .wrap:has(> .pricing) { padding-left:max(20px, calc(env(safe-area-inset-left, 0px) + 12px), calc(env(safe-area-inset-right, 0px) + 12px)); padding-right:max(20px, calc(env(safe-area-inset-left, 0px) + 12px), calc(env(safe-area-inset-right, 0px) + 12px)); }
    .pricing { display:grid; grid-template-columns:repeat(2, minmax(0,1fr)); column-gap:48px; align-items:start; }
    .pricing > .eyebrow { grid-column:1; grid-row:1; justify-self:start; }
    .pricing > h1 { grid-column:1; grid-row:2; }
    .pricing > .lead { grid-column:1; grid-row:3; max-width:none; }
    .pricing > .cycle { grid-column:2; grid-row:1 / span 3; align-self:end; justify-self:center; margin:0 0 6px; }
    .pricing > .plans, .pricing > .plans:has(.plan:nth-child(4):last-child) { grid-column:1 / -1; grid-template-columns:repeat(2, minmax(0,1fr)); gap:20px 48px; margin-top:24px; }
    .plans:has(.plan:nth-child(4):last-child) .plan { padding:24px 20px; }
    .plans:has(.plan:nth-child(4):last-child) .limits li, .plans:has(.plan:nth-child(4):last-child) .feat li { font-size:15px; }
    .pricing > .ladder-legend { grid-column:1; max-width:none; }
    .honest-wrap ul { grid-template-columns:repeat(2, minmax(0,1fr)); gap:12px 48px; align-items:start; }
    .p-cta { justify-content:flex-start; }
    .honest-wrap .why, .pricing-note { max-width:calc(50% - 24px); }
  }
`;

/**
 * يرسم صفحة الأسعار.
 *
 * صفحةٌ واحدة مكتفية بذاتها: لا إطار عمل ولا طلب شبكة بعد التحميل. تُفتح على
 * أي جهاز وتُرسل رابطاً في محادثة، وتبقى صحيحة لأنها تُبنى من الباقات نفسها
 * التي يُفوتر بها.
 */
/** سُلّم L0..L6 مضاءٌ حتى سقف الباقة؛ الأرقام من حدود الباقة نفسها لا من نص. */
/** اسم المستوى بكلمات عادية — الأرقام تبقى لأنها السلّم الحقيقي، لكن معناها مكتوب بجانبها. */
export function autonomyPlain(level: number): string {
  const cap = Math.max(0, Math.min(6, Math.floor(level)));
  const meaning = cap <= 1 ? "يراقب ويقترح" : cap <= 3 ? "يُنجز بموافقتك" : cap <= 5 ? "يُنجز وحده ضمن حدود" : "تشغيل كامل";
  return `مستوى ${cap} من 6 — ${meaning}`;
}

function autonomyLadder(cap: number): string {
  const top = Math.max(0, Math.min(6, Math.floor(cap)));
  const cells = Array.from({ length: 7 }, (_, level) =>
    `<li class="${level <= top ? "lit" : ""}${level === top ? " cap" : ""}"><i class="n"></i><span>${level}</span></li>`).join("");
  return `<ol class="jr" data-cap="${top}" role="img" aria-label="${escapeHtml(`سقف الاستقلالية: حتى المستوى ${top} من 6 — ${autonomyPlain(top)}`)}">${cells}</ol>`;
}

export function renderPricingPage(): string {
  const plans = publicPlans();
  const contact = contactEmail();
  const cards = plans.map(plan => `
    <article class="plan">
      <h2>${escapeHtml(plan.name)}</h2>
      <div class="tag">${escapeHtml(plan.tagline)}</div>
      <div class="price" data-monthly="${escapeHtml(plan.monthly)}" data-quarterly="${escapeHtml(plan.quarterly)}" data-annual="${escapeHtml(plan.annual)}">${escapeHtml(plan.monthly)}</div>
      <div class="per" data-per${plan.monthly === CUSTOM_PRICE ? ' hidden' : ""}>شهرياً</div>
      ${plan.setupFee ? `<div class="setup">رسوم تأسيس مرة واحدة: ${escapeHtml(plan.setupFee)}</div>` : ""}
      <ul class="limits">
        <li><span>المقاعد</span><b>${escapeHtml(plan.limits.seats)}</b></li>
        <li><span>المهارات</span><b>${escapeHtml(plan.limits.skills)}</b></li>
        <li><span>حالات العمل شهرياً</span><b>${escapeHtml(plan.limits.workItems)}</b></li>
        <li><span>الاستقلالية</span><b>${escapeHtml(plan.limits.autonomy)}</b></li>
      </ul>
      ${autonomyLadder(plan.autonomyCap)}
      <ul class="feat">
        ${plan.features.map(feature => `
          <li>
            <span class="dot ${escapeHtml(feature.state)}"></span>
            <span>${escapeHtml(feature.label)}${feature.state === "built" ? "" : ` <span class="state">— ${escapeHtml(STATE_LABEL[feature.state])}</span>`}</span>
          </li>`).join("")}
      </ul>
    </article>`).join("");

  /*
   * داخل تطبيق iOS لا أسعار ولا باقات (انظر IOS_SHELL_* في marketingPages.ts): كل ما في الصفحة
   * يُعلَّم ios-hide فيُزال من الشجرة، وتحلّ محلّه جملةٌ محايدة بلا رابط ولا رقم.
   */
  const body = `
<div class="wrap ios-only">
  <section class="pricing">
    <h1>تُرتَّب الباقات مع مؤسستك.</h1>
    <p class="lead" lang="en" dir="ltr">Plans are arranged with your organisation.</p>
  </section>
</div>
<div class="wrap ios-hide">
  <section class="pricing">
    <span class="eyebrow">الباقات والأسعار</span>
    <h1>نهج — الباقات</h1>
    <p class="lead">عقلٌ تشغيلي يتعلّم من موظفيكم وهم يعملون، ولا ينفّذ إجراءً إلا بصلاحيةٍ استحقّها في التدرّب. الأسعار أدناه هي التي يُفوتَر بها فعلاً.</p>

  ${plans.length ? `
  <div class="cycle" role="group" aria-label="دورة الفوترة">
    <button type="button" data-cycle="monthly" aria-pressed="true">شهري</button>
    <button type="button" data-cycle="quarterly" aria-pressed="false">ربع سنوي</button>
    <button type="button" data-cycle="annual" aria-pressed="false">سنوي</button>
  </div>
  <div class="plans">${cards}</div>
  <p class="ladder-legend"><b>مستوى الاستقلالية:</b> 0–1 يراقب ويقترح · 2–3 يُنجز بموافقتك · 4–5 يُنجز وحده ضمن حدود · 6 تشغيل كامل لما أثبت إتقانه.</p>` : `
  <div class="honest"><p>لا باقات علنية منشورة بعد. تواصل معنا لنعرض عليك عرضاً مفصّلاً.</p></div>`}
  </section>

  <!--
    القسم الذي يمنع النقض بعد الشراء.
    من يكتشف بعد التوقيع أن «التكامل» لم يكن مبنياً لا يجدّد.
  -->
  <section class="honest honest-wrap">
    <h3>ما هو مبنيٌّ اليوم، وما ليس بعد</h3>
    <ul>
      <li><strong class="chip">مبنيّ:</strong><span>التعلّم من العمل، والحوكمة والموافقات وسقوف الاستقلالية، وسجلّ تدقيق لا يُعدَّل، والقياس المشتقّ، والاشتراك والفوترة والتحصيل الإلكتروني، والتصدير والنسخ الاحتياطي.</span></li>
      <li><strong class="chip sim">محاكاة معلنة:</strong><span>موصلات الأنظمة الخارجية — تظهر داخل المنتج بوسم «محاكاة»، ولا تُخرج طلباً إلى أي نظام. أول وصلة حقيقية تُبنى مع أول عميل وبقراره.</span></li>
      <li><strong class="chip soon">خارطة الطريق:</strong><span>الواجهة البرمجية للتطبيقات، والدخول الموحّد، وعلامة المؤسسة.</span></li>
    </ul>
    <p class="why">نكتب هذا قبل البيع لا بعده: البيع الذي يُنقض في أول تجديد أغلى من بيعٍ لم يقع.</p>
  </section>

  <div class="p-cta">
    <a class="btn primary" href="/#contact">اطلب عرضاً توضيحياً</a>
    ${contact ? `<a class="btn" href="mailto:${escapeHtml(contact)}?subject=${encodeURIComponent("طلب عرض — نهج")}">تواصل معنا: ${escapeHtml(contact)}</a>` : ""}
  </div>
  <p class="pricing-note">الأسعار بالدينار الكويتي وتشمل ما هو مذكور أعلاه. ${contact ? `للتعاقد أو لعرضٍ مخصّص راسلنا على ${escapeHtml(contact)}.` : "للتعاقد أو لعرضٍ مخصّص تواصل معنا."}</p>
</div>
<script>
  /* تبديل الدورة يقرأ الأسعار المرسومة في الصفحة — لا طلب شبكة بعد التحميل. */
  var labels = { monthly: "شهرياً", quarterly: "كل ثلاثة أشهر", annual: "سنوياً" };
  document.querySelectorAll('[data-cycle]').forEach(function (button) {
    button.addEventListener('click', function () {
      var cycle = button.getAttribute('data-cycle');
      document.querySelectorAll('[data-cycle]').forEach(function (other) {
        other.setAttribute('aria-pressed', String(other === button));
      });
      document.querySelectorAll('.price').forEach(function (price) {
        price.textContent = price.getAttribute('data-' + cycle) || price.textContent;
        var per = price.parentNode.querySelector('[data-per]');
        if (per) { per.textContent = labels[cycle]; per.hidden = price.textContent === ${JSON.stringify(CUSTOM_PRICE)}; }
      });
    });
  });
</script>
<script>${JOURNEY_SCRIPT}</script>`;

  return page({
    title: "نهج — الباقات والأسعار",
    description: "باقات نهج وأسعارها، وما هو مبنيٌّ منها وما هو في خارطة الطريق.",
    path: "/pricing",
    body,
    style: STYLE + JOURNEY_CSS,
    index: false,
  });
}

/* ------------------------------------------------------------ المسارات */

export const publicRouter = Router();

/*
 * بلا جلسة عمداً — وهو ما يجعل حدّها صارماً: لا شيء هنا يقرأ بيانات مؤسسة.
 */
publicRouter.get("/pricing", (_req: Request, res: Response) => {
  res.setHeader("Content-Type", "text/html; charset=utf-8");
  /* لا فهرسة للصفحة افتراضياً: نشرُ الأسعار قرار مالكٍ لا أثرُ نشرٍ عابر. */
  res.setHeader("X-Robots-Tag", "noindex");
  res.setHeader("Cache-Control", "public, max-age=120");
  res.send(renderPricingPage());
});

/* القطاعات المتاحة للعرض — لشاشة الدخول قبل أي جلسة. عامّةٌ بطبيعتها. */
publicRouter.get("/api/public/sectors", (_req: Request, res: Response) => {
  res.setHeader("Cache-Control", "public, max-age=300");
  res.json({
    sectors: listSectors().map(sector => ({
      code: sector.code, nameAr: sector.nameAr, nameEn: sector.nameEn, logo: sector.logo, descriptionAr: sector.descriptionAr,
    })),
  });
});

/*
 * طلب عرض من الصفحة العامة. بلا جلسة بطبيعته، فيُحدّ لكل عنوان: خمسة طلبات في
 * الساعة تكفي إنساناً أخطأ وأعاد، ولا تكفي من يملأ القاعدة.
 */
const LEAD_WINDOW_MS = 60 * 60_000;
const LEAD_MAX_PER_WINDOW = 5;
const leadHits = new Map<string, { count: number; resetAt: number }>();

publicRouter.post("/api/public/leads", (req: Request, res: Response) => {
  if (!marketingEnabled()) return void res.status(404).json({ error: "غير متاح." });
  const ip = req.ip || req.socket.remoteAddress || "unknown";
  const nowMs = Date.now();
  const hit = leadHits.get(ip);
  if (hit && hit.resetAt > nowMs && hit.count >= LEAD_MAX_PER_WINDOW) {
    return void res.status(429).json({ error: "أرسلتَ عدة طلبات خلال وقتٍ قصير. إن كان طلبك الأخير قد وصل فسنتواصل معك، وإلا حاول بعد قليل." });
  }
  try {
    createLead(req.body || {});
    /*
     * يُحتسب الطلب بعد قبوله لا قبل فحصه: زائرٌ أخطأ في بريده خمس مرات كان يُحظر
     * ساعةً كاملة قبل أن يُسجَّل له طلبٌ واحد — وبرسالةٍ تقول «وصلنا طلبك» وهو لم يصل.
     */
    if (!hit || hit.resetAt <= nowMs) leadHits.set(ip, { count: 1, resetAt: nowMs + LEAD_WINDOW_MS });
    else hit.count += 1;
    if (leadHits.size > 10_000) for (const [key, value] of leadHits) if (value.resetAt <= nowMs) leadHits.delete(key);
    res.status(201).json({ ok: true });
  } catch (error) {
    if (error instanceof LeadError) return void res.status(error.status).json({ error: error.message });
    throw error;
  }
});

publicRouter.get("/api/public/pricing", (_req: Request, res: Response) => {
  res.setHeader("Cache-Control", "public, max-age=120");
  res.json({ plans: publicPlans(), featureStates: FEATURE_BUILD_STATE });
});

/*
 * robots.txt — كان يقع على مسار الواجهة فيُعاد HTML التطبيق بدله. الأسطح
 * التشغيلية والواجهة البرمجية خلف دخول ولا معنى لزحفها.
 */
/*
 * الموقع التسويقي — مفعّلٌ في نشر المالك، ومطفأٌ في نشر كل عميل.
 *
 * كل مؤسسةٍ مشترية على خادمها. وموظفوها حين يفتحون عنوانها يريدون الدخول إلى
 * عملهم، لا صفحةً تبيعهم نهج وتدعوهم إلى «اطلب عرضاً». فـ NAHJ_MARKETING=off
 * يجعل الجذر هو التطبيق، ويغلق نموذج الطلبات، ويمنع الفهرسة.
 */
export const marketingEnabled = () => (process.env.NAHJ_MARKETING || "").trim().toLowerCase() !== "off";

publicRouter.get("/api/public/site", (_req: Request, res: Response) => {
  res.setHeader("Cache-Control", "public, max-age=300");
  res.json({ marketing: marketingEnabled() });
});

/*
 * العنوان العلني لخريطة الموقع وسطر Sitemap في robots.txt.
 *
 * نشر المالك على Cloud Run لا يضبط NAHJ_PUBLIC_URL (ذلك المتغير يخص مزوّد الدفع
 * أيضاً)، فكانت /sitemap.xml تُرجع 404 في الإنتاج. فإن غاب عاد العنوان إلى موقع
 * المالك المعروف — والموقع التسويقي لا يعمل أصلاً إلا في نشر المالك. ولا يُقرأ
 * من ترويسة Host/X-Forwarded-Host: تلك يكتبها الطالب.
 */
export const DEFAULT_PUBLIC_URL = "https://nahj-os.web.app";
export const sitemapBaseUrl = () => ((process.env.NAHJ_PUBLIC_URL || "").trim() || DEFAULT_PUBLIC_URL).replace(/\/+$/, "");

publicRouter.get("/robots.txt", (_req: Request, res: Response) => {
  if (!marketingEnabled()) return void res.type("text/plain").send("User-agent: *\nDisallow: /\n");
  res.type("text/plain").send(
    "User-agent: *\nDisallow: /api/\nDisallow: /app\nDisallow: /try/\nAllow: /\n" + `Sitemap: ${sitemapBaseUrl()}/sitemap.xml\n`,
  );
});

publicRouter.get("/sitemap.xml", (_req: Request, res: Response) => {
  if (!marketingEnabled()) return void res.status(404).type("text/plain").send("");
  const base = sitemapBaseUrl();
  const urls = ["/", "/pricing", "/terms", "/privacy"]
    .map(path => `<url><loc>${escapeHtml(base + path)}</loc></url>`).join("");
  res.type("application/xml").send(`<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${urls}</urlset>`);
});

/* روابط التطبيق: ملفٌ حقيقي بدل الافتراضي الفارغ (server/appLinks.ts). */
publicRouter.get(["/.well-known/apple-app-site-association", "/apple-app-site-association"], appleAppSiteAssociationRoute);
publicRouter.get("/.well-known/assetlinks.json", androidAssetLinksRoute);

/*
 * llms.txt — كان يقع على مسار الواجهة فيُعاد HTML التطبيق بحالة 200. ملخّصٌ نصّي لما
 * يفعله نهج فعلاً، من نصوص الموقع نفسها. نشر العميل (الموقع التسويقي مطفأ) بلا ملف.
 */
export function renderLlmsTxt(base = sitemapBaseUrl()): string {
  return [
    "# نهج | NAHJ",
    "",
    "> نهج يتعلّم كيف تعمل المؤسسة من موظفيها وهم يعملون، ويحوّل العمل إلى مهاراتٍ موثّقة، ثم يتدرّب ويكسب حق التنفيذ تدريجياً. لا ينفّذ إلا بصلاحيةٍ استحقّها، والقرارات الحساسة تبقى لموافقة إنسان.",
    "",
    "NAHJ learns how an organisation works from its staff, turns that work into documented skills, practises them, and earns the right to act step by step. Sensitive actions stay behind human approval.",
    "",
    "## الصفحات",
    `- [الصفحة الرئيسية](${base}/): ما هو نهج والقطاعات وطلب عرض.`,
    `- [الأسعار](${base}/pricing): الباقات العامة وحالة كل ميزة.`,
    `- [شروط الاستخدام](${base}/terms)`,
    `- [سياسة الخصوصية](${base}/privacy)`,
    "",
    "## خارج النطاق",
    "- مساحة العمل (/app) والواجهة البرمجية (/api) خلف تسجيل الدخول، ولا تُزحف.",
    "",
  ].join("\n");
}

publicRouter.get("/llms.txt", (_req: Request, res: Response) => {
  if (!marketingEnabled()) return void res.status(404).type("text/plain").send("");
  res.setHeader("Cache-Control", "public, max-age=300");
  res.type("text/plain").send(renderLlmsTxt());
});

/*
 * ما يشبه ملفاً (امتدادٌ في آخر المسار) ولم يجده الخادم يُرجع 404، لا صفحة التطبيق بحالة 200:
 * كانت /favicon.ico و/apple-touch-icon.png وأي ملفٍ غائب تُعاد HTML فيظنّها الزاحف والمتصفح موجودة.
 */
export const spaFallbackAllowed = (pathname: string) => !/\.[A-Za-z0-9]{1,12}$/.test(pathname) || /\.html?$/i.test(pathname);

/*
 * الصفحة الرئيسية: الهبوط لمن لا جلسة له، والتطبيق لمن له جلسة أو عرض.
 *
 * من سجّل دخوله أمس ويفتح الرابط الرئيسي اليوم يريد عمله لا إعلاناً. فالكوكي
 * وحده يُقرأ هنا — لا تُفحص صلاحيته: جلسةٌ منتهية تصل إلى التطبيق فيطلب الدخول.
 */
function hasAppCookie(req: Request): boolean {
  const cookies = String(req.headers.cookie || "");
  return cookies.split(";").some(part => {
    const name = part.trim().split("=")[0];
    return name === authCookieNames.session || name === "__session";
  });
}

const sendHtml = (res: Response, html: string, cache = "public, max-age=300") => {
  res.setHeader("Content-Type", "text/html; charset=utf-8");
  res.setHeader("Cache-Control", cache);
  res.send(html);
};

publicRouter.get("/", (req: Request, res: Response, next) => {
  if (hasAppCookie(req) || !marketingEnabled()) return next();
  /* الكوكي يغيّر الجواب: لا يُخزَّن ما يُعاد لزائرٍ ليُعاد لمستخدمٍ مسجّل. */
  res.setHeader("Vary", "Cookie");
  sendHtml(res, renderLandingPage(), "private, max-age=0");
});
publicRouter.get("/terms", (_req: Request, res: Response) => sendHtml(res, renderTermsPage()));
publicRouter.get("/privacy", (_req: Request, res: Response) => sendHtml(res, renderPrivacyPage()));
