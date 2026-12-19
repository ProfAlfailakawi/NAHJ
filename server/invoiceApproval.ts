/*
 * من أين يأتي طلب الاعتماد الحقيقي.
 *
 * أداة MCP «knet_create_invoice» توقف ما فوق حدّ السياسة وتطلب «معرّف طلب موافقة معتمَد» — ولم يكن شيءٌ
 * يفتح ذلك الطلب: القرار لا يُتّخذ لأن لا طلب. هنا يُفتح الطلب (وحالةُ عملٍ له) باسم الحساب الذي استدعى
 * الأداة، فيُنبَّه من يملك حسمه، وبعد اعتماده يُعاد الاستدعاء برمزه فيصدر مرةً واحدة.
 * نصوصه عامّة: لا اسم ولا مبلغ خارج حمولة الطلب التي لا تُقرأ إلا داخل نهج.
 */
import { randomUUID } from "node:crypto";
import { db, persistence, requestAccount } from "./db.ts";
import { countMonthly, evaluate, recordBlock } from "./entitlements.ts";
import { pushApprovalRequested } from "./nativePush.ts";
import { liveChanged } from "./liveApprovals.ts";
import { McpEngine as McpEngineHash } from "./engine/mcpEngine.ts";

/** سقف ما ينتظر من هذا المصدر: عميلٌ منفلت لا يُغرق صندوق القرار. */
export const MAX_PENDING_INVOICE_APPROVALS = 25;

export const openInvoiceApproval: NonNullable<typeof McpEngineHash.approvalGate> = async ({ args, amount, reasonCode, reasonDescription, requiredRole }) => {
  const studentName = String(args.studentName ?? "").trim().slice(0, 120);
  const account = requestAccount.getStore();
  if (!account) return { note: "يلزم حسابٌ مسجَّل الدخول لرفع طلب اعتماد." };
  if (!studentName) return { note: "اسم الطالب مطلوب لرفع طلب اعتماد." };
  const argsHash = McpEngineHash.invoiceArgsHash(args, amount);
  const waiting = db.approvalRequests.filter(a => a.status === "pending" && a.payload?.channel === "mcp");
  /* المنتظر نفسه يُعاد لصاحبه وحده، ولا يرى غيرُه معرّفه. */
  const same = waiting.find(a => a.requestedBy === account.id && a.payload.argsHash === argsHash);
  if (same) return { id: same.id };
  if (waiting.length >= MAX_PENDING_INVOICE_APPROVALS) return { note: "طلبات هذه الأداة المنتظرة بلغت حدّها؛ احسم بعضها أولاً." };

  const limit = account?.role !== "owner" && !db.isDemo ? evaluate("workItemsPerMonth") : null;
  if (limit && !limit.allowed) { recordBlock("workItemsPerMonth", limit); return { note: limit.message }; }
  if (!db.isDemo) countMonthly("workItemsPerMonth");

  const stamp = Date.now();
  const uid = randomUUID();
  const now = new Date(stamp).toISOString();
  const workItem = {
    id: `wi_mcp_${uid}`,
    code: `MC-${String(stamp).slice(-4)}`,
    title: "فاتورة K-Net تنتظر اعتماداً",
    skillId: "",
    skillName: "إصدار فاتورة K-Net",
    contactName: studentName,
    contactPhone: "",
    state: "waiting_approval" as const,
    riskLevel: "high" as const,
    assignedMode: "ai" as const,
    createdAt: now,
    updatedAt: "الآن",
    progressPercent: 75,
    currentStepTitle: "بانتظار القرار",
    details: { channel: "mcp" },
    timeline: [{ time: "الآن", actor: "ai" as const, title: "رفع طلب اعتماد من أداة MCP", details: reasonDescription, badge: reasonCode }],
  };
  db.workItems.unshift(workItem);
  const id = `appr_mcp_${uid}`;
  db.approvalRequests.unshift({
    id,
    workItemId: workItem.id,
    workTitle: workItem.title,
    actionName: "issuePaymentInvoice",
    payload: { channel: "mcp", studentName, amountKwd: amount, argsHash },
    reasonCode,
    reasonDescription,
    riskLevel: "high",
    requiredRole: (requiredRole || "manager") as "manager",
    requestedBy: account.id,
    requestedAt: now,
    status: "pending",
  });
  persistence.flush();
  /* صندوق العرض لا يُنبّه أحداً. التنبيه والبطاقة معاً تحت سقفٍ واحد، وفشل أحدهما لا يُسقط الآخر ولا الطلب. */
  if (!db.isDemo) {
    let timer: ReturnType<typeof setTimeout> | undefined;
    await Promise.race([
      Promise.allSettled([pushApprovalRequested({ id, requiredRole, workTitle: workItem.title, amount, name: studentName }), liveChanged(db.approvalRequests, { opened: [id] })]),
      new Promise(resolve => { timer = setTimeout(resolve, 8_000); }),
    ]);
    if (timer) clearTimeout(timer);
  }
  return { id };
};
