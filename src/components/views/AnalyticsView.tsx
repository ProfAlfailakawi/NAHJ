import React, { useState } from "react";
import { ArrowDownRight, ArrowUpRight, CheckCircle2, Clock3, Gauge, Info, ShieldCheck, TimerReset } from "lucide-react";
import { PageHeader, SectionTitle } from "../Primitives";
import { DnaRing, DnaDraw, DnaCountUp, dnaStagger } from "../dna";
import { riskLabel, measureBasis, trendReason, weekdayLabel, weekdayShort, hoursLabel } from "../../lib/labels";

/*
 * شاشة الأثر.
 *
 * كانت كل أرقامها ثوابت: 412 مهمة، 84.5 ساعة، 78.4% أتمتة، ومنحنى أسبوعٍ مكتوب
 * بخمس نقاط. صارت تعرض ما يُشتق من المخزن وحده — وتقول «لا قياس بعد» حين لا
 * توجد بيانات، بدل أن تملأ الفراغ برقم.
 */

export interface Measure {
  value: number | null;
  basis: string;
  sampleSize: number;
}

export type AnalyticsData = {
  kpis: {
    totalTasksCompleted: number;
    totalHoursSaved: number;
    automationRatePercent: number | null;
    shadowMatchRatePercent: number | null;
    errorRatePercent: number | null;
    humanTakeoverPercent: number | null;
    avgProcessDurationMin: number | null;
    institutionalCoverageScore: number | null;
  };
  evidence?: Record<string, Measure>;
  trend?: { available: boolean; reason: string; points: { day: string; label: string; events: number }[] };
  riskDistribution: { low: number; medium: number; high: number; critical?: number; total?: number };
  topSkillsByUsage: { name: string; usageCount: number; hoursSaved: number; successRate: number; reliabilityTier: string }[];
  generatedAt?: string;
};

type Props = { lang: "ar" | "en"; data: AnalyticsData };

/** قيمةٌ قد لا تكون موجودة. `null` تُعرض «—» لا صفراً — والفرق بينهما كل شيء. */
const show = (value: number | null | undefined, suffix = "") =>
  value === null || value === undefined ? "—" : `${value}${suffix}`;

/**
 * مقياسٌ مع أساسه.
 *
 * الرقم وحده لا يُراجَع: «94%» من ماذا وعلى كم حالة؟ الأساس وحجم العيّنة خلف
 * أيقونة، فلا يزاحمان الرقم ولا يغيبان عمّن يسأل.
 */
function Metric({ icon, value, label, measure, ar }: { icon: React.ReactNode; value: string; label: string; measure?: Measure; ar: boolean }) {
  const [open, setOpen] = useState(false);
  const empty = value === "—";
  return (
    <div className={`impact-metric ${empty ? "is-empty" : ""}`}>
      <span>{icon}</span>
      <strong>{value}</strong>
      <small>{label}</small>
      {measure && (
        <button type="button" className="metric-basis-toggle" onClick={() => setOpen(v => !v)}
          aria-label={ar ? "أساس القياس" : "Measurement basis"} title={ar ? "أساس القياس" : "Measurement basis"}>
          <Info />
        </button>
      )}
      {measure && open && (
        <div className="metric-basis" role="note">
          <p>{measureBasis(measure.basis, ar)}</p>
          <small>{ar ? "حجم العيّنة" : "Sample"}: {measure.sampleSize}</small>
        </div>
      )}
    </div>
  );
}

export function AnalyticsView({ lang, data }: Props) {
  const ar = lang === "ar";
  const evidence = data.evidence || {};
  const trend = data.trend;
  const max = Math.max(...(trend?.points || []).map(point => point.events), 1);
  const risk = data.riskDistribution;
  const riskTotal = risk.total ?? (risk.low + risk.medium + risk.high + (risk.critical || 0));

  return (
    <div className="page-enter">
      <PageHeader
        eyebrow={ar?"الأثر والعائد":"IMPACT / ROI"}
        title={ar ? "الأثر، لا عدد الرسائل." : "Measure outcomes, not messages."}
        hint={ar
          ? "كل رقم هنا مشتقّ من عمل مؤسستك. وما لا يمكن اشتقاقه يُقال إنه غير مقيس — لا يُملأ برقم."
          : "Every number is derived from your own work. What cannot be derived is reported as unmeasured."}
      />

      <div className="impact-layout">
        <section className="impact-hero surface">
          <DnaRing className="impact-ring" value={data.kpis.automationRatePercent} size={176} stroke={12}
            sublabel={ar ? "أتمتة" : "automation"} draw playKey="impact:ring"
            ariaLabel={ar ? `نسبة الأتمتة ${show(data.kpis.automationRatePercent, "%")}` : `Automation rate ${show(data.kpis.automationRatePercent, "%")}`} />
          <div className="impact-hero-copy">
            <em>{ar ? "منذ الاعتماد" : "SINCE ADOPTION"}</em>
            <strong><DnaCountUp value={data.kpis.totalTasksCompleted} format={n => n.toLocaleString("en-US")} playKey="impact:total" /></strong>
            <span>{ar ? "مرة تنفيذ موثّقة" : "recorded executions"}</span>
            <span className="impact-hours"><Clock3 aria-hidden="true" /> <DnaCountUp value={data.kpis.totalHoursSaved} format={n => hoursLabel(n, ar)} playKey="impact:hours" /></span>
          </div>
          <div className="impact-badges">
            <span title={ar ? "نسبة الأتمتة" : "Automation rate"}><ArrowUpRight aria-hidden="true" /><small>{ar ? "أتمتة" : "Automation"}</small> {show(data.kpis.automationRatePercent, "%")}</span>
            <span title={ar ? "تطابق قرار نهج مع قرار الموظف" : "Shadow match"}><ShieldCheck aria-hidden="true" /><small>{ar ? "توافق مع الموظف" : "Shadow"}</small> {show(data.kpis.shadowMatchRatePercent, "%")}</span>
            <span title={ar ? "نسبة الخطأ" : "Error rate"}><ArrowDownRight aria-hidden="true" /><small>{ar ? "خطأ" : "Errors"}</small> {show(data.kpis.errorRatePercent, "%")}</span>
          </div>
        </section>

        <section className="impact-metrics surface-strong">
          <Metric ar={ar} icon={<Gauge />} value={show(data.kpis.institutionalCoverageScore, "%")}
            label={ar ? "تشغيل المهارات" : "activation"} measure={evidence.activationRatePercent} />
          <Metric ar={ar} icon={<Clock3 />} value={show(data.kpis.avgProcessDurationMin, ar ? " د" : "m")}
            label={ar ? "متوسط دقائق إنجاز العملية" : "avg. minutes per process"} measure={evidence.avgProcessDurationMin} />
          <Metric ar={ar} icon={<TimerReset />} value={show(data.kpis.humanTakeoverPercent, "%")}
            label={ar ? "استلام بشري" : "takeover"} measure={evidence.humanTakeoverPercent} />
          <Metric ar={ar} icon={<CheckCircle2 />} value={show(data.kpis.shadowMatchRatePercent, "%")}
            label={ar ? "توافق قرار نهج مع الموظف" : "shadow match"} measure={evidence.shadowMatchRatePercent} />
        </section>

        <section className="weekly-visual surface-strong">
          <SectionTitle title={ar ? "نبض الأسبوع" : "Week pulse"}
            meta={trend?.available ? (ar ? "من سجلّ التدقيق" : "from the audit trail") : undefined} />
          {/*
            * منحنى مخترع على مؤسسة لم تبدأ بعد هو أول كذبة يراها المشتري. حين لا
            * يكفي التاريخ يُقال السبب ويُترك المكان فارغاً.
          */}
          {trend?.available ? (
            <>
            <DnaDraw className="bars" role="list" aria-label={ar ? "الأحداث لكل يوم" : "Events per day"} playKey="impact:week">
              {trend.points.map((point, index) => (
                <div key={point.day} role="listitem" className={point.events === max && max > 0 ? "is-peak" : ""}
                  title={`${weekdayLabel(point.day, point.label, ar)}: ${point.events} ${ar ? "حدث" : "events"}`}
                  aria-label={`${weekdayLabel(point.day, point.label, ar)}: ${point.events} ${ar ? "حدث" : "events"}`}>
                  <span className="dna-rise" style={{ height: `calc((100% - 46px) * ${Math.max(0.06, point.events / max)})`, ...dnaStagger(index) }} />
                  <b>{point.events}</b>
                  <small title={weekdayLabel(point.day, point.label, ar)}><bdi className="wd-long">{weekdayLabel(point.day, point.label, ar)}</bdi><bdi className="wd-short" aria-hidden="true">{weekdayShort(point.day, point.label, ar)}</bdi></small>
                </div>
              ))}
            </DnaDraw>
            <p className="bars-axis"><span>{ar ? "الأعلى" : "Peak"}: <b>{max}</b></span><span>{ar ? "أحداث التدقيق في اليوم" : "Audit events per day"}</span><span>0</span></p>
            </>
          ) : (
            <div className="metric-unavailable">
              <Info />
              <p>{trendReason(trend?.reason || "", ar) || (ar ? "لا بيانات كافية بعد." : "Not enough data yet.")}</p>
            </div>
          )}
        </section>

        <section className="risk-visual surface">
          <SectionTitle title={ar ? "توزيع المخاطر" : "Risk distribution"}
            meta={ar ? `${riskTotal} مهارة` : `${riskTotal} skills`} />
          {riskTotal > 0 ? (<>
            <DnaDraw className="risk-bar" role="img" playKey="impact:risk"
              aria-label={ar ? `منخفض ${risk.low}، متوسط ${risk.medium}، مرتفع ${risk.high}` : "risk distribution"}>
              {([["low", risk.low], ["medium", risk.medium], ["high", risk.high], ["critical", risk.critical || 0]] as const).map(([level, count]) =>
                count > 0 ? (
                  <span key={level} className={`risk-seg risk-${level} dna-grow`} style={{ width: `${(count / riskTotal) * 100}%`, ...dnaStagger(["low", "medium", "high", "critical"].indexOf(level)) }}
                    title={`${level}: ${count}`}>{count}</span>
                ) : null,
              )}
            </DnaDraw>
            <ul className="risk-legend">
              {([["low", risk.low], ["medium", risk.medium], ["high", risk.high], ["critical", risk.critical || 0]] as const).map(([level, count]) => (
                <li key={level}><i className={`risk-seg risk-${level}`} /><span>{riskLabel(level, ar)}</span><b>{count}</b><small>{Math.round((count / riskTotal) * 100)}%</small></li>
              ))}
            </ul>
          </>) : (
            <div className="metric-unavailable"><Info /><p>{ar ? "لا مهارات موثّقة بعد." : "No codified skills yet."}</p></div>
          )}
        </section>

        <section className="top-skill-visual surface">
          <SectionTitle title={ar ? "أكثر المهارات أثرًا" : "Top skills"} />
          {data.topSkillsByUsage.length ? (
            <DnaDraw className="top-skills" playKey="impact:top">
              {data.topSkillsByUsage.slice(0, 5).map((skill, index) => (
                <div key={skill.name}>
                  <span>{index + 1}</span>
                  <div>
                    <strong>{skill.name}</strong>
                    <small>{skill.usageCount} · {hoursLabel(skill.hoursSaved, ar)}</small>
                    <span className="ts-bar" aria-hidden="true"><i className="dna-grow" style={{ ...dnaStagger(index), width: `${Math.max(3, (skill.usageCount / Math.max(1, ...data.topSkillsByUsage.slice(0, 5).map(x => x.usageCount))) * 100)}%` }} /></span>
                  </div>
                  <b>{skill.successRate}%</b>
                </div>
              ))}
            </DnaDraw>
          ) : (
            <div className="metric-unavailable"><Info /><p>{ar ? "لا مهارات بعد." : "No skills yet."}</p></div>
          )}
        </section>
      </div>
    </div>
  );
}
