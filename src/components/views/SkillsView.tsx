import React,{useEffect,useId,useMemo,useState} from "react";
import { AlertTriangle, ArrowDownToLine, BrainCircuit, Check, CircleDot, GitCommitVertical, X, CirclePause, FileText, History, ShieldCheck, Sparkles, UserPlus, Zap } from "lucide-react";
import { api, ApiError, apiOrNull } from "../../lib/api";
import { Dialog } from "../Dialog";
import { ManualPrintOverlay } from "../ManualPrintOverlay";
import { isAppleNativeShell } from "../../lib/platform";
import type { AuditEvent, AutonomyLevel, Skill } from "../../types";
import { PromotionCeremony, signerFromAudit } from "../wave/PromotionCeremony";
import { Dt, PageHeader, SectionTitle } from "../Primitives";
import { SkillRunway } from "../Visuals";
import { DnaStepper, DnaTimeline, DnaDraw, type DnaStepState } from "../dna";
import { AutonomyBadge, Term } from "../Explain";
import { riskLabel, hoursLabel, levelLabel, LADDER_NAME_AR } from "../../lib/labels";
import { ladderStep, ladderPlain, ladderYourPart, RISK_PLAIN, SKILL_STATUS_PLAIN } from "../../lib/glossary";
import { useRoleAccess } from "../RoleAccessContext";

export type PromoteOptions={signOff?:boolean;note?:string};
type Props={lang:"ar"|"en";skills:Skill[];onPromote:(id:string,l:AutonomyLevel,options?:PromoteOptions)=>void;onRollback:(id:string,v:number)=>void;onToggleKill:(id:string)=>void;onOpenPeople?:()=>void;onSkillUpdated?:(skill:Skill)=>void;notify?:(text:string,error?:boolean)=>void;audit?:AuditEvent[]};

interface PromotionReviewView{
  fromLevel:number;toLevel:number;upward:boolean;blocked:boolean;missing:string[];
  stats:{testsTotal:number;testsPassed:number;passRate:number|null;shadowCompared:number;shadowMatched:number;shadowAgreement:number|null;driftCount:number;exceptions:number};
  requirements:{key:string;met:boolean;label:string}[];
}

/*
 * مراجعة الترقية قبل الصعود على السُلّم.
 *
 * كان الضغط على رقمٍ أعلى يرفع المهارة فوراً. صار يفتح مراجعةً تعرض ما يبرّر
 * الصعود — نسبة النجاح، والتطابق في الظل، والاستثناءات — وتطلب توقيع المسؤول،
 * وتمنع الترقية حين يغيب الدليل. والخادم يفرض الشروط نفسها.
 */
function PromotionDialog({lang,skill,target,onClose,onConfirm}:{lang:"ar"|"en";skill:Skill;target:number;onClose:()=>void;onConfirm:(o:PromoteOptions)=>void}){
  const ar=lang==="ar";
  const [review,setReview]=useState<PromotionReviewView|null>(null);
  const [loading,setLoading]=useState(true);
  const [signed,setSigned]=useState(false);
  const [note,setNote]=useState("");
  const signId=useId(); const noteId=useId();
  useEffect(()=>{let alive=true;setLoading(true);
    void apiOrNull<{review:PromotionReviewView}>(`/skills/${skill.id}/promotion-review?targetLevel=${target}`).then(d=>{if(alive){setReview(d?.review||null);setLoading(false)}}).catch(()=>{if(alive)setLoading(false)});
    return()=>{alive=false}},[skill.id,target]);
  const pct=(v:number|null)=>v===null?(ar?"لا بيانات":"no data"):`${v}%`;
  const blocked=!review||review.blocked;
  return <Dialog open onClose={onClose} closeLabel={ar?"إغلاق مراجعة الترقية":"Close promotion review"} icon={<ShieldCheck/>}
    eyebrow={ar?"مراجعة الترقية":"Promotion review"}
    title={ar?`ترقية «${skill.name}» إلى ${levelLabel(target,true)} — ${ladderStep(target).plain}`:`Promote “${skill.nameEn||skill.name}” to L${target}`}>
    <p className="decision-muted">{ladderYourPart(target,ar)}</p>
    {loading&&<p className="decision-muted">{ar?"تُحمَّل بيانات التقييم…":"Loading evaluation data…"}</p>}
    {review&&<>
      <dl className="promotion-stats">
        <div><dt>{ar?"نجاح التدرّب":"Practice pass rate"}</dt><dd>{pct(review.stats.passRate)}<small>{review.stats.testsTotal?` ${review.stats.testsPassed}/${review.stats.testsTotal}`:""}</small></dd></div>
        <div><dt>{ar?"توافق قرار نهج مع الموظف":"Shadow agreement"}</dt><dd>{pct(review.stats.shadowAgreement)}<small>{review.stats.shadowCompared?` ${review.stats.shadowMatched}/${review.stats.shadowCompared}`:""}</small></dd></div>
        <div><dt>{ar?"الاستثناءات الموثّقة":"Documented exceptions"}</dt><dd>{review.stats.exceptions}</dd></div>
        <div><dt>{ar?"الموثوقية":"Reliability"}</dt><dd>{skill.reliabilityScore}%</dd></div>
      </dl>
      {review.requirements.length>0&&<ul className="promotion-reqs">{review.requirements.map(r=><li key={r.key} className={r.met?"met":"unmet"}><span aria-hidden="true">{r.met?<Check/>:<X/>}</span>{r.label}<span className="sr-only">{r.met?(ar?" — متحقّق":" — met"):(ar?" — غير متحقّق":" — not met")}</span></li>)}</ul>}
      {review.blocked&&<p className="decision-compliance" role="alert">{ar?"الترقية ممنوعة حتى يكتمل الدليل أعلاه.":"Promotion is blocked until the evidence above is complete."}</p>}
    </>}
    <div className="signoff-row">
      <input id={signId} type="checkbox" checked={signed} onChange={e=>setSigned(e.target.checked)} disabled={blocked}/>
      <label htmlFor={signId}>{ar?"راجعتُ الأرقام أعلاه وأوقّع على هذه الترقية باسمي":"I reviewed the figures above and sign off on this promotion"}</label>
    </div>
    <div className="decision-reason">
      <label htmlFor={noteId}>{ar?"ملاحظة للسجل (اختياري)":"Note for the record (optional)"}</label>
      <textarea id={noteId} rows={2} value={note} onChange={e=>setNote(e.target.value)}/>
    </div>
    <div className="approval-actions">
      <button type="button" onClick={onClose}>{ar?"إلغاء":"Cancel"}</button>
      <button type="button" className="approve" disabled={blocked||!signed} onClick={()=>onConfirm({signOff:true,note:note.trim()})}><ShieldCheck aria-hidden="true"/>{ar?"وقّع ورقِّ":"Sign off & promote"}</button>
    </div>
  </Dialog>;
}

/*
 * دليل الإجراء: ثنائي اللغة، بالتقويم والأرقام المختارة، ومطبوعٌ موقَّع لكل إصدار.
 */
function ManualPanel({lang,skill,onSkillUpdated,notify}:{lang:"ar"|"en";skill:Skill;onSkillUpdated?:(s:Skill)=>void;notify?:(t:string,e?:boolean)=>void}){
  const access=useRoleAccess(); const ar=lang==="ar";
  const [mlang,setMlang]=useState<"ar"|"en"|"both">("ar");
  const [calendar,setCalendar]=useState<"gregorian"|"hijri">("gregorian");
  const [digits,setDigits]=useState<"arab"|"latn">("latn");
  const [version,setVersion]=useState(skill.activeVersion);
  const [signature,setSignature]=useState("");
  const [verdict,setVerdict]=useState<{valid:boolean;reason:string}|null>(null);
  const [drafts,setDrafts]=useState<Record<string,string>>({});
  const ids={lang:useId(),cal:useId(),dig:useId(),ver:useId(),sig:useId()};
  useEffect(()=>{setVersion(skill.activeVersion);setVerdict(null);setDrafts({})},[skill.id,skill.activeVersion]);
  const versions=[...new Set([skill.activeVersion,...(skill.versions||[]).map(v=>v.version)])].sort((a,b)=>b-a);
  const [printUrl,setPrintUrl]=useState<string|null>(null);
  const open=()=>{
    const url=`/api/skills/${encodeURIComponent(skill.id)}/manual?version=${version}&lang=${mlang}&calendar=${calendar}&digits=${digits}`;
    if(isAppleNativeShell()){setPrintUrl(url);return}
    const w=window.open(url,"_blank");
    if(w)w.addEventListener("load",()=>{try{w.focus();w.print()}catch{/* الطباعة من المتصفح */}});
  };
  const verify=async(e:React.FormEvent)=>{e.preventDefault();
    const d=await apiOrNull<{valid:boolean;reason:string}>("/manuals/verify",{method:"POST",body:JSON.stringify({skillId:skill.id,version,signature})});
    setVerdict(d||{valid:false,reason:ar?"تعذّر التحقق":"Could not verify"});
  };
  const saveTranslation=async()=>{
    try{
      const d=await api<{skill:Skill}>(`/skills/${skill.id}/translation`,{method:"POST",body:JSON.stringify({steps:Object.entries(drafts).map(([id,titleEn])=>({id,titleEn}))})});
      onSkillUpdated?.(d.skill);setDrafts({});notify?.(ar?"حُفظ النص الإنجليزي":"English text saved");
    }catch(error){notify?.(error instanceof ApiError?error.message:(ar?"تعذّر الحفظ":"Could not save"),true)}
  };
  return <section className="manual-panel">
    {printUrl&&<ManualPrintOverlay url={printUrl} ar={ar} onClose={()=>setPrintUrl(null)}/>}
    <SectionTitle title={ar?"دليل الإجراء المطبوع":"Printable procedure manual"} meta={`v${version}`}/>
    <div className="manual-options">
      <label htmlFor={ids.ver}>{ar?"الإصدار":"Version"}</label>
      <select id={ids.ver} value={version} onChange={e=>setVersion(Number(e.target.value))}>{versions.map(v=><option key={v} value={v}>v{v}</option>)}</select>
      <label htmlFor={ids.lang}>{ar?"اللغة":"Language"}</label>
      <select id={ids.lang} value={mlang} onChange={e=>setMlang(e.target.value as any)}><option value="ar">العربية</option><option value="en">{ar?"الإنجليزية":"English"}</option><option value="both">{ar?"العربية والإنجليزية":"Arabic + English"}</option></select>
      <label htmlFor={ids.cal}>{ar?"التقويم":"Calendar"}</label>
      <select id={ids.cal} value={calendar} onChange={e=>setCalendar(e.target.value as any)}><option value="gregorian">{ar?"ميلادي":"Gregorian"}</option><option value="hijri">{ar?"هجري (أم القرى)":"Hijri (Umm al-Qura)"}</option></select>
      <label htmlFor={ids.dig}>{ar?"الأرقام":"Digits"}</label>
      <select id={ids.dig} value={digits} onChange={e=>setDigits(e.target.value as any)}><option value="arab">{ar?"هندية":"Arabic-Indic"}</option><option value="latn">{ar?"لاتينية (123)":"Latin (123)"}</option></select>
    </div>
    <button type="button" className="btn-secondary" onClick={open}><FileText aria-hidden="true"/>{ar?"افتح الدليل للطباعة":"Open manual to print"}</button>
    {access.supervise&&<details className="manual-translate">
      <summary>{ar?"النص الإنجليزي للخطوات":"English step text"}</summary>
      {skill.steps.map(step=>{const id=`en_${step.id}`;return <div key={step.id} className="manual-translate-row">
        <label htmlFor={id}>{step.order}. {step.title}</label>
        <input id={id} dir="ltr" lang="en" value={drafts[step.id]??step.titleEn??""} onChange={e=>setDrafts(v=>({...v,[step.id]:e.target.value}))}/>
      </div>})}
      <button type="button" className="btn-secondary" disabled={!Object.keys(drafts).length} onClick={()=>void saveTranslation()}>{ar?"احفظ":"Save"}</button>
    </details>}
    {access.write&&<details className="manual-advanced">
    <summary>{ar?"متقدّم":"Advanced"}</summary>
    <form className="manual-verify" onSubmit={verify}>
      <label htmlFor={ids.sig}>{ar?"تحقّق من توقيع دليلٍ مطبوع":"Verify a printed manual's signature"}</label>
      <input id={ids.sig} dir="ltr" value={signature} onChange={e=>setSignature(e.target.value)} placeholder={ar?"الصق التوقيع الرقمي هنا":"Paste the digital signature"}/>
      <button type="submit" className="btn-secondary" disabled={signature.trim().length<64}>{ar?"تحقّق":"Verify"}</button>
      {verdict&&<p role="status" className={verdict.valid?"verify-ok":"verify-bad"}>{verdict.reason}</p>}
    </form>
    </details>}
  </section>;
}
const LIFECYCLE=["draft","proposed","approved","practicing","shadow","active"];
const EN_STATE={done:"done",current:"current",pending:"upcoming",returned:"returned",blocked:"paused"};
function lifecycleState(status:string,i:number):DnaStepState{
  if(status==="paused")return i===LIFECYCLE.length-1?"blocked":"done";
  const at=LIFECYCLE.indexOf(status);
  return i<at?"done":i===at?(status==="active"?"done":"current"):"pending";
}
const stages=["Observe","Practice","Shadow","Suggest","Prepare","Approval","Autopilot"];

export function SkillsView({lang,skills,onPromote,onRollback,onToggleKill,onOpenPeople,onSkillUpdated,notify,audit}:Props){
  const access=useRoleAccess(); const ar=lang==="ar"; const [selected,setSelected]=useState(skills[0]?.id||"");
  const [promoteTo,setPromoteTo]=useState<number|null>(null);
  /* الدورة تُعرض أولاً ثم السُّلّم: لا مقدّمتان معاً في اللوحة نفسها، والمجموع نحو 4.5 ثانية. */
  const [lifeDoneFor,setLifeDoneFor]=useState("");
  const skill=useMemo(()=>skills.find(s=>s.id===selected)||skills[0],[skills,selected]);
  /* بعد الترقية: الدرجة التي بلغتها المهارة تأخذ هالةً واحدة ثم تستقر. لا تُؤخّر القرار ولا تتكرر عند تبديل المهارة. */
  const prevRung=React.useRef<{id:string;level:number}|null>(null);
  const [justRung,setJustRung]=useState<{id:string;level:number}|null>(null);
  useEffect(()=>{
    if(!skill)return;
    const prev=prevRung.current; prevRung.current={id:skill.id,level:skill.autonomyLevel};
    if(!prev||prev.id!==skill.id||skill.autonomyLevel<=prev.level)return;
    setJustRung({id:skill.id,level:skill.autonomyLevel});
    const t=setTimeout(()=>setJustRung(null),2000);
    return()=>{clearTimeout(t);setJustRung(null)};
  },[skill?.id,skill?.autonomyLevel]);
  /*
   * حفل الترقية: يُنتظر بعد «وقّع ورقِّ» ولا يظهر إلا إن عادت المهارة فعلاً في المستوى الجديد
   * (نجاح الخادم). الرفض لا يغيّر المستوى، فينقضي الانتظار بصمت بعد مهلة.
   */
  const [ceremonyWait,setCeremonyWait]=useState<{id:string;from:number;to:number;since:number}|null>(null);
  const [ceremony,setCeremony]=useState<{id:string;from:number;to:number;since:number}|null>(null);
  useEffect(()=>{
    if(!ceremonyWait)return;
    const s=skills.find(x=>x.id===ceremonyWait.id);
    if(s&&s.autonomyLevel===ceremonyWait.to){setCeremony(ceremonyWait);setCeremonyWait(null);return}
    const t=setTimeout(()=>setCeremonyWait(null),20000);
    return()=>clearTimeout(t);
  },[skills,ceremonyWait]);
  const ceremonySkill=ceremony?skills.find(x=>x.id===ceremony.id):undefined;
  return <div className="page-enter">
    <PageHeader eyebrow={ar?"المهارات / الذاكرة":"SKILLS / MEMORY"} title={ar?"كل ما تعرفه المؤسسة.":"What the organization knows how to do."} hint={ar?"المهارة إجراءٌ من عمل مؤسستك مكتوبٌ بخطواته وقراراته واستثناءاته — لا نصُّ أمرٍ يُكتب لنموذج.":"A skill is verified operational memory — not a prompt."}/>
    <div className="skills-layout">
      <section className="skills-map surface">
        <div className="skills-axis">{stages.map((stage,i)=><span key={stage} title={ar?ladderStep(i).yourPart:stage}>{ar?ladderStep(i).plain.split(" ").slice(0,2).join(" "):stage}</span>)}</div>
        <div className="skills-lanes">
        {(()=>{const lane=(s:Skill)=><button key={s.id} className={`skill-lane ${skill?.id===s.id?"selected":""}`} onClick={()=>{setSelected(s.id);
            /* على الهاتف (أقل من 640px) تقع اللوحة تحت قائمةٍ طويلة فيُنقل إليها؛ من 640 فما فوق هي إلى جانب القائمة فلا تمرير. */
            if(window.matchMedia("(max-width:639px)").matches)requestAnimationFrame(()=>document.querySelector(".skill-inspector")?.scrollIntoView({behavior:"smooth",block:"start"}))}}>
            <div className="skill-lane-head"><span className={`skill-glyph risk-${s.riskLevel}`}><BrainCircuit/></span><div><strong>{ar?<Dt t={s.name} ar={ar}/>:s.nameEn}</strong><small>{s.category}</small></div><b>{s.reliabilityScore}%</b></div><AutonomyBadge level={s.autonomyLevel} compact/>
            <SkillRunway level={s.autonomyLevel} reliability={s.reliabilityScore} ar={ar}/>
          </button>;
          return <>{skills.slice(0,5).map(lane)}{skills.length>5&&<details className="skills-more"><summary>{ar?`عرض الكل (${skills.length})`:`Show all (${skills.length})`}</summary><div className="skills-lanes">{skills.slice(5).map(lane)}</div></details>}</>})()}
        </div>
      </section>
      {skill&&<div className="skill-inspector surface-strong">
        <div className="inspector-hero"><span className={`skill-glyph large risk-${skill.riskLevel}`}><BrainCircuit/></span><div><em>{ar?(SKILL_STATUS_PLAIN[skill.status]||skill.status):skill.status.toUpperCase()}</em><strong>{ar?<Dt t={skill.name} ar={ar}/>:skill.nameEn}</strong><small>v{skill.activeVersion} · {skill.ownerName}</small></div></div>
        <DnaStepper className="skill-lifecycle" size="xs" reveal stepMs={220} playKey="life:skills" onRevealDone={()=>setLifeDoneFor(skill.id)} ariaLabel={ar?"دورة حياة المهارة":"Skill lifecycle"} stateText={ar?undefined:EN_STATE}
          steps={LIFECYCLE.map((st,i)=>({key:st,label:ar?(SKILL_STATUS_PLAIN[st]||st):st,state:lifecycleState(skill.status,i)}))}/>
        <DnaDraw className="reliability-orb" playKey="skills:orb" style={{"--value":`${skill.reliabilityScore}%`} as React.CSSProperties}><strong>{skill.reliabilityScore}%</strong><span>{ar?"موثوقية":"reliability"}</span></DnaDraw>
        <SectionTitle title={ar?<Term k="autonomy">مستوى الاستقلالية</Term>:"Autonomy"} meta={`${skill.autonomyLevel}/6`}/>
        {/*
          * «L4 — Prepare» لا تقول للموظف شيئاً. الجملة تقول ماذا يفعل النظام
          * وماذا يبقى عليه هو — وهو الفرق الذي لا يُفهم من الاسمين إطلاقاً.
        */}
        <div className="autonomy-plain">
          <strong>{ladderPlain(skill.autonomyLevel,ar)}</strong>
          <small>{ladderYourPart(skill.autonomyLevel,ar)}</small>
        </div>
        <DnaStepper className="autonomy-steps" size="sm" reveal stepMs={Math.min(450,Math.max(300,Math.round(2500/(skill.autonomyLevel+2))))} playKey="ladder:skills" justIndex={justRung&&justRung.id===skill.id?justRung.level:null} hold={lifeDoneFor!==skill.id} ariaLabel={ar?"سُلّم الاستقلالية":"Autonomy ladder"} stateText={ar?undefined:EN_STATE}
          steps={stages.map((st,i)=>({key:st,num:i,label:ar?LADDER_NAME_AR[i]:st,title:ar?ladderStep(i).plain:st,state:i<skill.autonomyLevel?"done":i===skill.autonomyLevel?"current":"pending"}))}/>
        <div className="autonomy-chooser" role="group" aria-label={ar?"اختر مستوى الاستقلالية":"Choose autonomy level"}>{stages.map((st,i)=>{const label=ar?`المستوى ${i}: ${ladderStep(i).plain}${i===skill.autonomyLevel?" (الحالي)":i>skill.autonomyLevel?" — يتطلب مراجعة وتوقيعاً":""}`:`Level ${i}: ${st}${i===skill.autonomyLevel?" (current)":i>skill.autonomyLevel?" — requires review and sign-off":""}`;
          return <button key={st} type="button" className={i===skill.autonomyLevel?"active":""} aria-current={i===skill.autonomyLevel?"step":undefined} aria-label={label} title={label} disabled={!access.supervise}
            onClick={()=>{if(i===skill.autonomyLevel)return;if(i>skill.autonomyLevel)setPromoteTo(i);else onPromote(skill.id,i as AutonomyLevel)}}>
            {i<skill.autonomyLevel?<span aria-hidden="true"><Check/></span>:i===skill.autonomyLevel?<span aria-hidden="true"><CircleDot/></span>:<span aria-hidden="true"/>}<small aria-hidden="true">{i}</small></button>})}</div>
        <div className="skill-risk-plain" title={skill.riskLevel}>{ar?(RISK_PLAIN[skill.riskLevel]||skill.riskLevel):riskLabel(skill.riskLevel,false)}</div>
        <div className="skill-mini-metrics"><div><strong>{skill.usageCount}</strong><span>{ar?"تشغيل":"runs"}</span></div><div><strong>{skill.successRate}%</strong><span>{ar?"نجاح":"success"}</span></div><div><strong>{hoursLabel(skill.hoursSavedTotal,ar)}</strong><span>{ar?"وقت":"saved"}</span></div></div>
        <div className="skill-alerts">{skill.isSinglePointOfFailure&&!(skill.backupOwnerNames||[]).length&&<div><AlertTriangle aria-hidden="true"/><span>{ar?`تعتمد على شخص واحد (${skill.ownerName})`:`Single-person dependency (${skill.ownerName})`}</span>{onOpenPeople&&<button type="button" className="spof-nudge" onClick={onOpenPeople}><UserPlus aria-hidden="true"/>{ar?"أسند زميلاً بديلاً":"Assign a backup"}</button>}</div>}{skill.killSwitchActive&&<div className="danger"><CirclePause/><span>{ar?"المهارة متوقفة":"Skill paused"}</span></div>}</div>
        {access.supervise&&<div className="inspector-actions"><button onClick={()=>onToggleKill(skill.id)} className={skill.killSwitchActive?"resume":"danger"}>{skill.killSwitchActive?<Zap/>:<CirclePause/>}{skill.killSwitchActive?(ar?"استئناف":"Resume"):(ar?"إيقاف":"Pause")}</button>{skill.activeVersion>1&&Boolean(skill.versions?.find(v=>v.version===skill.activeVersion-1)?.steps?.length)&&<button onClick={()=>onRollback(skill.id,skill.activeVersion-1)}><History/>{ar?"رجوع":"Rollback"}</button>}</div>}
        {(skill.versions||[]).length>0&&<React.Fragment key={skill.id}><DnaTimeline reveal playKey={`hist:${skill.id}`} className="skill-versions" ariaLabel={ar?"سجل النسخ":"Version history"} maxHeight={260} wrapMeta
          items={[...(skill.versions||[])].sort((a,b)=>b.version-a.version).map(v=>({key:String(v.version),icon:<GitCommitVertical/>,tone:v.version===skill.activeVersion?"accent":"neutral",
            title:<><b>v{v.version}</b> · <Dt t={v.changeSummary} ar={ar}/></>,date:v.createdAt?.slice(0,10),meta:v.approvedBy}))}/></React.Fragment>}
        <ManualPanel lang={lang} skill={skill} onSkillUpdated={onSkillUpdated} notify={notify}/>
      </div>}
    </div>
    {skill&&promoteTo!==null&&<PromotionDialog lang={lang} skill={skill} target={promoteTo} onClose={()=>setPromoteTo(null)} onConfirm={o=>{if(o.signOff)setCeremonyWait({id:skill.id,from:skill.autonomyLevel,to:promoteTo,since:Date.now()});onPromote(skill.id,promoteTo as AutonomyLevel,o);setPromoteTo(null)}}/>}
    {ceremony&&ceremonySkill&&<PromotionCeremony ar={ar} skill={ceremonySkill} from={ceremony.from} to={ceremony.to} at={new Date(ceremony.since)} signer={signerFromAudit(audit,ceremonySkill,ceremony.since)} onClose={()=>setCeremony(null)}/>}
  </div>
}
