import React, { useEffect, useMemo, useRef, useState } from "react";
import { AlertTriangle, ArrowUpLeft, BrainCircuit, Clock3, Lightbulb, Repeat2, RotateCcw, ShieldCheck } from "lucide-react";
import type { ApprovalRequest, LearningProposal, WorkItem } from "../../types";
import type { SectionId } from "../Shell";
import { Dt } from "../Primitives";
import { actionLabel, riskLabel, ROLE_LABEL_AR, reasonLabel } from "../../lib/labels";
import { usePrefersReducedMotion } from "./motion";
import { canDecideApproval } from "../../lib/roleAccess";
import { useRoleAccess } from "../RoleAccessContext";

/*
 * «نبض اليوم» — قرارات اليوم بطاقاتٍ تُقلَّب واحدةً واحدة كقصة.
 *
 * عرضٌ فقط: لا يعتمد شيئاً بنفسه. السحب إلى اليمين (أو زرّ «راجع واعتمد») يفتح بوابة
 * الاعتماد نفسها عبر `onApproval` — بسجل القرار والسبب الإلزامي والصلاحية كما هي. والسحب
 * إلى اليسار (أو «لاحقاً») يؤخّر البطاقة إلى آخر الكومة على هذا الجهاز فقط؛ لا يُكتب شيء.
 */

type Card =
  | { kind: "decision"; id: string; a: ApprovalRequest }
  | { kind: "signal"; id: string; p: LearningProposal };

const SWIPE = 84;

/** A light tap of the hand: the iOS/Android app's own haptics through Capacitor, else the browser's vibration where it exists. */
function tick(strong = false) {
  try {
    const h = (window as any).Capacitor?.Plugins?.Haptics;
    if (h?.impact) { void h.impact({ style: strong ? "MEDIUM" : "LIGHT" }); return; }
  } catch { /* no bridge */ }
  try { navigator.vibrate?.(strong ? 14 : 8); } catch { /* unsupported */ }
}

/** «قبل 3 ساعات» from an ISO time; an unreadable value shows nothing. Latin digits. */
function since(iso: string, ar: boolean): string {
  const t = Date.parse(iso); if (!Number.isFinite(t)) return "";
  const m = Math.max(0, Math.round((Date.now() - t) / 60000));
  if (m < 1) return ar ? "الآن" : "now";
  if (m < 60) return ar ? `قبل ${m} د` : `${m} min ago`;
  const h = Math.round(m / 60);
  if (h < 24) return ar ? `قبل ${h} س` : `${h} h ago`;
  const d = Math.round(h / 24);
  return ar ? `قبل ${d} يوم` : `${d} d ago`;
}

export function useCompact(query = "(max-width: 700px)") {
  const get = () => typeof window !== "undefined" && typeof window.matchMedia === "function" && window.matchMedia(query).matches;
  const [on, setOn] = useState(get);
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const m = window.matchMedia(query);
    const f = () => setOn(m.matches);
    m.addEventListener?.("change", f);
    return () => m.removeEventListener?.("change", f);
  }, [query]);
  return on;
}

export function PulseDeck({ ar, approvals, proposals, onApproval, onNavigate }: {
  ar: boolean; approvals: ApprovalRequest[]; proposals: LearningProposal[];
  onApproval: (id: string) => void; onNavigate: (s: SectionId) => void;
}) {
  const reduced = usePrefersReducedMotion();
  const access = useRoleAccess();
  const [later, setLater] = useState<string[]>([]);
  const [seen, setSeen] = useState(0);
  const [dx, setDx] = useState(0);
  const [leaving, setLeaving] = useState<null | "later" | "open">(null);
  /* The card turns over to show its decision record; the next card always arrives face up. */
  const [flipped, setFlipped] = useState(false);
  const drag = useRef<{ x: number; y: number; id: number; lock?: "x" | "y"; moved?: boolean } | null>(null);
  const armed = useRef<null | "open" | "later">(null);

  const cards: Card[] = useMemo(() => {
    const list: Card[] = [
      ...approvals.filter(a => a.status === "pending").map(a => ({ kind: "decision" as const, id: a.id, a })),
      ...proposals.filter(p => p.status === "pending").slice(0, 4).map(p => ({ kind: "signal" as const, id: p.id, p })),
    ];
    const rank = (c: Card) => { const i = later.indexOf(c.id); return i < 0 ? -1 : i; };
    return list.sort((x, y) => rank(x) - rank(y));
  }, [approvals, proposals, later]);

  const total = cards.length;
  const done = total > 0 && seen >= total;
  const top = done ? undefined : cards[0];
  const canDecide = top?.kind === "decision" && canDecideApproval(access, top.a.requiredRole);

  const advance = (how: "later" | "open") => {
    if (!top) return;
    const card = top;
    tick(how === "open");
    const finish = () => {
      setLeaving(null); setDx(0); setFlipped(false);
      if (how === "later") { setLater(l => [...l.filter(x => x !== card.id), card.id]); setSeen(n => n + 1); }
    };
    if (how === "open") {
      setDx(0);
      if (card.kind === "decision") onApproval(card.a.id); else onNavigate("learn");
      return;
    }
    if (reduced) { finish(); return; }
    setLeaving(how);
    window.setTimeout(finish, 260);
  };

  const onPointerDown = (e: React.PointerEvent) => {
    if (leaving || (e.target as HTMLElement).closest("button")) return;
    drag.current = { x: e.clientX, y: e.clientY, id: e.pointerId };
  };
  const onPointerMove = (e: React.PointerEvent) => {
    const d = drag.current; if (!d || d.id !== e.pointerId) return;
    const mx = e.clientX - d.x, my = e.clientY - d.y;
    if (!d.lock) {
      if (Math.abs(mx) < 8 && Math.abs(my) < 8) return;
      d.lock = Math.abs(mx) > Math.abs(my) ? "x" : "y";
      if (d.lock === "x") (e.currentTarget as HTMLElement).setPointerCapture?.(e.pointerId);
    }
    if (d.lock === "x") {
      d.moved = true;
      setDx(mx);
      // One tap of the hand when the card crosses the line where letting go would act.
      const now = mx > SWIPE ? "open" : mx < -SWIPE ? "later" : null;
      if (now !== armed.current) { if (now) tick(); armed.current = now; }
    }
  };
  const onPointerUp = (e?: React.PointerEvent) => {
    const d = drag.current; drag.current = null; armed.current = null;
    // A tap (no drag) on the card's body turns it over.
    if (d && !d.lock && e?.type === "pointerup") { setFlipped(f => !f); return; }
    if (!d || d.lock !== "x") { setDx(0); return; }
    if (dx > SWIPE) advance("open");
    else if (dx < -SWIPE) advance("later");
    else setDx(0);
  };
  const onKey = (e: React.KeyboardEvent) => {
    if (e.key === "ArrowRight") { e.preventDefault(); advance("open"); }
    if (e.key === "ArrowLeft") { e.preventDefault(); advance("later"); }
    if ((e.key === "Enter" || e.key === " ") && e.target === e.currentTarget) { e.preventDefault(); setFlipped(f => !f); }
  };

  if (total === 0) {
    return (
      <section className="pulse-deck is-empty" aria-label={ar ? "نبض اليوم" : "Today's pulse"}>
        <div className="pulse-head"><em>{ar ? "نبض اليوم" : "TODAY'S PULSE"}</em><strong>{ar ? "لا قرار ينتظرك الآن" : "Nothing needs you now"}</strong></div>
      </section>
    );
  }

  const intent = dx > 24 ? "open" : dx < -24 ? "later" : null;
  const tilt = reduced ? 0 : Math.max(-8, Math.min(8, dx / 14));
  // How far toward acting the drag has gone (0…1): the light behind the card and the stamps follow it.
  const pull = Math.min(1, Math.abs(dx) / SWIPE);
  const style: React.CSSProperties = leaving
    ? { transform: `translateX(${leaving === "later" ? "-120%" : "120%"}) rotate(${leaving === "later" ? -8 : 8}deg)`, opacity: 0 }
    : dx ? { transform: `translateX(${dx}px) rotate(${tilt}deg)`, transition: "none", ["--pull" as any]: pull } : {};

  return (
    <section className="pulse-deck" aria-label={ar ? "نبض اليوم: قرارات اليوم" : "Today's pulse: today's decisions"}>
      <div className="pulse-head">
        <em>{ar ? "نبض اليوم" : "TODAY'S PULSE"}</em>
        <strong>{done ? (ar ? "راجعت كل ما ينتظرك" : "You've been through everything") : ar ? `${Math.min(seen + 1, total)} من ${total}` : `${Math.min(seen + 1, total)} of ${total}`}</strong>
      </div>
      <div className="pulse-progress" aria-hidden="true">
        {cards.map((c, i) => <i key={c.id} className={i < seen ? "done" : i === seen ? "now" : ""}/>)}
      </div>
      {done ? (
        <div className="pulse-done">
          <ShieldCheck aria-hidden="true"/>
          <p>{ar ? `${later.length} بطاقة أجّلتها — تبقى في القائمة حتى تحسمها.` : `${later.length} deferred — they stay until decided.`}</p>
          <button type="button" className="pulse-btn" onClick={() => { setSeen(0); }}><RotateCcw aria-hidden="true"/>{ar ? "ابدأ من جديد" : "Start over"}</button>
        </div>
      ) : (
        <div className="pulse-stack">
          {cards.slice(1, 3).map((c, i) => <div key={c.id} className={`pulse-card ghost g${i + 1} ${leaving ? "rise" : ""}`} aria-hidden="true"/>)}
          {top && (
            <article key={top.id} className={`pulse-card top ${top.kind} risk-${top.kind === "decision" ? top.a.riskLevel : "low"} ${intent ? `intent-${intent}` : ""}`}
              style={style} tabIndex={0} onKeyDown={onKey}
              onPointerDown={onPointerDown} onPointerMove={onPointerMove} onPointerUp={onPointerUp} onPointerCancel={onPointerUp}
              aria-roledescription={ar ? "بطاقة قرار" : "decision card"}
              aria-describedby="pulse-swipe-hint">
              <span className="pulse-stamp open" aria-hidden="true">{top.kind === "decision" ? (ar ? "بوابة الاعتماد" : "Open gate") : (ar ? "افتح" : "Open")}</span>
              <span className="pulse-stamp later" aria-hidden="true">{ar ? "لاحقاً" : "Later"}</span>
              <div className={`pulse-flip ${flipped ? "is-flipped" : ""}`}>
                <div className="pulse-face front" aria-hidden={flipped}>
                {top.kind === "decision" ? <>
                  <div className="pulse-kind"><ShieldCheck aria-hidden="true"/>{ar ? "قرارٌ ينتظر موافقتك" : "Awaiting your approval"}</div>
                  <h3><Dt t={top.a.workTitle} ar={ar}/></h3>
                  <p><Dt t={top.a.reasonDescription} ar={ar}/></p>
                  <div className="pulse-chips">
                    <span className={`risk-chip risk-${top.a.riskLevel}`}>{riskLabel(top.a.riskLevel, ar)}</span>
                    <span>{reasonLabel(top.a.reasonCode, ar)}</span>
                    {top.a.requiredRole && <span>{ar ? `يعتمده: ${ROLE_LABEL_AR[top.a.requiredRole] || top.a.requiredRole}` : top.a.requiredRole}</span>}
                  </div>
                </> : <>
                  <div className="pulse-kind">{top.p.type === "conflict" || top.p.type === "process_drift" ? <AlertTriangle aria-hidden="true"/> : <Lightbulb aria-hidden="true"/>}{ar ? "إشارة تعلّم" : "Learning signal"}</div>
                  <h3><Dt t={ar ? top.p.title : (top.p.titleEn || top.p.title)} ar={ar}/></h3>
                  <p><Dt t={top.p.summary} ar={ar}/></p>
                  <div className="pulse-chips"><span>{ar ? `${top.p.observedCasesCount} حالة مرصودة` : `${top.p.observedCasesCount} cases`}</span></div>
                </>}
                </div>
                <div className="pulse-face back" aria-hidden={!flipped}>
                  <div className="pulse-kind"><Repeat2 aria-hidden="true"/>{top.kind === "decision" ? (ar ? "سجل القرار" : "Decision record") : (ar ? "تفاصيل الإشارة" : "Signal details")}</div>
                  {top.kind === "decision" ? (
                    <dl className="pulse-record">
                      <div><dt>{ar ? "ما سيحدث" : "What happens"}</dt><dd>{actionLabel(top.a.actionName, ar)}</dd></div>
                      <div><dt>{ar ? "القاعدة" : "Rule"}</dt><dd>{reasonLabel(top.a.reasonCode, ar)}</dd></div>
                      <div><dt>{ar ? "الخطورة" : "Risk"}</dt><dd>{riskLabel(top.a.riskLevel, ar)}</dd></div>
                      {top.a.requiredRole && <div><dt>{ar ? "يعتمده" : "Approver"}</dt><dd>{ar ? (ROLE_LABEL_AR[top.a.requiredRole] || top.a.requiredRole) : top.a.requiredRole}</dd></div>}
                      {since(top.a.requestedAt, ar) && <div><dt>{ar ? "طُلب" : "Asked"}</dt><dd>{since(top.a.requestedAt, ar)}</dd></div>}
                    </dl>
                  ) : (
                    <p className="pulse-full"><Dt t={top.p.summary} ar={ar}/></p>
                  )}
                  <p className="pulse-note">{top.kind === "decision"
                    ? !canDecide ? (ar ? "لا يُنفَّذ شيء قبل أن يعتمده صاحب الصلاحية." : "Nothing runs before an authorised approver decides.") : (top.a.riskLevel === "high" || top.a.riskLevel === "critical"
                      ? (ar ? "لا يُنفَّذ شيء قبل اعتمادك، والسبب مطلوب لأن الخطورة مرتفعة." : "Nothing runs before you approve; a reason is required at this risk.")
                      : (ar ? "لا يُنفَّذ شيء قبل اعتمادك في بوابة الاعتماد." : "Nothing runs before you approve at the gate."))
                    : (ar ? "الإشارة اقتراح فقط؛ لا يتغير شيء حتى تقرّه." : "A signal is only a suggestion until you accept it.")}</p>
                </div>
              </div>
              <button type="button" className="pulse-turn" onClick={() => setFlipped(f => !f)} aria-pressed={flipped} aria-label={ar ? "اقلب البطاقة" : "Turn the card over"}><Repeat2 aria-hidden="true"/></button>
              <div className="pulse-actions">
                <button type="button" className="pulse-btn" onClick={() => advance("later")}><Clock3 aria-hidden="true"/>{ar ? "لاحقاً" : "Later"}</button>
                <button type="button" className="pulse-btn primary pulse-approve" onClick={() => advance("open")}>
                  {top.kind === "decision" ? (canDecide ? (ar ? "راجع واعتمد" : "Review & approve") : (ar ? "افتح الطلب" : "Open request")) : (ar ? "افتح الإشارة" : "Open signal")}<ArrowUpLeft aria-hidden="true"/>
                </button>
              </div>
            </article>
          )}
        </div>
      )}
      <p id="pulse-swipe-hint" className="pulse-hint">{ar ? "المسها لتقلبها. اسحب يميناً لفتح بوابة الاعتماد، ويساراً للتأجيل — أو استخدم الأزرار." : "Tap to turn the card over. Swipe right to open the approval gate, left to defer — or use the buttons."}</p>
    </section>
  );
}

/* الأطلس على الهاتف: دائرةٌ واحدة تتنفّس تلخّص حالة العمل، ولمسةٌ تفتح الأطلس كاملاً. */
export function AtlasOrb({ ar, workItems, approvals, paused = false, onOpen }: {
  ar: boolean; workItems: WorkItem[]; approvals: ApprovalRequest[]; paused?: boolean; onOpen: () => void;
}) {
  const active = workItems.filter(w => w.state !== "completed");
  const waiting = approvals.filter(a => a.status === "pending").length;
  const n = (lvl: string) => active.filter(w => w.riskLevel === lvl).length;
  const low = n("low"), med = n("medium"), high = n("high") + n("critical");
  const sum = Math.max(1, low + med + high);
  const a1 = (low / sum) * 360, a2 = a1 + (med / sum) * 360;
  const ring = active.length
    ? `conic-gradient(var(--orb-low) 0deg ${a1}deg, var(--orb-med) ${a1}deg ${a2}deg, var(--orb-high) ${a2}deg 360deg)`
    : "conic-gradient(var(--orb-empty) 0deg 360deg)";
  const label = ar
    ? `${active.length} حالة جارية، ${waiting} تنتظر قرارك. منخفضة ${low}، متوسطة ${med}، مرتفعة ${high}. افتح الأطلس الحي.`
    : `${active.length} active, ${waiting} awaiting you. Low ${low}, medium ${med}, high ${high}. Open the living atlas.`;
  return (
    <button type="button" className={`atlas-orb ${paused ? "is-paused" : ""} ${waiting ? "has-waiting" : ""}`} onClick={onOpen} aria-label={label}>
      <span className="orb-ring" style={{ background: ring }} aria-hidden="true">
        <span className="orb-core">
          <BrainCircuit aria-hidden="true"/>
          <b>{active.length}</b>
          <small>{ar ? "حالة جارية" : "in motion"}</small>
        </span>
        {waiting > 0 && <span className="orb-waiting">{waiting}</span>}
      </span>
      <span className="orb-legend" aria-hidden="true">
        <span><i className="l"/>{ar ? "منخفض" : "Low"} <b>{low}</b></span>
        <span><i className="m"/>{ar ? "متوسط" : "Med"} <b>{med}</b></span>
        <span><i className="h"/>{ar ? "مرتفع" : "High"} <b>{high}</b></span>
      </span>
      <span className="orb-cta" aria-hidden="true">{ar ? "المس لفتح الأطلس الحي" : "Tap to open the living atlas"}</span>
    </button>
  );
}
