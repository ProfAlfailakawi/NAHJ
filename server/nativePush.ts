import { createHash } from "node:crypto";
import { Router, type Response } from "express";
import { openDatabase } from "./persistence.ts";
import type { AuthenticatedRequest } from "./auth.ts";
import {
  APNS_TOKEN_PATTERN, createApnsSender, type ApnsSender, type PushMessage,
} from "./apnsPush.ts";
import { registerLiveRoutes, setLiveSender } from "./liveApprovals.ts";

/*
 * تنبيهاتُ تطبيق iOS (APNs).
 *
 * داخل التطبيق يسجّل الجهازُ نفسه لدى Apple بلمسةٍ واحدة على «فعّل التنبيهات»،
 * فيُحفظ توكنه هنا مربوطاً بالحساب. ومن ثَمّ كل إشعارٍ شخصيّ يُسجَّل في طابور
 * الإشعارات (notify.ts) يصل كذلك إلى أجهزة صاحبه، وكل طلب اعتمادٍ جديد يصل إلى
 * من يملك حسمه.
 *
 * ثلاث قواعد:
 *   ١. بلا مفتاح APNs في البيئة لا شيء يُرسل ولا خطأ يظهر (no-op صامت).
 *   ٢. التوكن الذي ترفضه Apple (410 / BadDeviceToken / Unregistered) يُحذف.
 *   ٣. الإرسال لا يُعطّل الطلب: يُطلق ولا يُنتظر، وفشله لا يُسقط شيئاً.
 */

let schemaReady = false;

function ensurePushSchema(): void {
  if (schemaReady) return;
  openDatabase().exec(`
    CREATE TABLE IF NOT EXISTS push_devices (
      token TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      platform TEXT NOT NULL DEFAULT 'ios',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_push_devices_account ON push_devices(account_id);
    CREATE TABLE IF NOT EXISTS live_activity_tokens (
      token TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      arabic INTEGER NOT NULL DEFAULT 1,
      last TEXT,
      created_at TEXT NOT NULL
    );
  `);
  schemaReady = true;
}

export function resetPushSchemaCache(): void { schemaReady = false; }

/** بصمة التوكن كما تحسبها الواجهة — لا يُعاد التوكن نفسه إلى المتصفح. */
export const deviceId = (token: string) => createHash("sha256").update(`apns:${token.toLowerCase()}`).digest("hex");

export function saveDevice(accountId: string, token: string): void {
  ensurePushSchema();
  const now = new Date().toISOString();
  openDatabase().prepare(
    `INSERT INTO push_devices(token, account_id, platform, created_at, updated_at) VALUES(?,?,'ios',?,?)
     ON CONFLICT(token) DO UPDATE SET account_id = excluded.account_id, updated_at = excluded.updated_at`,
  ).run(token.toLowerCase(), accountId, now, now);
}

export function removeDevice(token: string, accountId?: string): number {
  ensurePushSchema();
  const db = openDatabase();
  const result = accountId
    ? db.prepare("DELETE FROM push_devices WHERE token = ? AND account_id = ?").run(token.toLowerCase(), accountId)
    : db.prepare("DELETE FROM push_devices WHERE token = ?").run(token.toLowerCase());
  return Number(result.changes);
}

export function devicesFor(accountIds: string[]): string[] {
  ensurePushSchema();
  if (!accountIds.length) return [];
  const marks = accountIds.map(() => "?").join(",");
  return (openDatabase().prepare(`SELECT token FROM push_devices WHERE account_id IN (${marks})`)
    .all(...accountIds) as Array<{ token: string }>).map(row => String(row.token));
}

/** الحسابات النشطة بالبريد أو بالدور — من جدول الحسابات مباشرة. */
function accountIdsWhere(clause: string, ...params: string[]): string[] {
  return (openDatabase().prepare(`SELECT id FROM accounts WHERE status = 'ACTIVE' AND ${clause}`)
    .all(...params) as Array<{ id: string }>).map(row => String(row.id));
}

export const accountIdsByEmail = (email: string) =>
  accountIdsWhere("lower(email) = ?", String(email || "").trim().toLowerCase());

export const accountIdsByRoles = (roles: string[]) =>
  roles.length ? accountIdsWhere(`role IN (${roles.map(() => "?").join(",")})`, ...roles) : [];

/* ------------------------------------------------------------ الإرسال */

let sender: ApnsSender = createApnsSender();

/** للاختبار: مرسِلٌ بعميل HTTP/2 محاكى. */
export function setApnsSender(next: ApnsSender | null): void {
  sender = next || createApnsSender();
  setLiveSender(sender);
}

export async function pushToAccounts(accountIds: string[], message: PushMessage): Promise<{ sent: number; dropped: number }> {
  if (!sender.configured()) return { sent: 0, dropped: 0 };
  const tokens = [...new Set(devicesFor([...new Set(accountIds)]))];
  let sent = 0;
  let dropped = 0;
  /* معاً: فشلُ جهازٍ لا يؤخّر غيره ولا يُسقط الباقين. */
  await Promise.allSettled(tokens.map(async token => {
    const result = await sender.send(token, message, message.tag ? { collapseId: message.tag } : {});
    if (result.ok) sent += 1;
    else if (result.gone) dropped += removeDevice(token);
  }));
  return { sent, dropped };
}

/** يُطلق ولا يُنتظر: لا يُبطئ الطلب ولا يُسقطه. */
export function pushInBackground(accountIds: string[], message: PushMessage): void {
  if (!accountIds.length || !sender.configured()) return;
  void pushToAccounts(accountIds, message).catch(() => undefined);
}

/* ------------------------------------------------------------ الأحداث */

/** وجهةُ كل نوعٍ من إشعارات الطابور داخل التطبيق. */
export function urlForKind(kind: string): string {
  if (kind.startsWith("invoice.") || kind.startsWith("payment.") || kind.startsWith("renewal.") || kind.startsWith("subscription.")) return "/#billing";
  if (kind.startsWith("autopilot.")) return "/#control";
  return "/#today";
}

/*
 * نص التنبيه: رمز + عنوان قصير + سطر واحد (من · ماذا · كم)، يُبنى من حقول الإشعار الموجودة أصلاً عند نقطة الإرسال.
 * الافتراضي في iOS «عند فتح القفل»: الجهاز مقفلٌ يُخفي النص ويُظهر سطر الفئة البديل، وبعد Face ID يظهر التفصيل.
 * إن غابت الحقول يُرجع النص العام القديم. النص الكامل يبقى في الصندوق والبريد. kind/url/tag/category لا تتغير.
 * العنوان ≤60 والنص ≤140.
 */
export interface PushText { title: string; body: string }

const GENERIC_PUSH: PushText = { title: "لديك إشعار جديد من نهج", body: "افتح نهج للاطلاع على التفاصيل." };

const FALLBACK_BY_KIND: Record<string, PushText> = {
  "invoice.issued": { title: "وصلت فاتورة جديدة", body: "التفاصيل في شاشة «الاشتراك»." },
  "payment.received": { title: "وصل سداد جديد", body: "التفاصيل في شاشة «الاشتراك»." },
  "subscription.suspended": { title: "تجمّدت الكتابة في نهج", body: "افتح شاشة «الاشتراك» لمعرفة ما يرفعه." },
  "autopilot.emergency_pause": { title: "إيقاف طارئ للتنفيذ الآلي", body: "افتح نهج لمراجعة التفاصيل." },
  "autopilot.resumed": { title: "استُؤنف التنفيذ الآلي", body: "افتح نهج لمراجعة التفاصيل." },
  lead_received: { title: "طلب عرض جديد", body: "افتح لوحة المالك." },
  "renewal.due": { title: "اشتراكك يقترب من الانتهاء", body: "التجديد من شاشة «الاشتراك»." },
};

import { cleanPushText, PUSH_BODY_MAX, PUSH_TITLE_MAX } from "./pushClean.ts";
export { cleanPushText, PUSH_BODY_MAX, PUSH_TITLE_MAX };

/** قيمة سطرٍ بصيغة «التسمية: القيمة» من نص الإشعار. */
function field(body: string, label: string): string {
  for (const line of String(body || "").split("\n")) {
    const trimmed = line.trim();
    if (trimmed.startsWith(`${label}:`)) return trimmed.slice(label.length + 1).trim();
  }
  return "";
}

const join = (...parts: string[]) => parts.filter(Boolean).join(" · ");

function daysWord(n: number): string {
  return n === 2 ? "يومين" : n >= 3 && n <= 10 ? `${n} أيام` : `${n} يوماً`;
}

function finish(text: PushText, fallback: PushText): PushText {
  const title = cleanPushText(text.title, PUSH_TITLE_MAX);
  const body = cleanPushText(text.body, PUSH_BODY_MAX);
  return title && body ? { title, body } : fallback;
}

/** عدد الأيام وحده (أرقام فقط) يُقرأ من عنوان التجديد؛ ومعه المستحق من النص إن وُجد. */
function renewalText(subject: string, body: string): PushText {
  const text = String(subject || "");
  const days = /(\d{1,3})/.exec(text)?.[1];
  const title = /غداً/.test(text) ? "⏳ ينتهي غداً" : days ? `⏳ ينتهي خلال ${daysWord(Number(days))}` : "اشتراكك يقترب من الانتهاء";
  const due = /^المستحق غير المسدَّد:\s*(.+?)\.?$/m.exec(String(body || ""))?.[1] || "";
  return { title, body: due ? `المستحق ${due}` : "التجديد من شاشة «الاشتراك»." };
}

export function pushTextFor(kind: string, subject = "", body = ""): PushText {
  const fallback = FALLBACK_BY_KIND[kind] ?? GENERIC_PUSH;
  if (kind === "renewal.due") return finish(renewalText(subject, body), fallback);
  if (kind === "invoice.issued") {
    const number = field(body, "الرقم"), amount = field(body, "المبلغ"), due = field(body, "الاستحقاق");
    if (!number || !amount) return fallback;
    return finish({ title: `🧾 فاتورة ${number}`, body: join(amount, due ? `تستحق ${due}` : "") }, fallback);
  }
  if (kind === "payment.received") {
    const amount = field(body, "المبلغ"), invoice = field(body, "الفاتورة");
    if (!amount) return fallback;
    return finish({ title: `✅ سداد ${amount}`, body: invoice ? `فاتورة ${invoice}` : "في شاشة «الاشتراك»." }, fallback);
  }
  if (kind === "subscription.suspended") {
    const reason = field(body, "الحالة");
    if (!reason) return fallback;
    return finish({ title: "🧊 تجمّدت الكتابة", body: reason }, fallback);
  }
  if (kind === "autopilot.emergency_pause") {
    const by = /^أوقف (.+?) كل مهارات/m.exec(String(body || ""))?.[1] || "";
    const reason = field(body, "السبب");
    if (!by && !reason) return fallback;
    return finish({ title: "🛑 إيقاف طارئ", body: join(by ? `أوقفه ${by}` : "", reason) }, fallback);
  }
  if (kind === "autopilot.resumed") {
    const by = /^استأنف (.+?) التنفيذ/m.exec(String(body || ""))?.[1] || "";
    if (!by) return fallback;
    return finish({ title: "▶️ استؤنف التنفيذ", body: by }, fallback);
  }
  if (kind === "lead_received") {
    const org = field(body, "المؤسسة"), sector = field(body, "القطاع");
    if (!org) return fallback;
    return finish({ title: "📨 طلب عرض", body: join(org, sector === "—" ? "" : sector) }, fallback);
  }
  return fallback;
}

/** كل إشعارٍ شخصيّ دخل الطابور يصل كذلك إلى أجهزة صاحبه — بسطرٍ مفصّل، والنص الكامل في الصندوق. */
export function pushForNotification(input: { kind: string; recipient: string; subject: string; body: string }): void {
  const text = pushTextFor(input.kind, input.subject, input.body);
  pushInBackground(accountIdsByEmail(input.recipient), {
    title: text.title, body: text.body, url: urlForKind(input.kind), tag: input.kind,
    /* شاشة القفل: هذه الفئة تُسجَّل في التطبيق بسطرٍ بديل حين يكون الجهاز مقفلاً (NahjNotify.general). */
    category: "NAHJ_GENERAL",
  });
}

/**
 * طلب اعتمادٍ جديد — إلى من يملك حسمه (المشرف دائماً، والمدير إن لم تشترط السياسة أعلى منه).
 * النص: «اعتماد مطلوب | عنوان العمل · المبلغ · الاسم الأول» (الاسم الأول وحده لطرفٍ ثالث). بلا عنوان عمل يُرجع النص العام.
 * يُعاد وعدٌ يُنتظر داخل الطلب: خارج الطلب لا يملك Cloud Run معالجاً.
 */
export async function pushApprovalRequested(input: { id: string; requiredRole?: string; workTitle?: string; amount?: number; name?: string }): Promise<void> {
  const roles = input.requiredRole === "owner" || input.requiredRole === "admin" ? ["admin", "owner"] : ["admin", "owner", "manager"];
  const amount = typeof input.amount === "number" && Number.isFinite(input.amount) && input.amount > 0
    ? `${Number.isInteger(input.amount) ? input.amount : input.amount.toFixed(3).replace(/\.?0+$/, "")} د.ك` : "";
  const first = cleanPushText(input.name, 40).split(" ")[0] || "";
  const work = cleanPushText(input.workTitle, 80);
  const generic = { title: "طلب اعتمادٍ بانتظارك", body: "افتح نهج لمراجعته." };
  const text = work ? finish({ title: "✋ اعتماد مطلوب", body: join(work, amount, first) }, generic) : generic;
  await pushToAccounts(accountIdsByRoles(roles), {
    title: text.title,
    body: text.body,
    url: `/#approval=${encodeURIComponent(input.id)}`,
    tag: `approval:${input.id}`,
    /* أزرار التنبيه («راجع الطلب» و«افتح اليوم») تفتح التطبيق ولا تحسم شيئاً من شاشة القفل. */
    category: "NAHJ_APPROVAL",
  }).catch(() => undefined);
}

/* ------------------------------------------------------------ المسارات */

export const pushRouter = Router();

pushRouter.get("/status", (req: AuthenticatedRequest, res: Response) => {
  ensurePushSchema();
  const ids = devicesFor(req.account ? [req.account.id] : []).map(deviceId);
  res.json({ configured: sender.configured(), ids });
});

pushRouter.post("/subscribe-native", (req: AuthenticatedRequest, res: Response) => {
  const token = typeof req.body?.token === "string" ? req.body.token.trim() : "";
  if (!APNS_TOKEN_PATTERN.test(token)) return res.status(400).json({ success: false, message: "توكن الجهاز غير صالح." });
  if (!req.account) return res.status(401).json({ success: false });
  saveDevice(req.account.id, token);
  res.json({ success: true, id: deviceId(token) });
});

pushRouter.post("/unsubscribe-native", (req: AuthenticatedRequest, res: Response) => {
  const token = typeof req.body?.token === "string" ? req.body.token.trim() : "";
  if (!APNS_TOKEN_PATTERN.test(token)) return res.status(400).json({ success: false, message: "توكن الجهاز غير صالح." });
  if (!req.account) return res.status(401).json({ success: false });
  res.json({ success: true, removed: removeDevice(token, req.account.id) });
});

/* بطاقة النشاط الحيّ وتوكن البدء عن بُعد (server/liveApprovals.ts). */
registerLiveRoutes(pushRouter);
