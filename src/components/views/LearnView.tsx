import React from "react";
import { AlertTriangle, FileClock, Lightbulb, Radar, Route, Sparkles, UserRoundCheck } from "lucide-react";
import type { LearningProposal } from "../../types";
import { EvidenceSplit, LearningLens } from "../Visuals";
import { Dt, PageHeader, SectionTitle } from "../Primitives";
import { DnaEmpty } from "../dna";
import { useRoleAccess } from "../RoleAccessContext";

type Props={lang:"ar"|"en";proposals:LearningProposal[];onResolve:(proposalId:string,clarificationId:string,answer:string)=>void};

const meta={
  new_skill:{icon:Sparkles,tone:"moss",label:"SKILL",labelAr:"مهارة"},
  conflict:{icon:AlertTriangle,tone:"amber",label:"CONFLICT",labelAr:"تعارض"},
  process_drift:{icon:Route,tone:"rose",label:"DRIFT",labelAr:"انحراف"},
  improvement:{icon:Lightbulb,tone:"sky",label:"BETTER",labelAr:"تحسين"},
  single_person_risk:{icon:UserRoundCheck,tone:"violet",label:"RISK",labelAr:"خطر"},
  outdated_source:{icon:FileClock,tone:"amber",label:"STALE",labelAr:"مصدر قديم"},
} as const;

export function LearnView({lang,proposals,onResolve}:Props){
  const ar=lang==="ar"; const access=useRoleAccess(); const open=proposals.filter(p=>p.status==="pending");
  /* كل رقم على هذه الشاشة يُشتق من الإشارات نفسها — لا ثابت واحد. */
  const observedCases=proposals.reduce((sum,p)=>sum+Number(p.observedCasesCount||0),0);
  const conflicts=proposals.filter(p=>p.type==="conflict"||p.type==="process_drift").length;
  const improvements=proposals.filter(p=>p.type==="improvement").length;
  const resolvedShare=proposals.length?Math.round((proposals.filter(p=>p.status!=="pending").length/proposals.length)*100):0;

  return <div className="page-enter">
    <PageHeader eyebrow={ar?"التعلّم / الإشارات":"LEARN / SIGNALS"} title={ar?"نهج لاحظ شيئًا.":"NAHJ noticed something."} hint={ar?"المشاهدة ليست حقيقة. أنت من يحوّلها إلى معرفة معتمدة.":"Observation becomes truth only after review."}/>
    <div className="learn-layout">
      <div className="learn-radar surface">
        {/*
          * كانت هذه الأرقام الأربعة مكتوبة: 76% و168 و7 و4 — ومعها حلقة الرادار
          * نفسها عند 76 ثابتة. تُشتق الآن من الإشارات المعروضة على الشاشة، فما
          * يراه القارئ في القائمة هو ما تعدّه البطاقات فوقها.
          *
          * و«حصّة المحسوم» هي ما بُتّ فيه من مجموع ما رُصد — لا «كم من العمل
          * معروف»، فتلك لا يعرفها النظام: لا يعلم ما لم يُعرض عليه.
        */}
        <LearningLens draw playKey="learn:lens" progress={resolvedShare} label={proposals.length?undefined:"—"} ar={ar}/>
        <div className="learn-radar-caption"><span>{ar?"من الإشارات محسوم":"signals resolved"}</span></div>
        <div className="signal-quads">
          <Mini value={open.length} label={ar?"بانتظارك":"OPEN"}/>
          <Mini value={observedCases} label={ar?"حالة مرصودة":"OBSERVED"}/>
          <Mini value={conflicts} label={ar?"تعارض":"CONFLICT"}/>
          <Mini value={improvements} label={ar?"تحسين":"BETTER"}/>
        </div>
      </div>
      <section className="learning-feed surface-strong">
        <SectionTitle title={ar?"إشارات اليوم":"Signals"} meta={`${open.length}`}/>
        {open.length===0&&<DnaEmpty icon={<Radar/>} title={ar?"لا إشارات بانتظارك":"No signals waiting"} hint={ar?"حين يلاحظ نهج نمطاً أو تعارضاً جديداً يظهر هنا.":"When NAHJ notices a new pattern or conflict, it appears here."}/>}
        <div className="signal-list">
          {open.map((p)=>{
            const m=meta[p.type]; const Icon=m.icon; const q=p.clarifications?.find(c=>!c.selectedAnswer) || p.clarifications?.[0];
            const a=p.evidence.methodA?.percentage; const b=p.evidence.methodB?.percentage;
            return <article key={p.id} className={`signal-card tone-${m.tone}`}>
              <div className="signal-head"><span className="signal-icon"><Icon/></span><div><em>{ar?m.labelAr:m.label}</em><strong><Dt t={p.title} ar={ar}/></strong></div><b>{p.observedCasesCount}</b></div>
              {(a!==undefined&&b!==undefined)&&<EvidenceSplit a={a} b={b} ar={ar}/>} 
              {q&&<div className="clarify-block"><p><Dt t={q.question} ar={ar}/></p><div>{q.options.map(o=><button key={o} disabled={!access.write} title={access.write?undefined:(ar?"حسابك للمشاهدة فقط.":"Your account is view-only.")} onClick={()=>onResolve(p.id,q.id,o)}><Dt t={o} ar={ar}/></button>)}</div></div>}
              {!q&&p.evidence.details&&<div className="signal-note"><Dt t={p.evidence.details} ar={ar}/></div>}
            </article>
          })}
        </div>
      </section>
    </div>
  </div>
}
function Mini({value,label}:{value:string|number;label:string}){return <div className="signal-mini"><strong>{value}</strong><span>{label}</span></div>}
