import React from "react";
import {
  Activity, AlertTriangle, ArrowUpLeft, BookOpenCheck, BrainCircuit, CheckCircle2, Circle, Clock3, GraduationCap,
  FileCheck2, GitBranch, Lightbulb, MessagesSquare, UserRound, Route, ShieldCheck, Sparkles, Users, Waypoints
} from "lucide-react";
import type { ApprovalRequest, AuditEvent, LearningProposal, Organization, Skill, WorkItem } from "../../types";
import { LivingAtlas } from "../wave/LivingAtlas";
import { AtlasOrb, PulseDeck, useCompact } from "../wave/TodayPulse";
import { DnaSegmented } from "../dna";
import type { SectionId } from "../Shell";
import { workStepText, workSteps } from "./WorkView";
import { AppHub } from "./AppHub";
import { DnaHubMap, DnaSpark, DnaStepper, DnaDraw, dnaStagger, useDnaFlash } from "../dna";
import { Dt, PageHeader, SectionTitle, Stat } from "../Primitives";
import { hoursLabel } from "../../lib/labels";
import { Term } from "../Explain";
import { workStatePlain } from "../../lib/glossary";
import { useRoleAccess } from "../RoleAccessContext";

type Props = {
  lang: "ar"|"en";
  organization: Organization;
  onNavigate: (s: SectionId) => void;
  approvals: ApprovalRequest[];
  proposals: LearningProposal[];
  workItems: WorkItem[];
  onApproval: (id: string) => void;
  /*
   * الأرقام تأتي من الخادم مشتقّة.
   *
   * كانت هذه الشاشة تكتب أرقامها بيدها: «143» فوق أطلس العقل، و«137» مُنجزاً،
   * وشريط ذاكرة كامل عند 61 و37 و11 و29. لم يكن أيٌّ منها يتحرّك بعمل المؤسسة.
   */
  todayMetrics?: { auditEventsToday: number; hoursSavedThisMonth: number } | null;
  memory?: {
    documentedSkills: number; activeSkills: number;
    singlePersonDependencies: number; candidatesForAutomation: number;
    undocumentedProcesses: number | null;
  } | null;
  /* لبطاقة «خطواتك الأولى» في مؤسسةٍ بدأت للتو. */
  skills?: Skill[];
  practiceCount?: number;
  canManageAccounts?: boolean;
  serverLive?: boolean;
  demoActive?: boolean;
  policiesActive?: number | null;
  /* أحداث كل يوم من سجلّ التدقيق (موجودة أصلاً في /analytics) — للرسم المصغّر فقط. */
  activityTrend?: number[];
  /* للأطلس الحي وشريط إعادة الأمس — سجلّ التدقيق نفسه المحمَّل للتطبيق. */
  audit?: AuditEvent[];
  paused?: boolean;
};

export function TodayView({ lang, organization, onNavigate, approvals, proposals, workItems, onApproval, todayMetrics, memory, skills = [], practiceCount = 0, canManageAccounts = false, serverLive = false, demoActive = false, policiesActive = null, activityTrend, audit = [], paused = false }: Props) {
  const access=useRoleAccess();
  const ar = lang === "ar";
  /* المدار مطويّ افتراضياً في كل العروض خلف ملخّصه الظاهر دائماً؛ الفتح بيد المستخدم فقط فلا يتعلّق بعرض النافذة. */
  const [orbitOpen, setOrbitOpen] = React.useState(false);
  /* الأطلس الحي يجمع الخريطتين في مشهدٍ واحد؛ خريطة الأقسام باقية بزرّ واحد بمداخلها كلها. */
  const [mapMode, setMapMode] = React.useState<"atlas"|"sections">("atlas");
  /* على الهاتف: «نبض اليوم» أولاً، والأطلس دائرةٌ واحدة تُفتح بلمسة. */
  const compact = useCompact();
  const [atlasOpen, setAtlasOpen] = React.useState(false);
  const open = proposals.filter(p=>p.status==="pending");
  const active = workItems.filter(w=>w.state!=="completed").slice(0,3);
  const conflictCount = open.filter(p=>p.type==="conflict"||p.type==="process_drift").length;
  const needsYou = approvals.filter(a=>a.status==="pending").length+conflictCount;
  return (
    <div className="page-enter">
      <PageHeader eyebrow={ar?"نبض نهج":"NAHJ / PULSE"} title={ar ? "العقل يعمل." : "The brain is working."} hint={compact ? undefined : (ar ? "ما يظهر هنا هو ما يحتاجك أنت. الباقي يمشي وحده أو ينتظر دوره." : "What appears here needs you. The rest runs or waits its turn.")} action={<button className={needsYou>0?"btn-secondary":"btn-primary"} onClick={()=>onNavigate("teach")}><GraduationCap/>{ar?"علّم نهج":"Teach NAHJ"}</button>}/>

      {/*
        * مؤسسةٌ بدأت للتو: لا حالات بعد، فالشاشة الأولى تقول ماذا تفعل أولاً
        * بدل أرقامٍ صفرية ولوحاتٍ فارغة. وتختفي بطبيعتها حين يبدأ العمل.
        */}
      {workItems.length === 0 && (
        <GettingStarted ar={ar} onNavigate={onNavigate} steps={[
          { id: "skills", done: skills.some(skill => skill.status !== "draft"), icon: <BrainCircuit/>,
            title: ar ? "راجع قوالب مهاراتك" : "Review your skill templates",
            detail: ar ? `${skills.length ? `${skills.length} قالب من قطاعك` : "لا قوالب بعد"} — عدّل خطواتها بما يطابق عملكم.` : "Adjust steps to match how you work." },
          { id: "teach", done: false, icon: <GraduationCap/>,
            title: ar ? "علّم نهج أول عملية" : "Teach NAHJ a first process",
            detail: ar ? "اكتب خطوات عمليةٍ يكررها موظفوك، ونهج يحوّلها إلى مهارة ويسألك عمّا لم يفهمه." : "Write the steps; NAHJ turns them into a skill." },
          ...(canManageAccounts ? [{ id: "accounts" as SectionId, done: false, icon: <Users/>,
            title: ar ? "أضف فريقك" : "Add your team",
            detail: ar ? "حسابٌ لكل موظف بدوره: مدير يعتمد، وموظف يشغّل، ومشاهد يطّلع." : "One account per person, by role." }] : []),
          { id: "practice", done: practiceCount > 0, icon: <BookOpenCheck/>,
            title: ar ? "درّبه قبل أن يعمل" : "Practice before it works",
            detail: ar ? "حالات اختبارٍ ومقارنةٌ بقرارات موظفيك — ولا ترتفع صلاحيته إلا بما يُثبته." : "Tests and shadow before any autonomy." },
          { id: "simulator", done: false, icon: <MessagesSquare/>,
            title: ar ? "جرّب محادثة عميل" : "Try a customer conversation",
            detail: ar ? "اكتب كما يكتب عميلك، وشاهد متى يطلب نهج موافقتك." : "See when NAHJ asks for approval." },
        ]}/>
      )}

      {(workItems.length > 0 || approvals.some(a=>a.status==="pending")) && <PulseDeck ar={ar} approvals={approvals} proposals={proposals} onApproval={onApproval} onNavigate={onNavigate}/>}

      {/* خريطة التطبيق: إضافةٌ للعرض فقط، وخريطة الذاكرة أدناه كما كانت. */}
      <DnaSegmented className="atlas-switch" ariaLabel={ar?"طريقة عرض الخريطة":"Map view"} value={mapMode} onChange={setMapMode}
        options={[{value:"atlas",label:ar?"الأطلس الحي":"Living atlas"},{value:"sections",label:ar?"خريطة الأقسام":"Sections map"}]}/>
      {mapMode==="atlas" && compact && !atlasOpen
        ? <AtlasOrb ar={ar} workItems={workItems} approvals={approvals} paused={paused} onOpen={()=>setAtlasOpen(true)}/>
        : mapMode==="atlas"
        ? <LivingAtlas ar={ar} skills={skills} workItems={workItems} approvals={approvals} audit={audit} paused={paused} onNavigate={onNavigate} onApproval={onApproval}/>
        : <AppHub ar={ar} onNavigate={onNavigate} documented={memory?.documentedSkills ?? 0} active={memory?.activeSkills ?? 0}
        pending={open.length} practice={practiceCount} workActive={workItems.filter(w=>w.state!=="completed").length}
        hours={todayMetrics?.hoursSavedThisMonth ?? organization.hoursSavedMonth} policies={policiesActive}
        singlePerson={memory?.singlePersonDependencies ?? 0} auditToday={todayMetrics?.auditEventsToday ?? 0}/>}
      {compact && atlasOpen && mapMode==="atlas" && <button type="button" className="atlas-fold" onClick={()=>setAtlasOpen(false)}>{ar?"اطوِ الأطلس إلى دائرته":"Collapse the atlas"}</button>}

      <section className="hero-grid">
        <article className="brain-hero-wrap">
          <details className="brain-collapse" open={orbitOpen} onToggle={e=>setOrbitOpen(e.currentTarget.open)}>
            <summary>{ar?"ذاكرة العمل الحيّة":"Living operational memory"}</summary>
          <div className="brain-hero">
          <DnaHubMap
            ariaLabel={ar ? "خريطة ذاكرة العمل" : "Company Brain operational map"}
            center={{ icon: <BrainCircuit/>, ariaLabel: ar ? "ذاكرة العمل" : "Company brain" }}
            live={{ on: serverLive && !demoActive, label: demoActive ? (ar?"صندوق معزول":"Sandbox") : serverLive ? (ar?"حي":"LIVE") : (ar?"وضع العرض":"Demo mode") }}
            count={{ value: memory?.documentedSkills ?? 0, icon: <FileCheck2/>, label: ar ? "مهارات موثقة" : "Documented skills" }}
            nodes={[
              { key: "knowledge", icon: <FileCheck2/>, tone: "amber", label: ar ? "المعرفة" : "Knowledge", value: memory?.documentedSkills ?? 0, onClick: () => onNavigate("skills") },
              { key: "processes", icon: <GitBranch/>, tone: "sky", label: ar ? "العمليات" : "Processes", value: memory?.activeSkills ?? 0, onClick: () => onNavigate("work") },
              { key: "people", icon: <UserRound/>, tone: "lilac", label: ar ? "الأشخاص" : "People", value: memory?.singlePersonDependencies ?? 0, state: (memory?.singlePersonDependencies ?? 0) > 0 ? "attention" : "ok", onClick: () => onNavigate("people") },
              { key: "policies", icon: <ShieldCheck/>, tone: "mint", label: ar ? "السياسات" : "Policies", value: policiesActive ?? "—", state: policiesActive == null ? "dashed" : "ok", onClick: () => onNavigate("control") },
              { key: "signals", icon: <Waypoints/>, tone: "coral", label: ar ? "الإشارات" : "Signals", value: open.length, onClick: () => onNavigate("learn") },
            ]}
            overline={ar ? "ذاكرة العمل" : "COMPANY BRAIN"}
            title={ar?"ذاكرة العمل الحيّة":"Living operational memory"}
            action={{ icon: <ArrowUpLeft/>, label: ar?"فتح المهارات":"Open skills", onClick: ()=>onNavigate("skills") }}
            animate={serverLive && !demoActive}
          />
          </div>
          </details>
        </article>
        <div className="pulse-stats">
          {/* «نشاط» لا «أُنجز»: العدّ يشمل كل ما سُجِّل، لا المهام المكتملة وحدها. */}
          <Stat label={ar?"نشاط اليوم":"ACTIVITY TODAY"} value={todayMetrics?.auditEventsToday ?? 0} tone="moss" icon={<Activity/>} countUp playKey="today:activity" rise
            spark={activityTrend && activityTrend.length > 1 ? <DnaSpark values={activityTrend} width={64} height={24} draw playKey="today:spark" ariaLabel={ar?"أحداث آخر أيام":"Recent daily events"}/> : undefined}/>
          <Stat label={ar?"وقت مستعاد":"TIME BACK"} value={hoursLabel(todayMetrics?.hoursSavedThisMonth ?? organization.hoursSavedMonth, ar)} tone="moss" icon={<Clock3/>} rise index={1}/>
          <Stat label={ar?"تعلّم":"LEARNING"} value={open.length} tone="moss" icon={<Sparkles/>} countUp playKey="today:learning" rise index={2}/>
          <Stat label={ar?"قرارك":"NEEDS YOU"} value={needsYou} tone={needsYou>0?"amber":"moss"} icon={<ShieldCheck/>} rise index={3}/>
        </div>
      </section>

      <section className="today-lower-grid">
        <article className={`decision-deck surface-strong ${compact && workItems.length > 0 ? "is-pulsed" : ""}`}>
          <SectionTitle title={ar?"إشارة تحتاجك":"Needs you"} meta={`${approvals.length + open.length}`} icon={<ShieldCheck/>}/>
          <div className="decision-stack">
            {approvals.filter(a=>a.status==="pending").length===0&&open.length===0&&<p className="empty-note">{ar?"لا شيء ينتظرك الآن. ما يحتاج قرارك يظهر هنا.":"Nothing needs you right now."}</p>}
            {approvals.filter(a=>a.status==="pending").slice(0,1).map(a=><button key={a.id} className="decision-card approval" onClick={()=>onApproval(a.id)}>
              <span className="decision-icon"><ShieldCheck/></span>
              <span><strong>{access.supervise?(ar?"قرارٌ ينتظر موافقتك":"Awaiting your approval"):(ar?"قرارٌ ينتظر الاعتماد":"Awaiting approval")}</strong><small><Dt t={a.workTitle} ar={ar}/></small></span>
              <ArrowUpLeft/>
            </button>)}
            {open.slice(0,2).map(p=>{
              const isConflict=p.type==="conflict"||p.type==="process_drift";
              return <button key={p.id} className={`decision-card ${isConflict?"warning":"insight"}`} onClick={()=>onNavigate("learn")}>
                <span className="decision-icon">{isConflict?<AlertTriangle/>:<Lightbulb/>}</span>
                <span><strong><Dt t={p.title} ar={ar}/></strong><small>{p.observedCasesCount} {ar?"حالة":"cases"}</small></span>
                <ArrowUpLeft/>
              </button>
            })}
          </div>
        </article>

        <article className="work-deck surface">
          <SectionTitle title={ar?"العمل يتحرك":"Work in motion"} meta={ar?"الآن":"NOW"} icon={<Waypoints/>}/>
          {active.length===0&&<p className="empty-note">{ar?"لا حالات عمل جارية بعد. تبدأ حين تُفعَّل أول مهارة أو تصل أول محادثة.":"No work in motion yet."}</p>}
          <div className="work-mini-grid">
            {active.map((w,i)=><button key={w.id} className="work-mini" onClick={()=>onNavigate("work")}>
              <div><span className={`risk-dot risk-${w.riskLevel}`}/><b>{w.code}</b></div>
              {/* `studentName` حقلٌ تعليمي في شاشة عامّة — يعمل في مدرسة ويختفي في عيادة. */}
              <strong><Dt t={w.contactName || w.title} ar={ar}/></strong>
              <small className="work-mini-state">{workStatePlain(w.state, ar)}</small>
              <DnaStepper size="xs" steps={workSteps(w.state,ar)} stateText={workStepText(ar)} ariaLabel={workStatePlain(w.state, ar)}/>
            </button>)}
          </div>
        </article>
      </section>

      {/*
        * كان هذا الشريط أربعة أرقام مكتوبة: 61 و37 و11 و29. وأصدقها الآن هو
        * «غير الموثّقة»: تُعرض «—» لأنها غير قابلة للمعرفة — النظام لا يعلم ما
        * لم يُعرض عليه قطّ.
      */}
      <section className="memory-strip">
        <MemoryGlyph icon={<BrainCircuit/>} value={String(memory?.documentedSkills ?? 0)} label={ar?"موثقة":"Verified"}/>
        <MemoryGlyph icon={<Route/>} value={memory?.undocumentedProcesses === null || memory?.undocumentedProcesses === undefined ? "—" : String(memory.undocumentedProcesses)} label={ar?"غير موثقة":"Undocumented"}/>
        <MemoryGlyph icon={<AlertTriangle/>} value={String(memory?.singlePersonDependencies ?? 0)} label={ar?"تعتمد على شخص":"Single-person"}/>
        <MemoryGlyph icon={<Sparkles/>} value={String(memory?.candidatesForAutomation ?? 0)} label={ar?"جاهزة للترقية":"Ready to promote"}/>
        <MemoryBar ar={ar} total={memory?.documentedSkills ?? 0} single={memory?.singlePersonDependencies ?? 0} ready={memory?.candidatesForAutomation ?? 0}/>
      </section>
    </div>
  );
}

type Step = { id: SectionId; done: boolean; icon: React.ReactNode; title: string; detail: string };
function GettingStarted({ ar, steps, onNavigate }: { ar: boolean; steps: Step[]; onNavigate: (s: SectionId) => void }) {
  const doneCount = steps.filter(step => step.done).length;
  return (
    <section className="getting-started surface-strong" aria-labelledby="gs-title">
      <div className="gs-head">
        <div><em>{ar ? "البداية" : "GETTING STARTED"}</em><h2 id="gs-title">{ar ? "خطواتك الأولى مع نهج" : "Your first steps"}</h2></div>
        <span className="gs-count">{doneCount}/{steps.length}</span>
      </div>
      <DnaDraw className="gs-progress" aria-hidden="true" playKey="today:gs-progress">
        <i className="dna-grow" style={{ width: `${steps.length ? (doneCount / steps.length) * 100 : 0}%` }}/>
      </DnaDraw>
      <ol>
        {steps.map((step, index) => (
          <React.Fragment key={step.id}><GettingStartedItem step={step} index={index} onNavigate={onNavigate}/></React.Fragment>
        ))}
      </ol>
    </section>
  );
}

/* القائمة ثابتة؛ الخطوة التي تكتمل الآن فقط تحمل وميضاً هادئاً واحداً. */
function GettingStartedItem({ step, index, onNavigate }: { step: Step; index: number; onNavigate: (s: SectionId) => void }) {
  const flash = useDnaFlash(step.done);
  return (
    <li className={step.done ? "done" : ""}>
      <button type="button" {...(step.done ? flash : {})} onClick={() => onNavigate(step.id)}>
        <span className="gs-mark" aria-hidden="true">{step.done ? <CheckCircle2/> : <Circle/>}</span>
        <span className="gs-icon" aria-hidden="true">{step.icon}</span>
        <span className="gs-text"><strong>{index + 1}. {step.title}</strong><small>{step.detail}</small></span>
        <ArrowUpLeft className="gs-go" aria-hidden="true"/>
      </button>
    </li>
  );
}

function MemoryGlyph({icon,value,label}:{icon:React.ReactNode;value:string;label:string}){
  return <div className="memory-glyph"><span>{icon}</span><strong>{value}</strong><small>{label}</small></div>;
}

/* شريط مكدّس من الأرقام نفسها: من المهارات الموثّقة، كم يعتمد على شخص وكم جاهز للترقية. لا رقم جديد. */
function MemoryBar({ar,total,single,ready}:{ar:boolean;total:number;single:number;ready:number}){
  if(total<=0||single+ready>total)return null;
  const rest=total-single-ready;
  const segs:[string,number,string][]=[
    ["single",single,ar?"تعتمد على شخص":"Single-person"],
    ["ready",ready,ar?"جاهزة للترقية":"Ready to promote"],
    ["rest",rest,ar?"باقي الموثّقة":"Other documented"],
  ];
  return <div className="memory-bar-wrap">
    <DnaDraw className="memory-bar" role="img" playKey="today:memory-bar" aria-label={segs.map(([,n,l])=>`${l}: ${n}`).join("، ")+(ar?` من ${total}`:` of ${total}`)}>
      {segs.map(([k,n,l],i)=>n>0?<span key={k} className={`mb-${k} dna-grow`} style={{flexGrow:n,...dnaStagger(i)}} title={`${l}: ${n}`}/>:null)}
    </DnaDraw>
    <div className="memory-bar-legend" aria-hidden="true">{segs.map(([k,n,l])=>n>0?<span key={k}><i className={`mb-${k}`}/>{l} <b>{n}</b></span>:null)}</div>
  </div>;
}
