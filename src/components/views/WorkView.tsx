import React,{useEffect,useLayoutEffect,useMemo,useRef,useState} from "react";
import { Hand, PauseCircle, Play, ShieldAlert, UserRound, Waypoints } from "lucide-react";
import { NahjGlyph } from "../Brand";
import type { WorkItem } from "../../types";
import { Dt, PageHeader, SectionTitle } from "../Primitives";
import { DnaStepper, DnaTimeline, DnaDraw, DnaSegmented, dnaStagger, type DnaStep } from "../dna";
import { WorkRiver } from "../wave/WorkRiver";
import { workStatePlain } from "../../lib/glossary";
import { timelineBadgeLabel, dataText } from "../../lib/labels";
import { useRoleAccess } from "../RoleAccessContext";

const WORK_FLOW=["queued","collecting_data","waiting_documents","waiting_approval","executing","completed"];
const EN_STATE={done:"done",current:"current",pending:"upcoming",returned:"returned",blocked:"paused"};
export const workStepText=(ar:boolean)=>ar?undefined:EN_STATE;
/**
 * مراحل الحالة من `state` وحده؛ «رُفعت» تُرسم عقدةً مُرجَعة.
 * ثلاث حالات لا موضع لها في المسار الخطي: «تحتاج قرارك» بوابة الاعتماد نفسها فتُرسم موقوفةً عندها،
 * و«استلمها موظف» و«جارية» لا تدلّ على محطة فتُرسم عقدةً واحدة بتسميتها الصادقة — لا تقدّمَ يُخترع ولا «لم تبدأ».
 */
export function workSteps(state:string,ar:boolean):DnaStep[]{
  const label=(st:string)=>workStatePlain(st, ar);
  if(state==="escalated")return [
    {key:"queued",label:label("queued"),state:"done"},
    {key:"escalated",label:label("escalated"),state:"returned"},
    {key:"completed",label:label("completed"),state:"pending"},
  ];
  if(state==="needs_human_decision"){
    const gate=WORK_FLOW.indexOf("waiting_approval");
    return WORK_FLOW.map((st,i)=>i===gate?{key:"needs_human_decision",label:label("needs_human_decision"),state:"blocked"}:{key:st,label:label(st),state:i<gate?"done":"pending"});
  }
  if(state==="human_takeover")return [{key:state,label:label(state),state:"blocked"}];
  if(state==="in_progress")return [{key:state,label:label(state),state:"current"}];
  const at=WORK_FLOW.indexOf(state);
  if(at<0)return [{key:state,label:label(state),state:"pending"}];
  return WORK_FLOW.map((st,i)=>({key:st,label:label(st),state:i<at||(state==="completed"&&i===at)?"done":i===at?"current":"pending"}));
}

type Props={lang:"ar"|"en";items:WorkItem[];onTakeOver:(id:string)=>void;onResume:(id:string)=>void;onApproval:(id:string)=>void;approvalByWork:Record<string,string>};
/* iPhone Duo مفتوحاً بالعرض «كتاب»: القائمة صفحة والحالة صفحة، ولا شيء يعبر المفصل. */
const SPREAD_QUERY="(orientation: landscape) and (min-width: 721px) and (max-width: 1000px) and (min-height: 480px)";
function useSpread(ref:React.RefObject<HTMLDivElement|null>){
  const [columns,setColumns]=useState<string|null>(null);
  useLayoutEffect(()=>{
    const query=window.matchMedia(SPREAD_QUERY);
    const measure=()=>{
      const el=ref.current; const root=document.documentElement;
      if(!el||!query.matches||root.dataset.device!=="duo"){setColumns(null);return}
      const box=(el.parentElement||el).getBoundingClientRect(); /* العنصر نفسه display:contents في تخطيط الكتاب. */
      const native=(window as unknown as {__DUO_NATIVE_GEOMETRY__?:{width:number;divisions:{x:number;width:number;height:number}[]}}).__DUO_NATIVE_GEOMETRY__;
      const fold=native?.divisions.find(d=>d.height>d.width&&d.width>=0);
      /* داخل التطبيق ينتهي العرض قبل عمود الساعة، فالمفصل منتصف الشاشة لا منتصف الصفحة. */
      const spine=fold&&native?(fold.x+fold.width/2)*root.clientWidth/native.width:Math.min(screen.width,window.innerWidth+90)/2;
      const left=spine-16-box.left, right=box.right-spine-16;
      const rtl=getComputedStyle(el).direction==="rtl";
      setColumns(left>=240&&right>=240?(rtl?`${right}px ${left}px`:`${left}px ${right}px`):null);
    };
    measure();
    window.addEventListener("resize",measure);
    document.documentElement.addEventListener("duonativegeometrychange",measure);
    return()=>{window.removeEventListener("resize",measure);document.documentElement.removeEventListener("duonativegeometrychange",measure)};
  },[ref]);
  return columns;
}

/* ما يضيع مكانك: الحالة المختارة والتصفية وموضع التمرير تبقى للجلسة (عرضٌ فقط). */
const UI_KEY="nahj-work-ui";
type WorkUi={selectedId?:string;filter?:"all"|"live"|"approval"|"done";view?:"river"|"list";shown?:number;queueTop?:number};
const readUi=():WorkUi=>{try{return JSON.parse(sessionStorage.getItem(UI_KEY)||"{}")}catch{return {}}};
const saveUi=(patch:WorkUi)=>{try{sessionStorage.setItem(UI_KEY,JSON.stringify({...readUi(),...patch}))}catch{/* تخزينٌ مقفل: لا شيء يضيع غير الموضع */}};

export function WorkView({lang,items,onTakeOver,onResume,onApproval,approvalByWork}:Props){
  const access=useRoleAccess(); const ar=lang==="ar"; const [saved]=useState(readUi); const [selectedId,setSelectedId]=useState(saved.selectedId||items[0]?.id||"");
  const layoutRef=useRef<HTMLDivElement>(null); const queueRef=useRef<HTMLElement>(null); const columns=useSpread(layoutRef);
  /* المقدّمة الكاملة تُعرض للحالة الأولى في الجلسة فقط؛ الحالات التالية تُعرض بحالتها النهائية فوراً. */
  const [riverDone,setRiverDone]=useState(false);
  /* أول بيانات تصل تُعتمد حالةً مختارة؛ بعدها إعادة ترتيب الاستطلاع لا تُغيّر المختارة ولا تُشغّل مقدّمة لحالةٍ لم يخترها أحد. */
  if(!selectedId&&items[0])setSelectedId(items[0].id);
  const item=useMemo(()=>items.find(w=>w.id===selectedId)||items[0],[items,selectedId]);
  /* مئة حالة وأكثر في عمودٍ واحد تُضيّع المهمّ: مرشّحٌ سريع ودفعاتٌ تُفتح بزرّ. */
  const [filter,setFilter]=useState<"all"|"live"|"approval"|"done">(saved.filter||"all"); const [shown,setShown]=useState(saved.shown||24);
  const matches=(w:WorkItem)=>filter==="all"||(filter==="live"?w.state!=="completed"&&w.state!=="waiting_approval"&&w.state!=="escalated":filter==="approval"?w.state==="waiting_approval"||w.state==="escalated":w.state==="completed");
  const filtered=useMemo(()=>items.filter(matches),[items,filter]); // eslint-disable-line react-hooks/exhaustive-deps
  const counts={all:items.length,live:items.filter(w=>w.state!=="completed"&&w.state!=="waiting_approval"&&w.state!=="escalated").length,approval:items.filter(w=>w.state==="waiting_approval"||w.state==="escalated").length,done:items.filter(w=>w.state==="completed").length};
  /* «النهر» عرضٌ بديل؛ القمع والقائمة كما كانا بزرّ واحد. */
  const [view,setView]=useState<"river"|"list">(saved.view||"river");
  useEffect(()=>saveUi({selectedId,filter,view,shown}),[selectedId,filter,view,shown]);
  const spread=columns!==null;
  useEffect(()=>{if(spread&&queueRef.current)queueRef.current.scrollTop=readUi().queueTop||0},[spread]);
  const tabs:[typeof filter,string][]=[["all",ar?"الكل":"All"],["live",ar?"جارية بلا قرار":"Running, no decision"],["approval",ar?"تحتاج قراراً":"Needs a decision"],["done",ar?"مكتملة":"Completed"]];
  return <div className="page-enter">
    <PageHeader eyebrow={ar?"العمل / مباشر":"WORK / LIVE"} title={ar?"العمل يتحرك أمامك.":"Watch the work move."} hint={ar?"كل حالة لها مسار، قرار، مصدر، وإنسان يستطيع الاستلام فورًا.":"Every case has a path, evidence, and a human takeover switch."}/>
    <div ref={layoutRef} className={`work-layout${spread?" work-spread":""}`} style={columns?{gridTemplateColumns:columns}:undefined}>
      <section ref={queueRef} className="work-queue surface" onScroll={e=>{if(spread)saveUi({queueTop:e.currentTarget.scrollTop})}}>
        <SectionTitle title={ar?"الجاري":"Live"} meta={ar?`${items.filter(i=>i.state!=="completed").length} لم تكتمل بعد`:`${items.filter(i=>i.state!=="completed").length} not completed`}/>
        {items.length>0&&<DnaSegmented className="work-view-switch" ariaLabel={ar?"طريقة عرض الحالات":"Cases view"} value={view} onChange={setView}
          options={[{value:"river",label:ar?"النهر":"River"},{value:"list",label:ar?"القمع والقائمة":"Funnel & list"}]}/>}
        {items.length>0&&view==="river"&&<WorkRiver ar={ar} items={items} selectedId={item?.id} onSelect={id=>{setSelectedId(id);
          if(window.matchMedia("(max-width:639px)").matches)requestAnimationFrame(()=>document.querySelector(".work-focus")?.scrollIntoView({behavior:"smooth",block:"start"}))}}/>}
        {(view==="list"||items.length===0)&&<>
        {items.length>0&&(()=>{const stages=[...WORK_FLOW,...(items.some(w=>w.state==="escalated")?["escalated"]:[])];const max=Math.max(1,...stages.map(st=>items.filter(w=>w.state===st).length));
          return <DnaDraw className="work-funnel" role="list" aria-label={ar?"عدد الحالات في كل مرحلة":"Cases per stage"} playKey="work:funnel">
            {stages.map((st,si)=>{const n=items.filter(w=>w.state===st).length;return <div role="listitem" key={st} className={`${n?"has":""} ${st==="escalated"?"esc":""}`}><small>{workStatePlain(st,ar)}</small><span aria-hidden="true"><i className="dna-grow" style={{width:`${n?Math.max(4,n/max*100):0}%`,...dnaStagger(si)}}/></span><b>{n}</b></div>})}
          </DnaDraw>})()}
        <div className="work-filters" role="tablist" aria-label={ar?"تصفية الحالات":"Filter cases"}>{tabs.map(([key,label])=><button key={key} type="button" role="tab" aria-selected={filter===key} className={filter===key?"active":""} onClick={()=>{setFilter(key);setShown(24)}}>{label}<b>{counts[key]}</b></button>)}</div>
        <div className="work-queue-list">{filtered.slice(0,shown).map(w=><button key={w.id} className={`queue-card ${item?.id===w.id?"selected":""}`} onClick={()=>{setSelectedId(w.id);
          /* على الهاتف (أقل من 640px) تقع اللوحة تحت قائمةٍ طويلة فيُنقل إليها؛ من 640 فما فوق هي إلى جانب القائمة فلا تمرير. */
          if(window.matchMedia("(max-width:639px)").matches)requestAnimationFrame(()=>document.querySelector(".work-focus")?.scrollIntoView({behavior:"smooth",block:"start"}))}}>
          <div><span className={`risk-dot risk-${w.riskLevel}`}/><b>{w.code}</b><em>{w.assignedMode==="ai"?<NahjGlyph/>:<UserRound/>}</em></div>
          <strong>{w.contactName||w.title}</strong><small><Dt t={w.currentStepTitle} ar={ar}/></small>
          <DnaStepper size="xs" steps={workSteps(w.state,ar)} stateText={workStepText(ar)} ariaLabel={workStatePlain(w.state, ar)}/>
        </button>)}</div>
        {filtered.length>shown&&<button type="button" className="btn-secondary work-more" onClick={()=>setShown(v=>v+24)}>{ar?`عرض المزيد (${Math.min(24,filtered.length-shown)} من ${filtered.length-shown} متبقية)`:`Show more (${Math.min(24,filtered.length-shown)} of ${filtered.length-shown} left)`}</button>}
        {filtered.length===0&&<p className="decision-muted">{ar?"لا حالات في هذا التصنيف.":"No cases in this group."}</p>}
        </>}
      </section>
      {!item&&spread&&<section className="work-focus surface-strong work-empty"><Waypoints aria-hidden="true"/><h2>{ar?"لا حالة مختارة":"No case selected"}</h2>
        <p className="decision-muted">{ar?"حين تبدأ حالة تظهر في الصفحة المقابلة، وتفاصيلها هنا: مسارها، وما يحدث الآن، ومن يستطيع استلامها.":"Cases appear on the facing page; their path, current step and takeover control open here."}</p></section>}
      {item&&<section key={spread?item.id:"focus"} className="work-focus surface-strong">
        <div className="work-focus-top"><div><em>{item.code}</em><h2>{item.contactName||item.title}</h2><span><Dt t={item.skillName} ar={ar}/></span></div><div className={`mode-orb ${item.assignedMode}`}><span>{item.assignedMode==="ai"?<NahjGlyph/>:<UserRound/>}</span><small>{item.assignedMode==="ai"?(ar?"نهج":"AI"):(ar?"موظف":"HUMAN")}</small></div></div>
        <div className="work-focus-river"><DnaStepper size="sm" reveal={item.id===selectedId} playKey="work:river" onRevealDone={()=>setRiverDone(true)} steps={workSteps(item.state,ar)} stateText={workStepText(ar)} ariaLabel={ar?"مراحل الحالة":"Case stages"}/><strong>{item.progressPercent}%</strong></div>
        <div className="work-now"><Waypoints/><span><small>{ar?"الآن":"NOW"}</small><strong><Dt t={item.currentStepTitle} ar={ar}/></strong></span></div>
        <DnaTimeline reveal hold={!riverDone} playKey="work:timeline" className="work-timeline" ariaLabel={ar?"سجل الحالة":"Case timeline"} wrapMeta items={item.timeline.slice(0,5).map((t,i)=>({key:`${t.time}-${i}`,
          icon:t.actor==="ai"?<NahjGlyph/>:t.actor==="human"?<UserRound/>:<Waypoints/>,tone:t.actor==="ai"?"accent":t.actor==="human"?"sky":"neutral",
          title:<><Dt t={t.title} ar={ar}/>{t.badge&&<span className="work-tl-badge" title={t.badge}>{timelineBadgeLabel(t.badge,ar)}</span>}</>,date:t.time,meta:t.details?dataText(t.details,ar):undefined}))}/>
        <div className="work-actions">
          {approvalByWork[item.id]&&<button className="approval-cta" onClick={()=>onApproval(approvalByWork[item.id])}><ShieldAlert/>{ar?"قرار مطلوب":"Decision required"}</button>}
          {access.write&&(item.assignedMode==="ai"?<button className="human-cta" onClick={()=>onTakeOver(item.id)}><Hand/>{ar?"استلم":"Take over"}</button>:<button className="ai-cta" onClick={()=>onResume(item.id)}><Play/>{ar?"أعد نهج":"Resume AI"}</button>)}
        </div>
      </section>}
    </div>
  </div>
}
