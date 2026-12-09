import { createHash } from "node:crypto";
import { Router, type Response } from "express";
import { openDatabase } from "./persistence.ts";
import type { AuthenticatedRequest } from "./auth.ts";
import {
  APNS_TOKEN_PATTERN, createApnsSender, type ApnsSender, type PushMessage,
} from "./apnsPush.ts";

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
}

export async function pushToAccounts(accountIds: string[], message: PushMessage): Promise<{ sent: number; dropped: number }> {
  if (!sender.configured()) return { sent: 0, dropped: 0 };
  const tokens = [...new Set(devicesFor([...new Set(accountIds)]))];
  let sent = 0;
  let dropped = 0;
  for (const token of tokens) {
    const result = await sender.send(token, message, message.tag ? { collapseId: message.tag } : {});
    if (result.ok) sent += 1;
    else if (result.gone) dropped += removeDevice(token);
  }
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

/** كل إشعارٍ شخصيّ دخل الطابور يصل كذلك إلى أجهزة صاحبه. */
export function pushForNotification(input: { kind: string; recipient: string; subject: string; body: string }): void {
  const firstLine = String(input.body || "").split("\n").map(line => line.trim()).find(Boolean) || "";
  pushInBackground(accountIdsByEmail(input.recipient), {
    title: input.subject.slice(0, 120), body: firstLine.slice(0, 200), url: urlForKind(input.kind), tag: input.kind,
    /* شاشة القفل: هذه الفئة تُسجَّل في التطبيق بسطرٍ عام بدل العنوان والنص (NahjNotify.general). */
    category: "NAHJ_GENERAL",
  });
}

/** طلب اعتمادٍ جديد — إلى من يملك حسمه (المشرف دائماً، والمدير إن لم تشترط السياسة أعلى منه). */
export function pushApprovalRequested(input: { id: string; workTitle: string; actionName: string; requiredRole?: string }): void {
  const roles = input.requiredRole === "owner" || input.requiredRole === "admin" ? ["admin", "owner"] : ["admin", "owner", "manager"];
  pushInBackground(accountIdsByRoles(roles), {
    title: "طلب اعتمادٍ بانتظارك",
    body: `${input.workTitle} — ${input.actionName}`.slice(0, 200),
    url: `/#approval=${encodeURIComponent(input.id)}`,
    tag: `approval:${input.id}`,
    /*
     * أزرار التنبيه («راجع الطلب» و«افتح اليوم») تفتح التطبيق ولا تحسم شيئاً من شاشة القفل.
     * والجهاز مقفل يُظهر iOS سطر الفئة العام وحده («طلب اعتماد ينتظر مراجعتك»)، لا اسم العمل ولا الإجراء.
     */
    category: "NAHJ_APPROVAL",
  });
}

/* ------------------------------------------------------------ بطاقة النشاط الحيّ */

/*
 * بطاقة «طلبات الاعتماد» على شاشة القفل يبدؤها التطبيق، ثم يُعطينا توكنها الخاص فنحدّثها نحن
 * عند كل طلب اعتمادٍ جديد وكل قرار، أو ننهيها حين لا يبقى طلب. داخل الطلب نفسه: لا مؤقّت ولا استطلاع.
 * المحتوى عددٌ وأعلى خطورةٍ وعمر الأقدم فقط (NahjLiveState): لا عنوان عمل ولا اسم إجراء ولا جهة.
 */

/** ثوانٍ بين 1970 و2001: Swift يرمّز التاريخ بالثواني منذ 2001. */
const APPLE_EPOCH = 978_307_200;
/** كما في التطبيق (NahjLiveRules.staleAfter). */
export const LIVE_STALE_SECONDS = 3 * 3600;
/** Apple تُنهي البطاقة بعد 12 ساعة على الأكثر: توكنٌ أقدم ميت. */
export const LIVE_MAX_AGE_MS = 12 * 3600 * 1000;
export const LIVE_TOKEN_PATTERN = /^[0-9a-fA-F]{32,400}$/;

export interface LiveApproval { status: string; riskLevel?: string; requestedAt?: string }
export interface LiveState { pending: number; since?: number; risk: number; arabic: boolean }

export const liveRiskRank = (level?: string): number => {
  switch (String(level || "").toLowerCase()) { case "critical": return 3; case "high": return 2; case "medium": return 1; default: return 0; }
};

/** ما تعرضه البطاقة الآن، أو null حين لا ينتظر شيء (فتُنهى). since بثواني 2001 أو غائب إن لم يُقرأ وقتٌ صالح. */
export function liveStateFor(approvals: LiveApproval[], arabic: boolean, nowMs = Date.now()): LiveState | null {
  const waiting = approvals.filter(a => a.status === "pending");
  if (!waiting.length) return null;
  const times = waiting.map(a => Date.parse(String(a.requestedAt || ""))).filter(t => Number.isFinite(t) && t <= nowMs);
  const risk = Math.max(0, ...waiting.map(a => liveRiskRank(a.riskLevel)));
  const state: LiveState = { pending: waiting.length, risk, arabic };
  if (times.length) state.since = Math.min(...times) / 1000 - APPLE_EPOCH;
  return state;
}

export function livePayload(state: LiveState | null, arabic: boolean, nowMs = Date.now()) {
  const now = Math.floor(nowMs / 1000);
  return state
    ? { aps: { timestamp: now, event: "update", "content-state": state, "stale-date": now + LIVE_STALE_SECONDS } }
    : { aps: { timestamp: now, event: "end", "content-state": { pending: 0, risk: 0, arabic }, "dismissal-date": now } };
}

export function saveLiveToken(accountId: string, token: string, arabic: boolean): void {
  ensurePushSchema();
  openDatabase().prepare(
    `INSERT INTO live_activity_tokens(token, account_id, arabic, created_at) VALUES(?,?,?,?)
     ON CONFLICT(token) DO UPDATE SET account_id = excluded.account_id, arabic = excluded.arabic`,
  ).run(token.toLowerCase(), accountId, arabic ? 1 : 0, new Date().toISOString());
}

export function removeLiveToken(token: string, accountId?: string): number {
  ensurePushSchema();
  const db = openDatabase();
  const result = accountId
    ? db.prepare("DELETE FROM live_activity_tokens WHERE token = ? AND account_id = ?").run(token.toLowerCase(), accountId)
    : db.prepare("DELETE FROM live_activity_tokens WHERE token = ?").run(token.toLowerCase());
  return Number(result.changes);
}

/** من يرى طلبات الاعتماد: المشرف والمالك والمدير (كما في pushApprovalRequested). */
const APPROVER_ROLES = ["admin", "owner", "manager"];

/** بعد كل طلبٍ جديد أو قرار: حدّث كل بطاقةٍ مسجّلة أو أنهِها. لا يُرسل لبطاقةٍ لم يتغيّر ما تعرضه. */
export async function pushLiveApprovals(approvals: LiveApproval[], nowMs = Date.now()): Promise<{ updated: number; ended: number }> {
  if (!sender.configured()) return { updated: 0, ended: 0 };
  ensurePushSchema();
  const db = openDatabase();
  const accounts = new Set(accountIdsByRoles(APPROVER_ROLES));
  const rows = db.prepare("SELECT token, account_id, arabic, last, created_at FROM live_activity_tokens").all() as Array<{ token: string; account_id: string; arabic: number; last: string | null; created_at: string }>;
  let updated = 0;
  let ended = 0;
  for (const row of rows) {
    const age = nowMs - Date.parse(row.created_at);
    if (!accounts.has(row.account_id) || !(age < LIVE_MAX_AGE_MS)) { removeLiveToken(row.token); continue; }
    const arabic = row.arabic === 1;
    const state = liveStateFor(approvals, arabic, nowMs);
    const signature = state ? JSON.stringify(state) : "end";
    if (state && row.last === signature) continue;
    const result = await sender.sendLiveActivity(row.token, livePayload(state, arabic, nowMs));
    if (result.gone || (result.ok && !state)) { removeLiveToken(row.token); if (result.ok) ended += 1; continue; }
    if (result.ok) { updated += 1; db.prepare("UPDATE live_activity_tokens SET last = ? WHERE token = ?").run(signature, row.token); }
  }
  return { updated, ended };
}

/** يُطلق ولا يُنتظر. */
export function pushLiveApprovalsInBackground(approvals: LiveApproval[]): void {
  if (!sender.configured()) return;
  const copy = approvals.map(a => ({ status: a.status, riskLevel: a.riskLevel, requestedAt: a.requestedAt }));
  void pushLiveApprovals(copy).catch(() => undefined);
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

/* بطاقة النشاط الحيّ: التطبيق يُعطي توكنها (ويُنهيه حين يُنهي البطاقة بنفسه). */
pushRouter.post("/live-activity", (req: AuthenticatedRequest, res: Response) => {
  const token = typeof req.body?.token === "string" ? req.body.token.trim() : "";
  if (!LIVE_TOKEN_PATTERN.test(token)) return res.status(400).json({ success: false });
  if (!req.account) return res.status(401).json({ success: false });
  if (req.body?.end === true) return res.json({ success: true, removed: removeLiveToken(token, req.account.id) });
  saveLiveToken(req.account.id, token, req.body?.arabic !== false);
  res.json({ success: true });
});
