import React, { useEffect, useId, useState } from "react";
import { Check, FileCheck2, Hand, ShieldCheck, TriangleAlert, X } from "lucide-react";
import type { ApprovalRequest } from "../types";
import { apiOrNull } from "../lib/api";
import { fieldLabel, provenanceLabel, reasonLabel, riskLabel, ROLE_LABEL_AR, dataText } from "../lib/labels";
import { Dt } from "./Primitives";
import { Dialog } from "./Dialog";
import { WORK_STATE_PLAIN } from "../lib/glossary";
import { approvalNeedsAdmin, canDecideApproval } from "../lib/roleAccess";
import { useRoleAccess } from "./RoleAccessContext";

/*
 * بوابة الاعتماد — سجلّ قرار لا زرّ موافقة.
 *
 * يرى المعتمِد قبل أن يضغط: أيّ إصدارٍ من المهارة سينفّذ، والدليل الذي بُني عليه
 * الطلب، والقاعدة التي أوقفت التنفيذ، وما الذي سيُكتب على النظام. والسبب إلزاميٌّ
 * حين تكون الخطورة عالية أو حرجة، ويُحفظ مع القرار في سجل التدقيق.
 */

export interface DecisionRecordView {
  skill: { id: string; name: string; version: number; autonomyLevel: number; changeSummary: string } | null;
  policy: { code: string; description: string; riskLevel: string; requiredRole: string; provenance: string };
  evidence: { label: string; value: string }[];
  preview: { field: string; before: string; after: string }[];
  compliance: { preset: string; redactedFields?: string[]; conflictMatches?: string[]; cashAmount?: number; cashLimit?: number } | null;
  reasonRequired: boolean;
}

type Props = {
  lang: "ar" | "en";
  approval: ApprovalRequest | null;
  busy?: boolean;
  /** سبب تعذّر الإجراء الأخير؛ يُقرأ هنا في السطر، لا فوق أزرار القرار. */
  error?: string;
  onClose: () => void;
  onApprove: (id: string, reason: string) => void;
  onReject: (id: string, reason: string) => void;
  onTakeOver: (id: string) => void;
};

export function ApprovalModal({ lang, approval, busy = false, error = "", onClose, onApprove, onReject, onTakeOver }: Props) {
  const ar = lang === "ar";
  const access = useRoleAccess();
  /* قيمة حالةٍ خام («waiting_approval») تُعرض بتسميتها العربية الموجودة؛ وما سواها كما هو. */
  const plainValue = (value: string) => (ar && WORK_STATE_PLAIN[value]) || value;
  const [reason, setReason] = useState("");
  const [record, setRecord] = useState<DecisionRecordView | null>(null);
  const [loading, setLoading] = useState(false);
  const reasonId = useId();
  const reasonHintId = useId();
  const approvalId = approval?.id;

  useEffect(() => {
    setReason("");
    setRecord(null);
    if (!approvalId) return;
    let alive = true;
    setLoading(true);
    void apiOrNull<{ record: DecisionRecordView }>(`/approvals/${approvalId}/record`)
      .then(data => { if (alive) setRecord(data?.record || null); })
      .catch(() => { /* السجل إضافة — تعذّره لا يمنع القرار، والخادم يفرض السبب على أي حال. */ })
      .finally(() => { if (alive) setLoading(false); });
    return () => { alive = false; };
  }, [approvalId]);

  if (!approval) return null;

  const reasonRequired = record?.reasonRequired ?? (approval.riskLevel === "high" || approval.riskLevel === "critical");
  const reasonMissing = reasonRequired && reason.trim().length < 3;
  const risk = riskLabel(approval.riskLevel, ar);
  const canDecide = canDecideApproval(access, approval.requiredRole);

  /* قارئ الشاشة يسمعه من منطقة التنبيه في App؛ وهذا مكانه المرئي. */
  const failure = error ? <span className="decision-error" aria-hidden="true"><TriangleAlert />{error}</span> : null;

  return (
    <Dialog
      open
      onClose={onClose}
      busy={busy}
      closeLabel={ar ? "إغلاق نافذة الاعتماد" : "Close approval dialog"}
      icon={<ShieldCheck />}
      eyebrow={ar ? "بوابة الاعتماد" : "Approval gate"}
      title={canDecide ? (ar ? "قرارك مطلوب" : "Your decision is required") : (ar ? "قرارٌ ينتظر الاعتماد" : "Awaiting approval")}
      className="approval-sheet decision-sheet"
    >
      <div className="approval-object">
        <strong><Dt t={approval.workTitle} ar={ar} /></strong>
        <p><Dt t={approval.reasonDescription} ar={ar} /></p>
        <div>
          <span title={approval.reasonCode}><FileCheck2 aria-hidden="true" />{reasonLabel(approval.reasonCode, ar)}</span>
          <span className={`risk-chip risk-${approval.riskLevel}`}>{risk}</span>
          {approval.requiredRole && <span>{ar ? `يعتمده: ${ROLE_LABEL_AR[approval.requiredRole] || approval.requiredRole}` : `Approver: ${approval.requiredRole}`}</span>}
        </div>
      </div>

      <div className="decision-record" aria-busy={loading}>
        {loading && <p className="decision-muted">{ar ? "يُحمَّل سجل القرار…" : "Loading decision record…"}</p>}
        {record && <>
          <section>
            <h3>{ar ? "المهارة التي ستنفّذ" : "Skill that will execute"}</h3>
            {record.skill
              ? <p><strong><Dt t={record.skill.name} ar={ar} /></strong> · {ar ? "الإصدار" : "version"} v{record.skill.version}{record.skill.changeSummary ? ` — ${dataText(record.skill.changeSummary, ar)}` : ""}</p>
              : <p className="decision-muted">{ar ? "الطلب غير مرتبط بمهارة مسجّلة." : "Not linked to a recorded skill."}</p>}
          </section>
          <section>
            <h3>{ar ? "القاعدة التي أوقفت التنفيذ" : "Policy rule that fired"}</h3>
            <p>{reasonLabel(record.policy.code, ar)} <code className="decision-code">{record.policy.code}</code></p>
            <p className="decision-muted">{provenanceLabel(record.policy.provenance, ar)}</p>
          </section>
          {record.evidence.length > 0 && <section>
            <h3>{ar ? "الدليل" : "Evidence"}</h3>
            <dl className="decision-evidence">{record.evidence.map((item, index) => <React.Fragment key={index}><dt>{item.label}</dt><dd>{item.value}</dd></React.Fragment>)}</dl>
          </section>}
          {record.preview.length > 0 && <section>
            <h3>{ar ? "ما سيُنفَّذ عند الاعتماد" : "What executes on approval"}</h3>
            <table className="decision-preview">
              <thead><tr><th scope="col">{ar ? "الحقل" : "Field"}</th><th scope="col">{ar ? "قبل" : "Before"}</th><th scope="col">{ar ? "بعد" : "After"}</th></tr></thead>
              <tbody>{record.preview.map((line, index) => <tr key={index}><th scope="row" title={line.field}>{fieldLabel(line.field, ar)}</th><td>{plainValue(line.before)}</td><td><ins>{plainValue(line.after)}</ins></td></tr>)}</tbody>
            </table>
          </section>}
          {record.compliance?.redactedFields?.length ? <p className="decision-compliance">{ar ? `حُجبت بيانات المريض في المعاينة: ${record.compliance.redactedFields.map(f => fieldLabel(f)).join("، ")}` : `Patient data redacted in preview: ${record.compliance.redactedFields.join(", ")}`}</p> : null}
        </>}
      </div>

      {canDecide && <div className="decision-reason">
        <label htmlFor={reasonId}>
          {ar ? "سبب قرارك" : "Reason for your decision"}{reasonRequired ? <b aria-hidden="true"> *</b> : <small>{ar ? " (اختياري)" : " (optional)"}</small>}
        </label>
        <textarea
          id={reasonId}
          value={reason}
          onChange={event => setReason(event.target.value)}
          rows={2}
          maxLength={1000}
          required={reasonRequired}
          aria-required={reasonRequired}
          aria-invalid={reasonMissing && reason.length > 0}
          aria-describedby={reasonHintId}
          placeholder={ar ? "مثال: راجعتُ المستندات وطابقت الرسوم مع اللائحة" : "e.g. Reviewed documents and matched fees to policy"}
        />
        <small id={reasonHintId}>{reasonRequired
          ? (ar ? `مطلوب لأن الطلب «${risk}». يُحفظ مع القرار في سجل التدقيق.` : `Required for ${risk.toLowerCase()} requests. Stored with the decision in the audit trail.`)
          : (ar ? "يُحفظ مع القرار في سجل التدقيق." : "Stored with the decision in the audit trail.")}</small>
        {failure}
      </div>}

      {!canDecide && <p className="decision-muted" role="note">{!access.write
        ? (ar ? "حسابك للمشاهدة فقط، فلا يعتمد ولا يرفض." : "Your account is view-only; it cannot approve or reject.")
        : approvalNeedsAdmin(approval.requiredRole)
          ? (ar ? "يعتمد هذا الطلب مشرف المؤسسة." : "The organisation's supervisor decides this request.")
          : (ar ? "يعتمد هذا الطلب المشرف أو المدير." : "A supervisor or manager decides this request.")}{failure}</p>}
      {access.write && <div className="approval-actions">
        <button type="button" disabled={busy} onClick={() => onTakeOver(approval.workItemId)}><Hand aria-hidden="true" />{ar ? "استلم الحالة" : "Take over"}</button>
        {canDecide && <button type="button" disabled={busy || reasonMissing} className={`approve ${reasonMissing ? "needs-reason" : ""}`} onClick={() => onApprove(approval.id, reason.trim())}><Check aria-hidden="true" />{ar ? "اعتمد ونفّذ" : "Approve & execute"}{reasonMissing && <small className="approve-need">{ar ? "اكتب السبب أولاً" : "Add a reason first"}</small>}</button>}
      </div>}
      {canDecide && <div className="reject-row">
        <button type="button" disabled={busy || reasonMissing} onClick={() => onReject(approval.id, reason.trim())}><X aria-hidden="true" />{ar ? "ارفض الطلب" : "Reject"}</button>
      </div>}
    </Dialog>
  );
}
