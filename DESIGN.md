---
name: "NAHJ (نهج)"
description: "خريطة تشغيل حيّة للعقل التشغيلي للمؤسسة؛ ورق دافئ وحبر أخضر داكن، ووضع «حبر» ليلي. React + CSS عادي (19 ملف CSS بترتيب تحميل محروس في src/main.tsx)."
colors: {
  paper: "#f4f1e8", paper-2: "#ebe6d8", paper-3: "#ded7c6", white: "#fffdf7",
  ink: "#10251f", ink-2: "#244037", muted: "#5e6862", muted-2: "#636e69",
  line: "rgba(16,37,31,.085)", line-strong: "rgba(16,37,31,.16)", moss: "#2f7d65", moss-dark: "#205d4b",
  moss-text: "#276b56", mint: "#dfeee7", sky: "#5e79e6", sky-soft: "#e8ecfb",
  sky-ink: "#2f43a8", amber: "#e0a04b", amber-soft: "#f7ead5", amber-ink: "#8a5d16",
  rose: "#e46f61", rose-soft: "#f9e4df", rose-ink: "#8c2f26", rose-badge: "#c4493a",
  violet: "#8c6fe0", violet-soft: "#eee9fb", violet-ink: "#5b45a0", ink-bg: "#10251f",
  on-ink: "#fffdf7", on-accent: "#fff", hilite: "#fff", cream-tile: "#f1ecdd",
  chart-ink: "#0f2a24", brass: "#e0a04b"
}
colors-dark: {
  paper: "#14130f", paper-2: "#1b1a15", paper-3: "#2a2820", white: "#1f1e19",
  ink: "#ece8dc", ink-2: "#d2cdbf", muted: "#aaa596", muted-2: "#a29d8f",
  line: "rgba(236,232,220,.09)", line-strong: "rgba(236,232,220,.18)", moss: "#3f9a7d", moss-dark: "#86cdb0",
  moss-text: "#86cdb0", mint: "#1c362d", sky: "#7d93ee", sky-soft: "#1f2643",
  sky-ink: "#b0bdf6", amber: "#e0a04b", amber-soft: "#3a2c17", amber-ink: "#ecc07e",
  rose: "#e46f61", rose-soft: "#3c1f1b", rose-ink: "#f3a79c", rose-badge: "#f08a7d",
  violet: "#a28ae8", violet-soft: "#29233d", violet-ink: "#c7b7f3", ink-bg: "#24493d",
  on-ink: "#fffdf7", on-accent: "#0d1f19", hilite: "#2a2820", cream-tile: "#211f1a"
}
typography:
  display: { family: "\"Cairo\",\"Segoe UI\",Tahoma,sans-serif", weights: "200–1000 (variable)" }
  latin: { family: "\"Plus Jakarta Sans\",\"Cairo\",\"Segoe UI\",sans-serif", weights: "400–800 (variable)", letter-spacing: "-.018em" }
  text-face: "system-ui, -apple-system, \"SF Arabic\", \"Segoe UI\", \"Noto Sans Arabic\", \"Geeza Pro\", Tahoma, sans-serif"
  body: { size: "var(--fs-body)", line-height: 1.6 }
  scale: { fs-xs: "13px", fs-sm: "14px", fs-body: "15px", fs-md: "16px", fs-lead: "18px" }
  page-title: { size: "clamp(24px,2.4vw,35px)", weight: 700, line-height: 1.08 }
rounded: {
  r-xs: "6px", r-sm: "10px", r-md: "14px", r-lg: "20px",
  r-xl: "28px", r-pill: "999px"
}
spacing: {
  rail-width: "82px", topbar-height: "76px", topbar-height-900: "68px", content-max: "1540px",
  content-padding: "28px 34px 70px", grid-gap: "16px", touch: "44px"
}
motion: {
  m-ease: "cubic-bezier(.2, .7, .2, 1)", m-fast: "120ms", m-base: "180ms", m-slow: "260ms",
  m-step: "40ms", ease: "cubic-bezier(.22,.78,.24,1)", ease-soft: "cubic-bezier(.2,.7,.2,1)"
}
---

# DESIGN.md — نهج (NAHJ)

> نظام التصميم البصري لنهج، مكتوباً ليقرأه إنسانٌ ووكيلٌ ذكيّ معاً.
> **كل قيمةٍ هنا مقيسةٌ من الشيفرة نفسها** (`src/index.css` و`src/visual-wave.css` و`src/elevation.css` و`src/motion.css` و`src/visual-polish-2026-12.css` و`src/design/signature.css`)،
> لا مقترحةً ولا مؤلَّفة. إن اختلف هذا الملف عن الشيفرة فالشيفرة هي الحق، ويُصحَّح هذا الملف — لا العكس.
>
> الصيغة على مواصفة `DESIGN.md` (Google Stitch). هذا الملف يحلّ محلّ `DESIGN_SYSTEM.md` ويضمّ محتواه كله.

---

## ١) الجوّ البصري والفلسفة

**North Star:** نهج ليس Dashboard ولا CRM. الواجهة تُقرأ كـ **خريطة تشغيل حيّة**: مسارات، مدارات، عقد، إشارات، مراحل تخرّج، وأثر قابل للتدقيق. العالم ورقٌ دافئ (`#f4f1e8`) وحبرٌ أخضر داكن (`#10251f`).

**القاعدة البصرية:**

1. **الإنفوجرافيك أولاً:** إن أمكن شرح الحالة بمسار/مدار/نسبة/مقارنة فلا تستعمل فقرة.
2. **الأيقونة ثانياً:** رمز واحد واضح أفضل من عنوان طويل.
3. **النص آخراً:** النص للقرار أو الاستثناء أو التفسير فقط.
4. **لا بطاقات متكررة بلا معنى:** كل سطح له تركيب بصري يناسب وظيفته.
5. **لا زخرفة AI نمطية:** لا روبوتات كرتونية، لا نيون، لا نجوم عشوائية، ولا gradients صاخبة.

**اللغة البصرية حسب السطح:**

| السطح | الاستعارة | المعنى |
|---|---|---|
| Today | Operational Atlas | Company Brain في المنتصف ومسارات حيّة حوله |
| Learn | Signal Radar | كل اكتشاف إشارة لها دليل ومقارنة |
| Teach | Teaching Stage | جلسة مصرّح بها، مصادر تدور حول عملية تتعلّم |
| Skills | Autonomy Runway | كل Skill تتقدّم من Observe إلى Autopilot |
| Practice | Graduation Track | Practice ثم Shadow ثم Approval |
| Work | Work River | المعاملة تتحرّك في مسار بصري لا جدول تقليدي |
| Connections | Constellation | الأنظمة تدور حول العقل التشغيلي |
| Impact | Outcome Halo | الوقت والعمل والموثوقية أبطال الصفحة |
| Control | Governance Shield | الحواجز والصلاحيات تُقرأ بصرياً قبل النص |
| Audit | Evidence Timeline | أثر متسلسل: actor + policy + provenance |

**الهوية:** علامة نهج مسار يبدأ من نقطة، يمرّ بعقدة معرفة، ويتفرّع إلى تنفيذ. لا تُعاد رسمها يدوياً خارج `src/components/Brand.tsx` وSplash المطابق في `index.html`.

---

## ٢) لوحة الألوان وأدوارها

رموز النهار في `:root` (`src/index.css:11-24`، وتكملتها `:1130` و`:1528`). رموز الليل «وضع الحبر» في `:root[data-theme="dark"]` (`src/visual-wave.css:8-24`). `data-theme` يوضع دائماً (`light` أو `dark`) قبل أول رسم. **لا تكتب لوناً حرفياً في مكوّن؛ استعمل الرمز.**

### النهار (`:root`)

| الرمز | القيمة | الدور |
|---|---|---|
| `--paper` | `#f4f1e8` | Paper: العالم الأساسي (وهو `theme-color`) |
| `--paper-2` / `--paper-3` | `#ebe6d8` / `#ded7c6` | درجتا ورق أعمق |
| `--white` | `#fffdf7` | السطح المرتفع (لا أبيض صريح) |
| `--ink` / `--ink-2` | `#10251f` / `#244037` | Ink: القرار والعمق / نص ثانٍ |
| `--muted` / `--muted-2` | `#5e6862` / `#636e69` | النص الثانوي / placeholder |
| `--line` / `--line-strong` | `rgba(16,37,31,.085)` / `rgba(16,37,31,.16)` | الحدّ الشعري / الأقوى |
| `--moss` / `--moss-dark` / `--mint` | `#2f7d65` / `#205d4b` / `#dfeee7` | Moss: تعلّم/صحة/اعتماد |
| `--sky` / `--sky-soft` | `#5e79e6` / `#e8ecfb` | Sky: نظام/بيانات/اتصال |
| `--amber` / `--amber-soft` | `#e0a04b` / `#f7ead5` | Amber: سؤال/تنبيه/عدم حسم |
| `--rose` / `--rose-soft` | `#e46f61` / `#f9e4df` | Rose: خطر/إيقاف/قرار حساس فقط |
| `--violet` / `--violet-soft` | `#8c6fe0` / `#eee9fb` | Violet: إنسان/خبرة/استلام بشري |
| `--moss-text` / `--sky-ink` / `--amber-ink` / `--rose-ink` / `--violet-ink` | `#276b56` / `#2f43a8` / `#8a5d16` / `#8c2f26` / `#5b45a0` | درجات **النص** لكل لون (تباين AA على الورق) |
| `--rose-badge` | `#c4493a` | خلفية شارة الخطر |
| `--ink-bg` | `#10251f` | تعبئة الزر الأساسي والعنصر النشط |
| `--on-ink` / `--on-accent` | `#fffdf7` / `#fff` | نص فوق الحبر / فوق الطحلب والوردي |
| `--hilite` | `#fff` | إضاءة |
| `--cream-tile` / `--cream-edge` | `#f1ecdd` / `rgba(16,37,31,.07)` | بلاطة كريمية وحدّها |
| `--chart-ink` / `--chart-ink-2` | `#0f2a24` / `#16382f` | أرضية الرسوم وشريط الجوال الداكن (`src/elevation.css:10-19`) |
| `--chart-text` / `--chart-text-strong` | `#cfe0d8` / `#fffdf7` | نصّ الرسوم |
| `--brass` | `#e0a04b` | خط المؤشّر النحاسي |

### الليل (`:root[data-theme="dark"]`)

| الرمز | القيمة | الدور |
|---|---|---|
| `--paper` | `#14130f` | حبر دافئ لا أسود (وهو `theme-color`) |
| `--paper-2` / `--paper-3` | `#1b1a15` / `#2a2820` | درجتان أرفع |
| `--white` | `#1f1e19` | السطح المرتفع |
| `--ink` / `--ink-2` | `#ece8dc` / `#d2cdbf` | النص الأساسي / الثاني |
| `--muted` / `--muted-2` | `#aaa596` / `#a29d8f` | الثانوي |
| `--line` / `--line-strong` | `rgba(236,232,220,.09)` / `rgba(236,232,220,.18)` | الحدّ |
| `--moss` / `--moss-dark` / `--mint` | `#3f9a7d` / `#86cdb0` / `#1c362d` | الطحلب — `--moss-dark` لون نص فيُضاء ليلاً |
| `--sky` / `--sky-soft` | `#7d93ee` / `#1f2643` | Sky |
| `--amber` / `--amber-soft` | `#e0a04b` / `#3a2c17` | Amber |
| `--rose` / `--rose-soft` | `#e46f61` / `#3c1f1b` | Rose |
| `--violet` / `--violet-soft` | `#a28ae8` / `#29233d` | Violet |
| `--moss-text` / `--sky-ink` / `--amber-ink` / `--rose-ink` / `--violet-ink` | `#86cdb0` / `#b0bdf6` / `#ecc07e` / `#f3a79c` / `#c7b7f3` | درجات النص |
| `--rose-badge` | `#f08a7d` | شارة الخطر |
| `--ink-bg` | `#24493d` | تعبئة الزر الأساسي |
| `--on-ink` / `--on-accent` | `#fffdf7` / `#0d1f19` | نص فوق الحبر / **حبر داكن** فوق الطحلب والوردي (الأبيض على `#3f9a7d` كان 3.4:1) |
| `--hilite` | `#2a2820` | إضاءة |
| `--cream-tile` / `--cream-edge` | `#211f1a` / `rgba(236,232,220,.07)` | البلاطة |

**قاعدة:** اللون الصافي (`--moss`، `--rose`…) للتعبئة والأيقونة، ودرجة `-ink` / `-text` للنص، ودرجة `-soft` للخلفية. ولا يُستعمل اللون وحده لشرح الحالة.

### ألوان مفروضة من خارج نهج: زرّا أبل وقوقل

زرّا «الدخول بحساب أبل/قوقل» وعلامتاهما (`src/components/LinkedSignIn.tsx`) بألوان تشترطها إرشادات Sign in with Apple وGoogle Identity، فلا تُعاد إلى الطحلب ولا تُعدّ لون هوية ثانياً. معرّفة رموزاً في قسم «حسابٌ واحد» من `src/index.css` وحده:

| الرمز | النهار | الليل |
|---|---|---|
| `--idp-apple-bg` / `--idp-apple-ink` | `#000000` / `#ffffff` | `#ffffff` / `#000000` |
| `--idp-google-bg` / `--idp-google-ink` | `#ffffff` / `#1f1f1f` | `#131314` / `#e3e3e3` |
| `--idp-google-line` | `#747775` | `#8e918f` |

ألوان علامة قوقل الأربعة (`#EA4335` `#4285F4` `#FBBC05` `#34A853`) داخل الشكل نفسه كما تنشره قوقل. شعار نهج لا يُمسّ.

---

## ٣) قواعد الطباعة

| الاستعمال | العائلة | المصدر |
|---|---|---|
| العناوين والأرقام والواجهة | `"Cairo","Segoe UI",Tahoma,sans-serif` (متغيّر 200–1000) | `@font-face` في `src/index.css:5-7`، ملفات `public/fonts/` |
| الواجهة اللاتينية (`[dir="ltr"]`) | `"Plus Jakarta Sans","Cairo","Segoe UI",sans-serif` (متغيّر 400–800) بتباعد `-.018em` | `src/index.css:8-9`، `:26` |
| الفقرات الجارية | `--text-face` = `system-ui, -apple-system, "SF Arabic", "Segoe UI", "Noto Sans Arabic", "Geeza Pro", Tahoma, sans-serif` | `src/visual-polish-2026-12.css:9` |

سلّم ثابت من خمس درجات (`src/index.css:22`):

| الرمز | القيمة | الاستعمال |
|---|---|---|
| `--fs-xs` | `13px` | العناوين الصغيرة والشارات فقط — **الحدّ الأدنى للنص** |
| `--fs-sm` | `14px` | الأزرار والتسميات |
| `--fs-body` | `15px` | النص المقروء (حجم `body`، ارتفاع سطر `1.6`) |
| `--fs-md` | `16px` | الحقول (16 تمنع تكبير iOS) |
| `--fs-lead` | `18px` | الفقرة الافتتاحية |

- عنوان الصفحة `.page-heading h1`: `clamp(24px,2.4vw,35px)`، وزن 700، ارتفاع سطر `1.08`.
- `.eyebrow`: `--fs-xs` وزن 700 بتباعد `.12em` ولون `--moss-text` (micro-label لاتيني).
- **«وضع الوقفة» على iPhone Duo وحده** (`html[data-duo-stand]`، آخر `src/duo-device.css`): ما يُقرأ من بعيد فوق المفصل بـ `28px` (اسم العملية) و`22px` (حالة التسجيل)، ومعاينة قرار الاعتماد بـ `--fs-lead`.
- **العربية لا تُضيَّق:** `letter-spacing:0` على `body`، وقاعدة `:root[dir="rtl"]` في `src/elevation.css:22` تلغي التباعد السالب عن العناوين.
- **RTL أصل:** `start/end` بدل left/right في كل ما يمكن. النص الإنجليزي محصور في micro-labels أو أسماء تقنية معروفة.
- الأيقونات lucide (`src/components/Shell.tsx:4`). لا Emojis داخل واجهة التشغيل.

---

## ٤) تنسيق المكوّنات

قشرة التنقل كلها في `src/components/Shell.tsx`:

**السكّة `aside.desktop-rail`:** لوحة زجاجية عائمة بعرض 208px، تبعد 12px عن الحواف. لونها من `--white` وظلّها من `--moss-dark`. مؤشّر `dm-ind` يرافق الوجهة الحالية ويستعرض الوجهة عند المرور أو التركيز. تبقى كل الأسماء والعدادات في أماكنها.

**الترويسة `header.topbar`:** لاصقة بارتفاع 76px (68px عند ≤900px)، بزجاج من `--white` وغباش 24px وحدّ خفيف. تبقى أدوات المؤسسة والبحث والمظهر واللغة والتنبيهات والخروج في مواقعها.

**الشريط السفلي `nav.mobile-dock`:** كبسولة زجاجية عائمة فوق المنطقة الآمنة. يظهر اسم الوجهة الحالية وحده بصرياً، وتبقى الأسماء متاحة لقارئ الشاشة. «المزيد» يفتح `.mobile-sheet` بكل الوجهات. تتحرك العدسة مع الاختيار ويتنحّى الشريط عند ظهور لوحة المفاتيح. قواعد Duo والقشرة الأصلية تبقى مستقلة.

**منتقي المظهر** (`src/components/wave/InkToggle.tsx`): ثلاثة خيارات «تلقائي / نهاري / ليلي» (أيقونات `Monitor` / `Sun` / `Moon`). صورتان: `ThemePicker` مقسَّم `.theme-picker` في شاشة الدخول، و`InkToggle` زر `.top-icon.ink-toggle` في الترويسة يفتح `.ink-pop.surface-strong`. المفتاح `nahj-theme` (`src/lib/themeBoot.ts:17`).

**زر الإيقاف الطارئ `.emergency-fab`:** ثابت على الجوال، ارتفاع 52px، `--r-lg`. هادئ في الحالة العادية (`src/design/signature.css:8-11`) وأحمر مصمت `--rose` حين يكون الطيّار الآلي موقوفاً (`.paused`).

**الأزرار:** `.btn-primary` — حشو `11px 16px`، `--r-md`، خلفية `--ink-bg`، `--fs-sm` وزن 700، ظلّ `0 12px 28px rgba(16,37,31,.16)`؛ التمرير يرفعه 1px. `.btn-secondary` — حشو `10px 14px`، حدّ `--line`، خلفية `--white`، نص `--ink`.
**السطح:** بطاقات المحتوى مصمتة بـ`--white` وظلّ `--shadow-1`؛ الزجاج للترويسة والسكّة والكبسولة والقوائم. اللوحات الكبرى مثل `.brain-hero` و`.learn-radar` و`.teach-stage` تستخدم `--r-xl`.
**النافذة `.approval-sheet`:** عرض `min(100%,540px)`، `--r-xl`، `--white`، ظلّ `0 40px 100px rgba(16,37,31,.24)`؛ ستارتها `.modal-backdrop` `rgba(8,20,16,.26)` مع `blur(8px)`.
**الإشعار `.toast`:** `--ink-bg` بنص أبيض، `--r-md`، `--fs-xs` وزن 700.
**التركيز والحقول:** حدّ أدنى للمس 44px مفروض في `src/design/signature.css` على الحقول و`.top-icon` و`.command-search`.

**الزجاج:** السكّة والترويسة والكبسولة بتمويه 24px؛ القوائم والنوافذ تحتفظ بوصفاتها. يصبح الزجاج معتماً عند تفضيل تقليل الشفافية أو زيادة التباين.

---

## ٥) مبادئ التخطيط

- **القشرة:** `.shell-body` يحجز 232px للسكّة العائمة على سطح المكتب؛ `.content-stage` أقصاه 1540px. حشو الهاتف السفلي يترك مساحة للكبسولة.
- **الشبكات:** كل سطح شبكة من عمودين غير متساويين بفجوة **16px** (مثل `.hero-grid` = `minmax(0,1.55fr) minmax(260px,.45fr)`)، وتنهار إلى عمود عند ≤1180px.
- **نصف القطر ست درجات** (`src/index.css:21`): `--r-xs` 6px · `--r-sm` 10px · `--r-md` 14px (الأزرار والحقول) · `--r-lg` 20px (الشريط، بطاقة الدخول) · `--r-xl` 28px (اللوحات والنوافذ) · `--r-pill` 999px.
- **الخلفية المحيطة `.ambient-canvas`:** تدرّج ورقي ثابت؛ شبكة ورق الرسم خلف الشاشات أُلغيت في `src/design/signature.css:4` («سطح واحد هادئ»).
- **ترتيب التحميل** في `src/main.tsx` يحرسه `duoLayout.test.ts`؛ `design/signature.css` يبقى آخراً.

---

## ٦) العمق والارتفاع

| الرمز | النهار | الليل |
|---|---|---|
| `--shadow-1` | `0 1px 0 rgba(255,255,255,.9) inset,0 10px 30px rgba(20,39,31,.045),0 1px 2px rgba(20,39,31,.035)` | `0 1px 0 rgba(255,255,255,.03) inset,0 10px 30px rgba(0,0,0,.28),0 1px 2px rgba(0,0,0,.3)` |
| `--shadow-2` | `0 1px 0 rgba(255,255,255,.9) inset,0 26px 70px rgba(20,39,31,.09),0 2px 8px rgba(20,39,31,.045)` | `0 1px 0 rgba(255,255,255,.04) inset,0 26px 70px rgba(0,0,0,.42),0 2px 8px rgba(0,0,0,.3)` |

`--shadow-1` للسطوح، `--shadow-2` للشريط السفلي والطبقات العائمة. كل ظلّ يحمل حافة علوية مضيئة `inset`.

**طبقات z:** الترويسة 45 · السكّة 60 · الشريط السفلي 80 · زر الطوارئ 95 · النافذة 120 · الإشعار 150.

---

## ٧) افعل ولا تفعل

**افعل**

- استعمل `--fs-*` و`--r-*` و`--shadow-*` و`--m-*` وحدها.
- استعمل درجة `-ink` / `-text` لنصّ ملوّن، و`--on-accent` لنصّ فوق تعبئة ملوّنة.
- اجعل الحركة الجديدة `transform` و`opacity` فقط، 120–300ms، مرة واحدة، داخل `prefers-reduced-motion: no-preference` (`src/motion.css`).
- أضف قواعد Duo في `src/duo-device.css` وحده (علامات `data-device` / `data-shell` / `data-widget-side`).
- أرفق كل إجراء حساس بـ provenance / policy / audit.

**لا تفعل** (الممنوعات)

- ❌ Dark SaaS template كهوية أساسية: الورق هو الأصل و«الليلي» وضع، لا هوية.
- ❌ 20 بطاقة متشابهة في صفحة واحدة.
- ❌ Emojis داخل واجهة التشغيل.
- ❌ نصوص طويلة حيث يمكن رسم المعنى.
- ❌ استعمال اللون وحده لشرح الحالة.
- ❌ أي إجراء حساس بلا provenance / policy / audit.
- ❌ حركة مستمرة داخل صفحات القرار الحساسة. مسارات Company Brain وحدها تتحرّك باستمرار وببطء شديد، وTeach Mode يعطي نبضاً أثناء الالتقاط فقط؛ والإيقاف (`:root[data-autopilot-paused]`) يوقفها كلها.
- ❌ نص أصغر من 13px.
- ❌ تضييق حروف العربية بـ `letter-spacing` سالب.
- ❌ رسم العلامة خارج `src/components/Brand.tsx`.

---

## ٨) السلوك التجاوبيّ

- **≤1180px:** الترويسة تضيق وشبكات السطوح تصير عموداً.
- **≤900px:** تختفي السكّة والبحث، الترويسة 68px بحشو 16px، ويظهر `mobile-dock` وزر الطوارئ.
- **≤620px:** رأس الصفحة عمودي والزر الأساسي بعرض كامل.
- **iPhone Duo:** `src/duo.css` و`src/duo-adaptive.css` (وضع الكتاب بكعب `--spine: 32px`) و`src/duo-device.css` (كبسولة زجاجية `--duo-glass` بزاوية 29px تحت الساعة داخل التطبيق).
- `prefers-reduced-motion: reduce`: كل `animation` تُضغط إلى `.001ms` وتتوقف المسارات، وانتقالات الرسم تُظهر حالتها النهائية فوراً (`src/index.css:84-86`).
- أهداف اللمس 44px (`src/design/signature.css`).
- `body` بحدّ أدنى `min-width:320px`.

---

## ٩) دليل الوكيل الذكيّ

انسخ الكتلة التالية إلى أيّ وكيلٍ يولّد واجهةً لنهج:

```
الهوية: خريطة تشغيل حيّة عربية RTL (لا Dashboard)، ورق دافئ وحبر أخضر، CSS عادي. إنفوجرافيك ثم أيقونة ثم نص.
النهار: ورق #f4f1e8 / #ebe6d8 · سطح #fffdf7 · حبر #10251f · ثانوي #5e6862 · حدّ rgba(16,37,31,.085)
الليل: ورق #14130f / #1b1a15 · سطح #1f1e19 · حبر #ece8dc · ثانوي #aaa596 · حدّ rgba(236,232,220,.09)
الأدوار: Moss #2f7d65 تعلّم/اعتماد · Sky #5e79e6 نظام/بيانات · Amber #e0a04b تنبيه · Rose #e46f61 خطر فقط · Violet #8c6fe0 إنسان
نص ملوّن نهاراً: #276b56 · #2f43a8 · #8a5d16 · #8c2f26 · #5b45a0 — ليلاً: #86cdb0 · #b0bdf6 · #ecc07e · #f3a79c · #c7b7f3
الزر الأساسي --ink-bg #10251f (ليلاً #24493d) بنص أبيض، --r-md، 14px وزن 700
العناوين والأرقام Cairo · اللاتيني Plus Jakarta Sans · الفقرات --text-face (خط النظام العربي)
السلّم --fs-xs/sm/body/md/lead = 13/14/15/16/18px · لا نص تحت 13px
نصف القطر --r-xs…xl = 6/10/14/20/28px · --r-pill 999px
القشرة: سكّة 82px + ترويسة 76px + mobile-dock تحت 900px (Shell.tsx) · المحتوى أقصاه 1540px · الفجوة 16px
الحركة --m-ease cubic-bezier(.2,.7,.2,1) بمدد 120/180/260ms، transform وopacity فقط
المظهر: html[data-theme] = light/dark · المنتقي تلقائي/نهاري/ليلي (wave/InkToggle.tsx)
لا Emojis · لا نيون ولا نجوم · اللون ليس وحده دليل الحالة · كل إجراء حساس معه provenance/policy/audit
```

**أسئلة يجب أن يجيب عنها الوكيل بنعم قبل التسليم:**

1. هل للسطح تركيب بصري يناسب وظيفته، لا شبكة بطاقات متشابهة؟
2. هل كل لون من رمز، والنص الملوّن من درجة `-ink` / `-text`؟
3. هل فُحصت الشاشة في «نهاري» و«ليلي»؟
4. هل كل مقاس من `--fs-*` (≥13px) وكل زاوية من `--r-*`؟
5. هل الحركة داخل `no-preference` وبرموز `--m-*`، وبلا حركة مستمرة في صفحة قرار؟
6. هل يبقى آخر المحتوى ظاهراً فوق `mobile-dock` وزر الطوارئ؟
7. هل خلت الواجهة من Emojis ومن اللون كدليل وحيد؟

## ١٠) قواعد العائلة (مشتركة بين كل تطبيقات المالك)

هذا القسم واحد حرفياً في كل مستودع. يتغيّر بين التطبيقات اللون والخط والتوقيع البصري فقط؛ هذه القواعد لا تتغيّر.

**الطبقات**

- طبقة واحدة: لا بطاقة داخل بطاقة، ولا خلفيات مسطّرة أو شبكية خلف المحتوى.
- فعل رئيسي واحد في كل شاشة بلون التطبيق؛ بقية الأفعال محايدة.
- لا عناصر عائمة فوق المحتوى. ما يحتاج أن يبقى ظاهراً مكانه شريط التنقل أو الترويسة.
- المحتوى يبدأ في النصف الأعلى من الشاشة الأولى على الجوال؛ الترويسة سطر واحد.

**الزجاج**

- الزجاج لطبقة التنقل وحدها: الشريط السفلي، الترويسة، الورقة السفلية، القوائم. لا زجاج على بطاقات المحتوى ولا فوق نص يُقرأ.
- وصفة واحدة: حيث تُستعمل مكتبة `glisse` فهي المصدر (متغيّراتها `--lg-*`)، وحيث لا تُستعمل يُعاد استعمال وصفة شريط التنقل القائمة. لا وصفات `backdrop-filter` جديدة مكتوبة باليد.
- يصير معتماً مع `prefers-reduced-transparency` و`prefers-contrast: more`.
- مع `glisse` على Android يُطفأ الانكسار (`data-glisse-refraction="off"`) ويبقى الغباش واللون.
- مع `glisse` في صفحة عربية: الشريط يُرسم `dir="ltr"` وتُعكس عناصره، لأن الإصدار 1.0.2 يضع عدسة التحديد من اليسار دائماً.

**المظهر**

- الافتراضي يتبع الجهاز، ومعه منتقٍ بثلاثة خيارات: تلقائي / نهاري / ليلي.
- الوضعان مواطنان متساويان: كل شاشة تُفحص فيهما قبل التسليم.
- لا لون حرفي في مكوّن. كل لون يأتي من رمز دلالي.
- ألوان الحالات بأدوار ثابتة: نجاح، تحذير، معلومة، خطأ، محايد. اللون للحالة لا للزينة.

**الطباعة**

- سلّم خط من ست إلى سبع درجات. لا مقاسات عشوائية خارج السلّم.
- أصغر نص 12px، والنص الثانوي يحقق تباين AA.
- لا تغليظ مزيّف: لا يُطلب وزن غير محمّل فعلاً.

**الحركة**

- ثلاث مدد: 120ms و180ms و260ms، ومنحنى واحد `cubic-bezier(.2,.7,.2,1)`.
- `prefers-reduced-motion` يوقف الانتقالات والحركات معاً.

**اللمس والتجاوب**

- أهداف اللمس 44px فأكثر.
- المناطق الآمنة محترمة في الأعلى والأسفل، ولا تمرير أفقي لجسم الصفحة على 375px.
- RTL أصل: خصائص منطقية (`inset-inline`, `margin-inline`) لا `left`/`right`.
- عربية كاملة: لا عناصر متصفح خام بالإنجليزية (منتقي تاريخ، قوائم، رسائل تحقق).

**الحالات**

- لكل شاشة حالة فراغ وخطأ وتحميل مرسومة: أيقونة وجملة وزر واحد.

**حدود ثابتة**

- الشعار والأيقونة والـ favicon وعلامة شاشة الإطلاق مجمّدة. لا تُغيَّر.
- كل تغيير في الموقع يُستكمل في Apple وGoogle وعلى iPhone Duo (انظر `AGENTS.md`).
- لا تغيّر جماليات قائمة بلا طلب صريح من المالك.
- إن اختلف هذا الملف عن الشيفرة فالشيفرة هي الحق، ويُصحَّح الملف.

## ١١) انجراف معروف

| الموضوع | القيمة (أ) | القيمة (ب) | المعتمد للتوحيد |
|---|---|---|---|
| رمز غير معرّف | `--white` هو رمز السطح (`src/index.css:12`) | `.emergency-fab:not(.paused)` يقرأ `var(--surface,#fff)` (`src/design/signature.css:9`) و`--surface` غير معرّف في أي ملف، فالاحتياط `#fff` يفوز بـ `!important` في الوضعين | `--white`. قاعدة `src/visual-polish-2026-12.css:50-57` (`--white` نهاراً و`--paper-2` ليلاً) هي المقصودة، لكن `signature.css` يُحمَّل آخراً وبـ `!important` فيفوز: زر أبيض `#fff` في «ليلي» أيضاً — بحسب ترتيب التحميل، غير مفحوص في المتصفح |
| لون حرفي للطوارئ | `--rose-ink` `#8c2f26` / `--rose` | `#b42318` و`rgba(180,35,24,.28)` (`src/design/signature.css:9-10`) | رموز `--rose-*` |
| منحنيات الحركة | `--m-ease` `cubic-bezier(.2, .7, .2, 1)` و120/180/260ms (`src/motion.css:11-14`) | `--ease` `cubic-bezier(.22,.78,.24,1)` و`--ease-soft` (`src/index.css:23`) مع مدد `.2s` / `.28s` / `.34s` / `.48s`؛ و`cubic-bezier(.34,1.56,.64,1)` / `(.32,.72,0,1)` (`src/dock-motion.css:8`، `:16`، `:25`)؛ و`(.2,1.4,.4,1)` (`src/visual-wave.css:189`) | `--m-*`: موثّقة «One token set» وتطابق قاعدة العائلة. `--ease-soft` يساوي `--m-ease` قيمةً |
| الحدّ الأدنى للنص | 13px (`--fs-xs`، وتعليق `src/index.css:1`) | `12px` (15 موضعاً، منها `src/duo.css:72`، `:147`، `src/duo-adaptive.css:361`) و`11px` (`src/duo-beauty-3.css:25`، `src/duo-beauty-5.css:46`) | 13px |
| مقاسات حرفية | `--fs-*` (أكثر من 400 استعمال) | `14px` (27)، `13px` (16)، `15px` (11)، `16px` (10)، و22/18/20/19/30/26/24/21/31/25/17px حرفية | رموز `--fs-*`؛ العناوين فوق 18px بلا رمز وتحتاج درجتين (سلّم العائلة 6–7) |
| نصف القطر | `--r-*` (أكثر من 320 استعمالاً) | `29px` (`src/duo-device.css:136`، `:335`)، `24px` (`src/visual-polish-2026-12.css:207`، `:251`)، `999px` حرفي (4) | `--r-xl` (28px) و`--r-pill` |
| خط المتن | `body` = Cairo (`src/index.css:25`) | الفقرات `--text-face` = خط النظام (`src/visual-polish-2026-12.css:9`، `:25`) | `--text-face` للفقرات هو الفائز (ملف لاحق وتخصيص أعلى)، وCairo للعناوين والأرقام — بحسب ترتيب التحميل، غير مفحوص في المتصفح |
| «نهاريّة فقط» | `public/updating.html:22` و`server/updatingPage.test.ts:31`: «نهاريّة فقط كالبرنامج» | البرنامج له وضع ليلي كامل (`src/visual-wave.css:8`) ومنتقٍ ثلاثي | الوضعان مواطنان؛ العبارة قديمة وتُصحَّح مع إعادة التسمية إلى `DESIGN.md` |
| عنصر عائم | قاعدة العائلة: لا عناصر عائمة | `.emergency-fab` ثابت فوق المحتوى (`src/index.css`، `src/design/signature.css:8`) | قرار أمان (إيقاف الطيّار الآلي)؛ موثَّق لا مُزال |
| الزجاج | قاعدة العائلة: التنقل وحده، ومصدره `glisse` | `.surface` زجاجية على بطاقات المحتوى (`src/index.css:34`)، وكل الزجاج `backdrop-filter` باليد | `glisse` للتنقل (غير موجودة في `package.json`) |

## ١٢) الصقل البصري

خط Cairo للواجهة والأرقام؛ تبقى العربية دون تضييق. أطلس العمل ونبض اليوم هما التوقيع البصري القائم، ويستمدان دلالاتهما من البيانات نفسها. بطاقات المحتوى مصمتة، وتظهر دلالة الخطر في النص والأيقونة بدلاً من شريط زخرفي.

## iPhone widgets: blue institutional glass

The Home Screen widgets (`apple/ios/App/Shared/NahjGlanceArt.swift`) have their own palette; approval is a seal that is waiting.
Light / dark: ink `#10213F` / `#F0F3FC`, muted `#3D4F73` / `#B2BEDE`, accent `#2F43A8` / `#B0BDF6`, brass `#7E5412` / `#ECC07E`,
rose `#8C2F26` / `#F3A79C`, glass field `#F4F7FE`→`#D2DEF6` / `#1C2A54`→`#0A1026`. In tinted and clear modes the colours give
way to the system's, and shape and words carry the meaning. No logo is used.
