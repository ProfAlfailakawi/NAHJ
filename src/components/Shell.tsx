import React, { useEffect, useRef, useState } from "react";
import { InkToggle, ThemePicker } from "./wave/InkToggle";
import { useInkTheme } from "../lib/inkTheme";
import { Activity, UserRoundCheck, BarChart3, Bell, BookOpenCheck, BrainCircuit, CircleHelp, Building2, CreditCard, Crown, FlaskConical, HandCoins, GraduationCap, History, Languages, LayoutGrid, LogOut, MessagesSquare, PlugZap, RefreshCw, Search, ShieldCheck, Siren, Sparkles, Users, Workflow } from "lucide-react";
import { BrandLockup, NahjMark } from "./Brand";
import type { Organization, User } from "../types";
import { isAppleNativeShell } from "../lib/platform";
import { publishNativeNav } from "../native/nativeNav";

export type SectionId = "today" | "learn" | "teach" | "skills" | "practice" | "work" | "simulator" | "connections" | "analytics" | "control" | "audit" | "accounts" | "billing" | "owner" | "sectors" | "partners" | "partnerPortal" | "people";

type ShellProps = {
  section: SectionId;
  onSection: (id: SectionId) => void;
  organization: Organization;
  user: User;
  lang: "ar" | "en";
  onToggleLang: () => void;
  alerts: number;
  onAlert: () => void;
  serverLive?: boolean;
  demoEnabled?: boolean;
  demoActive?: boolean;
  demoBusy?: boolean;
  onEnterDemo?: () => void;
  onResetDemo?: () => void;
  onExitDemo?: () => void;
  onSignOut?: () => void;
  /** The emergency pause, as a deliberate top-bar control (it used to float over the content). null = not for this person. */
  emergency?: { paused: boolean; onOpen: () => void } | null;
  /** On a phone the demo strip folds into the account menu: the same controls (sector, reset, exit), in one quiet place. */
  demoControls?: React.ReactNode;
  signingOut?: boolean;
  /** يفتح دليل نهج السريع. كان زرّ المساعدة أيقونةً بلا مُعالج نقر. */
  onHelp?: () => void;
  /** يفتح لوحة الأوامر. كان حقل البحث يَعِد بـ⌘K ولا يفعل شيئاً. */
  onSearch?: () => void;
  /** يُخفي مدخل لوحة المالك عمّن ليس مالكاً — لا يُعرض قفلٌ على باب لا يخصّه. */
  isOwner?: boolean;
  /** شريط حالة الترخيص، يُمرَّر كما هو ليُرسم فوق كل سطح. */
  licenceBanner?: React.ReactNode;
  children: React.ReactNode;
};

const nav: { id: SectionId; ar: string; en: string; icon: React.ElementType; group?: "core"|"operate"|"govern"|"owner" }[] = [
  { id: "today", ar: "اليوم", en: "Today", icon: Activity, group:"core" },
  { id: "learn", ar: "يتعلّم", en: "Learn", icon: Sparkles, group:"core" },
  { id: "teach", ar: "علّم", en: "Teach", icon: GraduationCap, group:"core" },
  { id: "skills", ar: "المهارات", en: "Skills", icon: BrainCircuit, group:"core" },
  { id: "practice", ar: "التدرّب", en: "Practice", icon: BookOpenCheck, group:"operate" },
  { id: "work", ar: "العمل", en: "Work", icon: Workflow, group:"operate" },
  { id: "simulator", ar: "المحادثة", en: "Simulator", icon: MessagesSquare, group:"operate" },
  { id: "connections", ar: "الربط", en: "Connections", icon: PlugZap, group:"operate" },
  { id: "analytics", ar: "الأثر", en: "Impact", icon: BarChart3, group:"govern" },
  { id: "control", ar: "الحوكمة", en: "Control", icon: ShieldCheck, group:"govern" },
  { id: "people", ar: "الأشخاص", en: "People", icon: UserRoundCheck, group:"govern" },
  { id: "audit", ar: "السجل", en: "Audit", icon: History, group:"govern" },
  { id: "accounts", ar: "الحسابات", en: "Accounts", icon: Users, group:"govern" },
  { id: "billing", ar: "الاشتراك", en: "Subscription", icon: CreditCard, group:"govern" },
  { id: "sectors", ar: "النشاط", en: "Sector", icon: Building2, group:"govern" },
  { id: "owner", ar: "لوحة المالك", en: "Owner console", icon: Crown, group:"owner" },
  { id: "partners", ar: "المسوّقون", en: "Partners", icon: HandCoins, group:"owner" },
];

const SHEET_GROUPS: { id: "core"|"operate"|"govern"|"owner"; ar: string; en: string }[] = [
  { id: "core", ar: "العقل", en: "Brain" },
  { id: "operate", ar: "التشغيل", en: "Operate" },
  { id: "govern", ar: "الحوكمة والإدارة", en: "Govern" },
  { id: "owner", ar: "المالك", en: "Owner" },
];

/* الألقاب لا تُعدّ اسماً: «د. هيا ناصر» اسمها الأول «هيا». */
const TITLE_WORDS = /^(د\.?|أ\.?|م\.?|أ\.د\.?|Dr\.?|Mr\.?|Mrs\.?|Ms\.?|Eng\.?)$/i;
function firstName(name: string) {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  return parts.find(part => !TITLE_WORDS.test(part)) || parts[0] || "";
}
function displayInitial(name: string) { return firstName(name).slice(0, 1); }

/** The demo's one control: the «تجريبي» chip opens sector / reset, and carries the exit beside it. */
function DemoChip({ ar, busy, controls, onExit }: { ar: boolean; busy: boolean; controls?: React.ReactNode; onExit?: () => void }) {
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") { setOpen(false); button.current?.focus(); } };
    const onDown = (e: PointerEvent) => { if (wrap.current && !wrap.current.contains(e.target as Node)) setOpen(false); };
    window.addEventListener("keydown", onKey);
    window.addEventListener("pointerdown", onDown);
    return () => { window.removeEventListener("keydown", onKey); window.removeEventListener("pointerdown", onDown); };
  }, [open]);
  const about = ar ? "بيئة تجريبية معزولة — بيانات اصطناعية" : "Isolated demo environment — synthetic data";
  const exit = ar ? "خروج من العرض" : "Exit demo";
  return (
    <div className="demo-menu" ref={wrap}>
      <div className="demo-chip">
        <button ref={button} type="button" className="demo-chip-toggle" onClick={() => setOpen(v => !v)} aria-expanded={open} aria-haspopup="dialog" aria-label={about} title={about}>
          <FlaskConical aria-hidden="true"/><span>{ar ? "تجريبي" : "Demo"}</span>
        </button>
        {onExit && <button type="button" className="demo-chip-exit" onClick={onExit} disabled={busy} aria-label={exit} title={exit}><LogOut aria-hidden="true"/></button>}
      </div>
      {open && controls && <div className="ink-pop surface-strong demo-menu-pop" role="dialog" aria-label={about}>{controls}</div>}
    </div>
  );
}

/**
 * The phone's one account menu (the avatar): appearance, language and sign-out. The demo's controls live in its own chip.
 * On a phone these used to be five icons and a strip of controls above every page; now the top bar is the brand,
 * the emergency control, the bell and this. Wider screens keep their own controls and never show it.
 */
function PhoneMenu({ ar, user, organization, onToggleLang, onSignOut, signingOut, demoActive }: {
  ar: boolean; user: User; organization: Organization; onToggleLang: () => void; onSignOut?: () => void; signingOut: boolean;
  demoActive: boolean;
}) {
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const pop = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    // Focus moves into the dialog on open (its first control), and back to the avatar on Escape.
    pop.current?.querySelector<HTMLElement>("select, button, [tabindex]:not([tabindex='-1'])")?.focus();
    const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") { setOpen(false); button.current?.focus(); } };
    const onDown = (e: PointerEvent) => { if (wrap.current && !wrap.current.contains(e.target as Node)) setOpen(false); };
    window.addEventListener("keydown", onKey);
    window.addEventListener("pointerdown", onDown);
    return () => { window.removeEventListener("keydown", onKey); window.removeEventListener("pointerdown", onDown); };
  }, [open]);
  return (
    <div className="phone-menu" ref={wrap}>
      <button ref={button} type="button" className="phone-menu-btn" onClick={() => setOpen(v => !v)} aria-expanded={open} aria-haspopup="dialog"
        aria-label={ar ? `الحساب والإعدادات — ${user.name}` : `Account and settings — ${user.name}`}>
        {displayInitial(user.name)}
      </button>
      {open && (
        <div ref={pop} className="ink-pop surface-strong phone-menu-pop" role="dialog" aria-label={ar ? "الحساب والإعدادات" : "Account and settings"}>
          <div className="phone-menu-who"><strong>{user.name}</strong><small>{[user.department, ar ? organization.name : organization.nameEn].filter(Boolean).join(" · ")}</small></div>
          <ThemePicker ar={ar}/>
          <button type="button" className="phone-menu-row" onClick={() => { onToggleLang(); setOpen(false); }}><Languages aria-hidden="true"/><span>{ar ? "English" : "العربية"}</span></button>
          {!demoActive && onSignOut && <button type="button" className="phone-menu-row" onClick={onSignOut} disabled={signingOut}><LogOut aria-hidden="true"/><span>{ar ? "تسجيل الخروج" : "Sign out"}</span></button>}
        </div>
      )}
    </div>
  );
}

export function Shell({
  section, onSection, organization, user, lang, onToggleLang, alerts, onAlert, serverLive = false,
  demoEnabled = false, demoActive = false, demoBusy = false, onEnterDemo, onResetDemo, onExitDemo,
  onSignOut, signingOut = false, isOwner = false, licenceBanner, onHelp, onSearch, children, emergency = null, demoControls,
}: ShellProps) {
  const ar = lang === "ar";
  /* مدخل المالك يُحذف من القائمة لا يُعطَّل: قائمةٌ فيها بابٌ مقفل تدعو إلى طرقه. */
  /*
   * المسوّق لا يرى شريط التنقّل أصلاً — لوحته سطحٌ واحد. وما عداه يُخفى مدخل
   * المالك عمّن ليس مالكاً: قائمةٌ فيها بابٌ مقفل تدعو إلى طرقه.
   */
  const ownerOnly = new Set<SectionId>(["owner", "partners"]);
  /* في العرض التجريبي تظهر معاينةٌ مُختلَقة للقراءة فقط، لا اللوحة الحقيقية. */
  /* داخل تطبيق iOS لا أسعار ولا باقات ولا شراء: يُحذف الاشتراك ولوحة المالك والمسوّقون من القائمة. */
  const appleShell = isAppleNativeShell();
  const visibleNav = nav.filter(item => (!ownerOnly.has(item.id) || isOwner) && !(appleShell && (item.id === "billing" || item.id === "owner" || item.id === "partners")));
  let lastGroup: string | undefined;
  /*
   * على الهاتف: كان الشريط السفلي يقصّ القائمة عند ثمانية مداخل، فالحوكمة
   * والسجلّ والحسابات والاشتراك ولوحة المالك لا تُبلَغ من الهاتف إطلاقاً.
   * صار الشريط أربعة مداخل أساسية وزرّ «المزيد» يفتح كل الأقسام بأسمائها.
   */
  const [moreOpen, setMoreOpen] = useState(false);
  const dockItems = visibleNav.slice(0, 4); /* أربعة مداخل + «المزيد»: ستة أزرار كانت تُزاحم أسماء «المهارات» و«التدرّب» في عرض 390px. */
  const moreActive = !dockItems.some(item => item.id === section);
  const go = (id: SectionId) => { setMoreOpen(false); onSection(id); };
  /* تطبيق Apple (NativeShell.swift): الأقسام نفسها بمجموعاتها شريطَ تبويبات أصليًّا وشريطًا جانبيًّا؛ الاختيار ينادي onSection نفسها. */
  const { pref: themePref } = useInkTheme();
  const navKey = visibleNav.map(item => item.id).join(",");
  const onSectionRef = React.useRef(onSection); onSectionRef.current = onSection;
  const onSearchRef = React.useRef(onSearch); onSearchRef.current = onSearch;
  const onHelpRef = React.useRef(onHelp); onHelpRef.current = onHelp;
  React.useEffect(() => {
    const SYM: Partial<Record<SectionId, string>> = { today: "waveform.path.ecg", learn: "sparkles", teach: "graduationcap", skills: "brain", practice: "book", work: "point.3.connected.trianglepath.dotted", simulator: "bubble.left.and.bubble.right", connections: "powerplug", analytics: "chart.bar", control: "checkmark.shield", people: "person.crop.circle.badge.checkmark", audit: "clock.arrow.circlepath", accounts: "person.2", billing: "creditcard", sectors: "building.2", owner: "crown", partners: "hands.sparkles" };
    const tabs = new Set(visibleNav.slice(0, 4).map(item => item.id));
    publishNativeNav(
      { items: visibleNav.map(item => ({ id: item.id, label: ar ? item.ar : item.en, symbol: SYM[item.id] ?? "circle", tab: tabs.has(item.id), group: tabs.has(item.id) ? undefined : (() => { const g = SHEET_GROUPS.find(x => x.id === item.group); return g ? (ar ? g.ar : g.en) : undefined; })() })), active: section, themePref, search: Boolean(onSearch), guide: Boolean(onHelp) },
      { open: id => onSectionRef.current(id as SectionId), search: () => onSearchRef.current?.(), help: () => onHelpRef.current?.(), account: () => onSectionRef.current("accounts") },
    );
    return () => publishNativeNav(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [navKey, section, ar, Boolean(onSearch), Boolean(onHelp), themePref]);
  /*
   * الشريط السفلي العائم يغطي ما تحته (زر المتابعة، حقل الإدخال، «حذف»). فيتوارى مع التمرير إلى
   * الأسفل ويعود مع أول تمريرٍ إلى الأعلى أو عند الوصول إلى رأس الصفحة — فلا يحجب زراً أبداً.
   */
  React.useEffect(() => {
    let last = window.scrollY;
    let ticking = false;
    const apply = () => {
      ticking = false;
      const dock = document.querySelector<HTMLElement>(".mobile-dock");
      if (!dock) return;
      const y = window.scrollY;
      const delta = y - last;
      if (Math.abs(delta) < 8) return;
      dock.classList.toggle("dock-away", delta > 0 && y > 80);
      last = y;
    };
    const onScroll = () => { if (!ticking) { ticking = true; window.requestAnimationFrame(apply); } };
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);
  React.useEffect(() => { document.querySelector(".mobile-dock")?.classList.remove("dock-away"); }, [section]);
  /*
   * وعند فتح «علّم» و«المحادثة» لا تمرير بعد: يتنحّى الشريط ما دام صفّ الكتابة (`data-dock-clear`)
   * في الشريحة التي يقف فيها، ويعود متى غادرها. للهاتف وحده؛ الدوو له عموده.
   */
  React.useEffect(() => {
    const main = document.getElementById("main-content");
    if (!main || typeof IntersectionObserver === "undefined") return;
    let io: IntersectionObserver | null = null;
    let watched: Element | null = null;
    const clear = (on: boolean) => document.querySelector(".mobile-dock")?.classList.toggle("dock-clear", on);
    const watch = (force = false) => {
      const row = main.querySelector("[data-dock-clear]");
      if (row === watched && !force) return;
      io?.disconnect(); io = null; watched = row; clear(false);
      if (!row) return;
      io = new IntersectionObserver(entries => clear(entries[entries.length - 1].isIntersecting), { rootMargin: `-${Math.max(0, window.innerHeight - 84)}px 0px 0px 0px` });
      io.observe(row);
    };
    watch();
    const onResize = () => watch(true);
    const mo = new MutationObserver(() => watch());
    mo.observe(main, { childList: true, subtree: true });
    window.addEventListener("resize", onResize);
    return () => { mo.disconnect(); io?.disconnect(); window.removeEventListener("resize", onResize); clear(false); };
  }, [section]);
  React.useEffect(() => {
    if (!moreOpen) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") setMoreOpen(false); };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [moreOpen]);
  return (
    <div className="app-shell" dir={ar ? "rtl" : "ltr"}>
      {/*
        تخطٍّ إلى المحتوى (WCAG 2.4.1): أول ما يبلغه زرّ Tab. بدونه يمرّ مستخدم لوحة المفاتيح
        وقارئ الشاشة على قرابة عشرين زرّاً في الشريط والرأس قبل أي شاشة. يُركّز المحتوى ولا يغيّر
        عنوان الصفحة (لا `#` يبقى في الرابط).
      */}
      <a href="#main-content" className="skip-link" onClick={event => { event.preventDefault(); document.getElementById("main-content")?.focus(); }}>
        {ar ? "تخطَّ إلى المحتوى" : "Skip to content"}
      </a>
      <div className="ambient-canvas" aria-hidden="true"/>
      <aside className="desktop-rail">
        <div className="rail-brand"><NahjMark size={48}/><span className="rail-brand-name">{ar ? "نهج" : "NAHJ"}</span></div>
        <nav className="rail-nav" aria-label={ar ? "الأقسام" : "Sections"}>
          {visibleNav.map(({ id, ar: a, en, icon: Icon, group }) => {
            const divider = lastGroup && group !== lastGroup;
            lastGroup = group;
            return (
              <React.Fragment key={id}>
                {divider && <div className="rail-divider"/>}
                <div className="nav-item-wrap">
                  <button type="button" className={`nav-icon ${section === id ? "active" : ""}`} onClick={() => onSection(id)} aria-label={ar ? a : en} aria-current={section === id ? "page" : undefined}>
                    <Icon aria-hidden="true"/>
                    {/* الاسم ظاهرٌ بجوار الأيقونة: كان في تلميحٍ لا يظهر إلا بمرور الفأرة،
                        فمن لا يعرف الأيقونات لا يعرف أين يذهب. */}
                    <span className="nav-label">{ar ? a : en}</span>
                    {id === "learn" && alerts > 0 && <i className="nav-signal"/>}
                  </button>
                  <span className="nav-tooltip" aria-hidden="true">{ar ? a : en}</span>
                </div>
              </React.Fragment>
            );
          })}
        </nav>
        {/* كان هذا الزرّ بلا مُعالج نقر — أيقونةٌ تُرى ولا تفعل. */}
        <button className="nav-icon rail-help" onClick={onHelp} aria-label={ar?"دليل سريع":"Quick guide"} title={ar?"دليل سريع":"Quick guide"}><CircleHelp/><span className="nav-label">{ar?"دليل سريع":"Quick guide"}</span></button>
      </aside>

      <div className="shell-body">
        <header className="topbar">
          <div className="topbar-org">
            <div className="lg:hidden"><BrandLockup compact/></div>
            <div className="hidden lg:flex items-center gap-3 min-w-0">
              <div className="org-glyph"><BrainCircuit/></div>
              <div className="min-w-0">
                <div className="org-name">{ar ? organization.name : organization.nameEn}</div>
                <div className="org-meta flex items-center gap-2">
                  <span className={`live-dot ${demoActive ? "demo" : serverLive ? "on" : "demo"}`}/>
                  <span>{demoActive ? (ar?"صندوق معزول":"Isolated sandbox") : serverLive ? (ar?"المحرك متصل":"Engine live") : (ar?"وضع العرض":"Demo mode")}</span>
                  {/* الوسم يذكر مصدر الحقيقة كما هو: مخزن المحرّك المحلي. وكان يقول
                      «Firebase: <اسم المشروع>» دائماً — يزعم وصلاً سحابياً ترفضه قواعد
                      الأمان أصلاً، ويكشف اسم مشروعٍ داخلي أمام من يُعرض عليه المنتج.
                      وتفصيل حالة المرآة السحابية في شاشة الربط، مقروءاً من حالتها. */}
                  <span className={`org-pill ${demoActive ? "is-demo" : "is-live"} hidden sm:inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full text-[13px] font-medium border`}>
                    <span className={`w-1.5 h-1.5 rounded-full ${demoActive ? "bg-amber-400" : "bg-emerald-400"}`}></span>
                    {demoActive ? (ar?"بلا اتصال بأي قاعدة بيانات":"No database connection") : (ar?"مخزن المحرّك المحلي":"Local engine store")}
                  </span>
                </div>
              </div>
            </div>
          </div>
          {/*
            * كان حقلَ إدخالٍ حقيقياً يُكتب فيه فلا يبحث، ويحمل «⌘K» ولا يستجيب
            * للاختصار. وهذا أسوأ من غيابه: يَعِد بقدرة غير موجودة فيجرّبها من
            * يُعرض عليه المنتج. صار زرّاً يفتح لوحة الأوامر فعلاً.
          */}
          <button type="button" className="command-search" onClick={onSearch}
            aria-label={ar ? "ابحث في عقل المؤسسة" : "Search the company brain"}>
            <Search/>
            <span>{ar ? "ابحث في عقل المؤسسة" : "Search the company brain"}</span>
            <kbd>⌘K</kbd>
          </button>
          <div className="top-actions">
            {demoActive ? (
              /* The badge is deliberately loud. Anyone looking over a shoulder
                 during a walkthrough should be able to tell at a glance that
                 none of these records are real. */
              /* هو التحكّم الوحيد بالعرض: يفتح القطاع والإعادة، ومعه زرّ الخروج. */
              <DemoChip ar={ar} busy={demoBusy} controls={demoControls} onExit={onExitDemo}/>
            ) : demoEnabled && isOwner ? (
              /* للمالك وحده: العرض أداةُ عرضٍ على العملاء، لا شيءٌ يراه موظفو
                 المؤسسة في شريط أدواتهم. */
              <button
                type="button"
                className="demo-enter demo-enter--icon"
                onClick={onEnterDemo}
                disabled={demoBusy}
                title={ar ? "افتح العرض التجريبي لتقديمه لعميل — بيئة معزولة" : "Open the demo for a presentation — isolated sandbox"}
                aria-label={ar ? "افتح العرض التجريبي" : "Open demo"}
              >
                <FlaskConical aria-hidden="true"/>
              </button>
            ) : null}
            {emergency && (
              <button type="button" className={`top-icon emergency-top ${emergency.paused ? "is-paused" : ""}`} onClick={emergency.onOpen}
                aria-label={emergency.paused ? (ar ? "التنفيذ الآلي متوقف — استئناف" : "Execution paused — resume") : (ar ? "إيقاف طارئ للتنفيذ الآلي" : "Emergency pause autopilot")}
                title={emergency.paused ? (ar ? "متوقف — استئناف" : "Paused — resume") : (ar ? "إيقاف طارئ" : "Emergency pause")}>
                {emergency.paused ? <ShieldCheck aria-hidden="true"/> : <Siren aria-hidden="true"/>}
              </button>
            )}
            <InkToggle ar={ar}/>
            <button type="button" className="top-icon lang-toggle" onClick={onToggleLang} aria-label={ar ? "English — تغيير اللغة" : "العربية — Switch language"} title={ar ? "تغيير اللغة" : "Switch language"}><Languages aria-hidden="true"/></button>
            <button type="button" className="top-icon notification" onClick={onAlert} aria-label={ar ? `التنبيهات${alerts ? ` (${alerts})` : ""}` : `Alerts${alerts ? ` (${alerts})` : ""}`} title={ar ? "التنبيهات" : "Alerts"}><Bell aria-hidden="true"/>{alerts>0&&<b dir="ltr">{alerts>9?"9+":alerts}</b>}</button>
            {/* الاسم الأول بلا اللقب: كان «د. هيا ناصر» يُعرض «د.» وحده، فلا اسم يظهر. */}
            <div className="user-chip" title={`${user.name}${user.department ? ` — ${user.department}` : ""}`}>
              <div>{displayInitial(user.name)}</div>
              <span><strong>{firstName(user.name)}</strong><small>{user.department}</small></span>
            </div>
            {/*
              * تسجيل الخروج — لم يكن له مدخل إطلاقًا.
              *
              * المسار `POST /api/auth/logout` موجود ومكتمل منذ البداية: يحذف
              * صفّ الجلسة ويمسح الكوكي. و`authApi.logout` موجودة في العميل.
              * لكن لا شيء في الواجهة كان يناديها — فالحساب يبقى مفتوحًا حتى
              * تنتهي مهلته، ولا سبيل إلى تركه على جهازٍ مشترك.
              *
              * ولا يظهر داخل البيئة التجريبية: هناك لا حساب يُخرَج منه، وزرّ
              * «الخروج من البيئة» في الشارة أعلاه هو الخروج المقصود. وأيقونتان
              * بالمعنى نفسه في شريطٍ واحد تُربك لا تُعين.
            */}
            {!demoActive && onSignOut ? (
              <button
                type="button"
                className="top-icon top-signout"
                onClick={onSignOut}
                disabled={signingOut}
                title={ar ? "تسجيل الخروج" : "Sign out"}
                aria-label={ar ? "تسجيل الخروج" : "Sign out"}
              >
                <LogOut aria-hidden="true"/>
              </button>
            ) : null}
            <PhoneMenu ar={ar} user={user} organization={organization} onToggleLang={onToggleLang} onSignOut={onSignOut} signingOut={signingOut} demoActive={demoActive}/>
          </div>
        </header>
        <main id="main-content" tabIndex={-1} className="content-stage">{licenceBanner}{children}</main>
        <nav className="mobile-dock" aria-label={ar ? "التنقل في الجوال" : "Mobile navigation"}>
          {dockItems.map(({id, icon:Icon, ar:a, en})=><button type="button" key={id} className={section===id?"active":""} onClick={()=>go(id)} aria-current={section===id?"page":undefined}><Icon aria-hidden="true"/><small>{ar?a:en}</small></button>)}
          <button className={moreActive||moreOpen?"active":""} onClick={()=>setMoreOpen(v=>!v)} aria-expanded={moreOpen} aria-label={ar?"كل الأقسام":"All sections"}><LayoutGrid/><small>{ar?"المزيد":"More"}</small></button>
        </nav>
        {moreOpen && (
          <div className="mobile-sheet-backdrop" onClick={()=>setMoreOpen(false)}>
            <div className="mobile-sheet" role="dialog" aria-label={ar?"كل الأقسام":"All sections"} onClick={e=>e.stopPropagation()}>
              {/* على الهاتف لا يتّسع الشريط العلوي لاسم المؤسسة والمستخدم ولا لحقل البحث:
                  تُعرض هنا كاملة، مع البحث — فلا تسقط ميزةٌ من الهاتف. */}
              <div className="mobile-sheet-head">
                <div className="mobile-sheet-avatar" aria-hidden="true">{displayInitial(user.name)}</div>
                <div className="mobile-sheet-who">
                  <strong>{user.name}</strong>
                  <small>{[user.department, ar ? organization.name : organization.nameEn].filter(Boolean).join(" · ")}</small>
                </div>
              </div>
              {onSearch && <button type="button" className="mobile-sheet-search" onClick={()=>{setMoreOpen(false);onSearch()}}><Search aria-hidden="true"/><span>{ar ? "ابحث في عقل المؤسسة" : "Search the company brain"}</span></button>}
              {/* مجموعاتٌ بأسمائها بدل ثمانية عشر مدخلاً بالوزن نفسه: الأساسي أكبر، والإدارة أهدأ. */}
              {SHEET_GROUPS.map(g => {
                const items = visibleNav.filter(item => item.group === g.id);
                if (!items.length) return null;
                return (
                  <div key={g.id} className={`mobile-sheet-group group-${g.id}`}>
                    <h3>{ar ? g.ar : g.en}</h3>
                    <div className="mobile-sheet-grid">
                      {items.map(({id, icon:Icon, ar:a, en})=>(
                        <button key={id} className={section===id?"active":""} onClick={()=>go(id)} aria-current={section===id?"page":undefined}><Icon aria-hidden="true"/><span>{ar?a:en}</span></button>
                      ))}
                    </div>
                  </div>
                );
              })}
              {onHelp && <button type="button" className="mobile-sheet-help" onClick={()=>{setMoreOpen(false);onHelp()}}><CircleHelp aria-hidden="true"/><span>{ar?"دليل سريع":"Quick guide"}</span></button>}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
