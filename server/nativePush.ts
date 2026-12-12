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
 * نص التنبيه كلماتٌ وأعدادٌ فقط (Notification privacy): لا مبلغ ولا رقم فاتورة ولا اسم مؤسسة أو شخص
 * ولا سبب ولا اسم مهارة. النص الكامل يبقى في صندوق الإشعارات والبريد خلف الدخول، والتطبيق يجلبه عند الفتح.
 * kind/url/tag/category لا تتغير.
 */
export interface PushText { title: string; body: string }

const GENERIC_PUSH: PushText = { title: "لديك إشعار جديد من نهج", body: "افتح نهج للاطلاع على التفاصيل." };

const PUSH_TEXT_BY_KIND: Record<string, PushText> = {
  "invoice.issued": { title: "وصلت فاتورة جديدة", body: "التفاصيل في شاشة «الاشتراك»." },
  "payment.received": { title: "وصل سداد جديد", body: "التفاصيل في شاشة «الاشتراك»." },
  "subscription.suspended": { title: "تجمّدت الكتابة في نهج", body: "افتح شاشة «الاشتراك» لمعرفة ما يرفعه." },
  "autopilot.emergency_pause": { title: "إيقاف طارئ للتنفيذ الآلي", body: "افتح نهج لمراجعة التفاصيل." },
  "autopilot.resumed": { title: "استُؤنف التنفيذ الآلي", body: "افتح نهج لمراجعة التفاصيل." },
  lead_received: { title: "طلب عرض جديد", body: "افتح لوحة المالك." },
};

/** عدد الأيام وحده (أرقام فقط) يُقرأ من عنوان التجديد؛ لا يمرّ منه نصٌّ حرّ. */
function renewalText(subject: string): PushText {
  const text = String(subject || "");
  const days = /(\d{1,3})/.exec(text)?.[1];
  const title = /غداً/.test(text) ? "اشتراكك ينتهي غداً" : days ? `اشتراكك ينتهي خلال ${days} يوماً` : "اشتراكك يقترب من الانتهاء";
  return { title, body: "التجديد من شاشة «الاشتراك»." };
}

export function pushTextFor(kind: string, subject = ""): PushText {
  if (kind === "renewal.due") return renewalText(subject);
  return PUSH_TEXT_BY_KIND[kind] ?? GENERIC_PUSH;
}

/** كل إشعارٍ شخصيّ دخل الطابور يصل كذلك إلى أجهزة صاحبه — بنصٍّ عام، والتفاصيل في الصندوق. */
export function pushForNotification(input: { kind: string; recipient: string; subject: string; body: string }): void {
  const text = pushTextFor(input.kind, input.subject);
  pushInBackground(accountIdsByEmail(input.recipient), {
    title: text.title, body: text.body, url: urlForKind(input.kind), tag: input.kind,
    /* شاشة القفل: هذه الفئة تُسجَّل في التطبيق بسطرٍ عام بدل العنوان والنص (NahjNotify.general). */
    category: "NAHJ_GENERAL",
  });
}

/**
 * طلب اعتمادٍ جديد — إلى من يملك حسمه (المشرف دائماً، والمدير إن لم تشترط السياسة أعلى منه).
 * النص عامٌّ عمداً: يظهر على شاشة القفل، فلا اسم عملٍ ولا شخصٍ ولا مبلغ. التفاصيل داخل التطبيق.
 * يُعاد وعدٌ يُنتظر داخل الطلب: خارج الطلب لا يملك Cloud Run معالجاً.
 */
export async function pushApprovalRequested(input: { id: string; requiredRole?: string }): Promise<void> {
  const roles = input.requiredRole === "owner" || input.requiredRole === "admin" ? ["admin", "owner"] : ["admin", "owner", "manager"];
  await pushToAccounts(accountIdsByRoles(roles), {
    title: "طلب اعتمادٍ بانتظارك",
    body: "افتح نهج لمراجعته.",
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
