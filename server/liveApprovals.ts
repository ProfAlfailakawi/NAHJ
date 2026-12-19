/*
 * بطاقة «طلبات الاعتماد» الحيّة (Apple Live Activity) — جانب الخادم.
 *
 * - ما يُعدّ: طلبٌ حقيقيٌّ ينتظر، وقته ISO، لا من البذرة ولا المحاكي. ولكل حسابٍ ما يملك هو حسمه.
 * - ما يُرسل: عددٌ وأعلى خطورةٍ ونوعها العام وعمر الأقدم ومعرّفٌ مبهم. لا عنوان ولا اسم ولا مبلغ.
 * - متى: داخل الطلب الذي غيّر الأمر (Cloud Run لا يعطي معالجاً خارج الطلبات)، ونبضةٌ من Cloud Tasks قبل
 *   أن تشيخ البطاقة. البدء عن بُعد (iOS 17.2+) للطلب العالي الخطورة الجديد وحده.
 * - لا قرار من البطاقة: «راجِع الآن» يفتح التطبيق، والقرار في ورقة الطلب.
 */
import type { Response, Router, Request } from "express";
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { createRemoteJWKSet, jwtVerify } from "jose";
import { openDatabase } from "./persistence.ts";
import type { AuthenticatedRequest } from "./auth.ts";
import { db } from "./db.ts";
import { cleanPushText, PUSH_BODY_MAX, PUSH_TITLE_MAX } from "./pushClean.ts";
import { widgetsChanged } from "./widget.ts";
import { getFirebaseStatus } from "./firebase.ts";
import { createApnsSender, LIVE_TOKEN_PATTERN, type ApnsSender } from "./apnsPush.ts";
import {
  momentsFor, pickMoment, isFinalMoment, soundVerdict, readCalm, FINAL_LINGER_MS, RESULT_LINGER_MS,
  type CalmSettings, type LiveWorld, type Moment, type MomentApproval, type MomentKind,
} from "./liveMoments.ts";
import { createNahjFcmSender, hashedNahjEventKey, nahjLiveFcmData, validNahjFcmToken, type NahjFcmSender } from "./liveFcm.ts";

/** ثوانٍ بين 1970 و2001: Swift يرمّز التاريخ بالثواني منذ 2001. */
export const APPLE_EPOCH = 978_307_200;
/** كما في التطبيق (NahjLiveRules.staleAfter). */
export const LIVE_STALE_SECONDS = 3 * 3600;
/** يُعاد الإرسال بعدها ولو لم يتغيّر شيء، قبل أن تشيخ البطاقة بساعة. */
export const LIVE_BEAT_MS = 2 * 3600 * 1000;
/** Apple تُبقي البطاقة 12 ساعة على الأكثر على شاشة القفل: توكنٌ أقدم ميت. */
export const LIVE_MAX_AGE_MS = 12 * 3600 * 1000;
/** والبطاقة النشطة 8 ساعات: لا يُبدأ غيرها عن بُعد خلالها ما لم تنتهِ. */
export const LIVE_ACTIVE_MS = 8 * 3600 * 1000;
const START_FRESH_MS = 90 * 24 * 3600 * 1000;
const ANDROID_LIVE_ROLES = new Set(["admin", "owner", "manager", "operator"]);
const ANDROID_DEVICE_CAP = 6;
const sha256 = (value: string) => createHash("sha256").update(value).digest("hex");
const safeHexEqual = (a: string, b: string) => { const x = Buffer.from(a), y = Buffer.from(b); return x.length === y.length && timingSafeEqual(x, y); };
function withImmediateTransaction<T>(database: ReturnType<typeof openDatabase>, work: () => T): T {
  database.exec("BEGIN IMMEDIATE");
  try { const result = work(); database.exec("COMMIT"); return result; }
  catch (error) { database.exec("ROLLBACK"); throw error; }
}
/** أقصى ما ينتظره الطلبُ للإرسال. */
const SEND_BUDGET_MS = 8_000;

export interface LiveApproval {
  id?: string; status: string; riskLevel?: string; requestedAt?: string; requiredRole?: string; requestedBy?: string;
  actionName?: string; reasonCode?: string; payload?: Record<string, unknown>;
  /** عنوان العمل: يُقرأ لسطر تنبيه البدء فقط ولا يدخل content-state. */
  workTitle?: string;
}
export type LiveKind = "refund" | "money" | "records" | "external" | "other";
export interface LiveState {
  pending: number; since?: number; risk: number; arabic: boolean; kind?: LiveKind; top?: string;
  /* المرحلة 9 (إضافاتٌ اختيارية لا تكسر تطبيقاً أقدم): أي لحظة، عددها، ما بعدها «و2 غيرها»، ومرحلتها. غيابها يعني «طلبات الاعتماد». */
  moment?: MomentKind; n?: number; others?: number; stage?: "waiting" | "resumed" | "approved" | "rejected";
}

const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$/;

/** طلبٌ حقيقيٌّ ينتظر: وقتٌ ISO (البذرة تحمل «اليوم، 10:28 ص») وليس من المحاكي. */
export function isLiveApproval(a: LiveApproval): boolean {
  const at = String(a.requestedAt || "");
  return a.status === "pending" && ISO.test(at) && Number.isFinite(Date.parse(at)) && a.payload?.channel !== "simulator";
}

/** من يحسم الطلب — كما في مسار القرار: المشرف والمالك دائماً، والمدير إن لم تشترط السياسة أعلى منه. */
export function canDecide(role: string | undefined, requiredRole?: string): boolean {
  if (role === "admin" || role === "owner") return true;
  return role === "manager" && requiredRole !== "owner" && requiredRole !== "admin";
}

export const liveRiskRank = (level?: string): number => {
  switch (String(level || "").toLowerCase()) { case "critical": return 3; case "high": return 2; case "medium": return 1; default: return 0; }
};

/** نوعٌ عامٌّ من قائمةٍ مغلقة — لا يخرج من الخادم اسمُ الإجراء نفسه. يطابق NahjLiveRules.kind. */
export function liveKind(actionName?: string, reasonCode?: string): LiveKind {
  const text = `${actionName || ""} ${reasonCode || ""}`.toLowerCase();
  if (/refund|استرداد/.test(text)) return "refund";
  if (/invoice|payment|price|discount|cash|credit|فاتور|دفع|خصم|مبلغ|سعر|تعويض/.test(text)) return "money";
  if (/redact|patient|data|record|document|بيانات|ملف|وثيق/.test(text)) return "records";
  if (/send|share|export|notify|release|message|email|sms|إرسال|رسالة/.test(text)) return "external";
  return "other";
}

/**
 * أين يمنع الخادم الحسم: طلبُ MCP لا يعتمده الحسابُ الذي رفعه إلا المالك (`server/routes.ts` في مسار القرار).
 * ما عدا ذلك يحسمه رافعه، فيبقى «بانتظاره». لا يختفي من بطاقة أحدٍ طلبٌ يقدر على حسمه.
 */
export function selfBarred(a: LiveApproval, accountId: string | undefined, role: string | undefined): boolean {
  return !!accountId && a.requestedBy === accountId && a.payload?.channel === "mcp" && role !== "owner";
}

/**
 * ما تعرضه بطاقة حسابٍ بدوره، أو null حين لا ينتظره شيء (فتُنهى). since بثواني 2001.
 * accountId: صاحب البطاقة، لاستبعاد ما يمنعه الخادم عليه وحده (selfBarred).
 */
export function liveStateFor(approvals: LiveApproval[], arabic: boolean, nowMs = Date.now(), role = "admin", accountId?: string): LiveState | null {
  const waiting = approvals.filter(a => isLiveApproval(a) && canDecide(role, a.requiredRole) && !selfBarred(a, accountId, role));
  if (!waiting.length) return null;
  const at = (a: LiveApproval) => Date.parse(String(a.requestedAt));
  const times = waiting.map(at).filter(t => t <= nowMs);
  /* أعلى طلبٍ خطورةً، وبين المتساويين أقدمُها. */
  const top = [...waiting].sort((x, y) => liveRiskRank(y.riskLevel) - liveRiskRank(x.riskLevel) || at(x) - at(y))[0];
  const state: LiveState = { pending: waiting.length, risk: liveRiskRank(top.riskLevel), arabic, kind: liveKind(top.actionName, top.reasonCode) };
  /* معرّفٌ مبهم يفتح «راجِع الآن» ورقةَ الطلب نفسه — لا يدلّ على شيء. */
  if (top.id) state.top = top.id;
  if (times.length) state.since = Math.min(...times) / 1000 - APPLE_EPOCH;
  return state;
}

const MOMENT_RELEVANCE: Record<MomentKind, number> = { emergency: 100, approvals: 50, escalated: 60, connector: 55, request: 45, training: 30, teaching: 30 };
const relevance = (state: LiveState) => state.moment && state.moment !== "approvals" ? MOMENT_RELEVANCE[state.moment] : state.risk * 25 + 25;

/** ما تحمله بطاقةٌ لحظتُها هذه: أعدادٌ وكلماتٌ مغلقة وحدها. `others` ما بعدها («و2 غيرها»). */
export function momentState(m: Moment, arabic: boolean, others: number): LiveState {
  const state: LiveState = { pending: m.n, risk: m.risk ?? 0, arabic, moment: m.kind, n: m.n, stage: m.stage };
  if (m.since !== undefined) state.since = m.since;
  if (m.approvalKind) state.kind = m.approvalKind;
  if (m.top) state.top = m.top;
  if (others > 0) state.others = Math.min(others, 99);
  return state;
}

export function livePayload(state: LiveState | null, arabic: boolean, nowMs = Date.now()) {
  const now = Math.floor(nowMs / 1000);
  return state
    ? { aps: { timestamp: now, event: "update", "content-state": state, "stale-date": now + LIVE_STALE_SECONDS, "relevance-score": relevance(state) } }
    : { aps: { timestamp: now, event: "end", "content-state": { pending: 0, risk: 0, arabic }, "dismissal-date": now } };
}

/** حالةٌ نهائية («استؤنف العمل»، «اعتُمد طلبك»): تبقى دقائق معدودة على القفل ثم تزول، ولا تُبدأ بها بطاقةٌ جديدة. */
export function finalPayload(state: LiveState, finalAtMs: number, lingerMs: number, nowMs = Date.now()) {
  const now = Math.floor(nowMs / 1000);
  const dismiss = Math.max(now, Math.floor((Math.min(finalAtMs, nowMs) + Math.min(lingerMs, 30 * 60_000)) / 1000));
  return { aps: { timestamp: now, event: "end", "content-state": state, "dismissal-date": dismiss } };
}

/** البدء عن بُعد: Apple تشترط `alert`. بلا صوتٍ إن كان تنبيه الطلب العادي سيصل الجهاز أو أسكتته ساعات الهدوء. */
export interface StartAlertText { title: string; body: string }

const KIND_WORD: Record<LiveKind, string> = { refund: "استرداد", money: "مالي", records: "سجلات", external: "إجراء خارجي", other: "" };

/**
 * سطر تنبيه البدء المفصّل من بيانات الطلب الموجودة: «طلب عالي الخطورة: {النوع} {المبلغ} | {عنوان العمل}»،
 * أو «إيقاف طارئ | أوقفه {by}: {السبب}». لا يلمس content-state. بلا بيانات يعود للنص العام.
 */
export function startAlertText(state: LiveState, detail: { workTitle?: string; amountKwd?: number; by?: string; reason?: string } | null): StartAlertText | null {
  if (!detail || !state.arabic) return null;
  if (state.moment === "emergency") {
    const reason = cleanPushText(detail.reason, 80), by = cleanPushText(detail.by, 40);
    if (!reason && !by) return null;
    return { title: "🛑 إيقاف طارئ فعّال", body: cleanPushText([by ? `أوقفه ${by}` : "", reason].filter(Boolean).join(": "), PUSH_BODY_MAX) };
  }
  const work = cleanPushText(detail.workTitle, 80);
  if (!work) return null;
  const amount = typeof detail.amountKwd === "number" && Number.isFinite(detail.amountKwd) && detail.amountKwd > 0 ? `${detail.amountKwd} د.ك` : "";
  const head = ["طلب عالي الخطورة:", state.kind ? KIND_WORD[state.kind] : "", amount].filter(Boolean).join(" ");
  const count = state.n ?? state.pending;
  const more = count > 1 ? ` · و${count - 1} غيره` : "";
  return { title: cleanPushText(head.endsWith(":") ? "⚠️ طلب عالي الخطورة" : head, PUSH_TITLE_MAX), body: cleanPushText(`${work}${more}`, PUSH_BODY_MAX) };
}

export function startPayload(state: LiveState, withSound: boolean, nowMs = Date.now(), detail: StartAlertText | null = null) {
  const now = Math.floor(nowMs / 1000);
  const emergency = state.moment === "emergency";
  return {
    aps: {
      timestamp: now, event: "start", "content-state": state, "attributes-type": "NahjLiveAttributes", attributes: {},
      "stale-date": now + LIVE_STALE_SECONDS, "relevance-score": relevance(state),
      /* Apple تُوثّقه من iOS 18: يُعلِم النظامَ أن التطبيق يستعمل توكنات الدفع للبطاقة المبدوءة (لا يفرضها). على 17.x يُتجاهل غالباً بلا ضرر. */
      "input-push-token": 1,
      alert: detail ? { title: detail.title, body: detail.body, ...(withSound ? { sound: "default" } : {}) } : {
        title: emergency ? (state.arabic ? "الإيقاف الطارئ فعّال" : "Emergency stop is on") : (state.arabic ? "طلب عالي الخطورة بانتظارك" : "A high-risk request is waiting"),
        body: emergency ? (state.arabic ? "افتح نهج لمعرفة التفاصيل." : "Open NAHJ for details.") : (state.arabic ? "افتح نهج لمراجعته." : "Open NAHJ to review it."),
        ...(withSound ? { sound: "default" } : {}),
      },
    },
  };
}

/** المخزن الحقيقي بما تحتاجه اللحظات. صندوق العرض لا شيء فيه. */
export function liveWorldFrom(approvals: MomentApproval[]): LiveWorld {
  if (db.isDemo) return { configured: false, approvals: [], pause: null, escalated: 0, skills: [], connectorsStuck: 0, sessions: [] };
  const pause = db.emergencyPause;
  const firebase = getFirebaseStatus();
  return {
    configured: db.organizationConfigured,
    approvals,
    pause: pause ? { active: pause.active, at: pause.at, resumedAt: pause.resumedAt, skills: pause.skillIds.length } : null,
    escalated: db.workItems.filter(w => w.state === "escalated").length,
    skills: db.skills.map(k => ({ status: k.status, autonomyLevel: k.autonomyLevel, reliabilityScore: k.reliabilityScore, killSwitchActive: k.killSwitchActive })),
    /* موصل فايربيس وحده حيٌّ بين الموصلات: مُعدٌّ وله فشلٌ مسجَّل. المحاكاة لا بطاقة لها. */
    connectorsStuck: firebase.projectId && firebase.error ? 1 : 0,
    sessions: db.learningSessions.map(x => ({ id: x.id, ownerId: x.ownerId, status: x.status, events: x.events.length })),
  };
}

/* ------------------------------------------------------------ السجل */

let sender: ApnsSender = createApnsSender();
export function setLiveSender(next: ApnsSender): void { sender = next; }
let androidSender: NahjFcmSender = createNahjFcmSender();
export function setAndroidLiveSender(next: NahjFcmSender): void { androidSender = next; }

let schemaFor: unknown = null;
function store() {
  const database = openDatabase();
  if (schemaFor === database) return database;
  database.exec(`
    CREATE TABLE IF NOT EXISTS live_activity_tokens (
      token TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      arabic INTEGER NOT NULL DEFAULT 1,
      last TEXT,
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS live_start_tokens (
      token TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      arabic INTEGER NOT NULL DEFAULT 1,
      device_id TEXT NOT NULL DEFAULT '',
      updated_at INTEGER NOT NULL,
      started_at INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS live_android_tokens (
      token TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      device_id TEXT NOT NULL,
      registration_id TEXT NOT NULL,
      device_hash TEXT NOT NULL,
      last_key TEXT,
      last_hash TEXT,
      last_push_at INTEGER NOT NULL DEFAULT 0,
      revision INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      UNIQUE(device_id)
    );
    CREATE INDEX IF NOT EXISTS idx_live_android_account ON live_android_tokens(account_id);
    CREATE TABLE IF NOT EXISTS live_android_revocations (
      device_id TEXT NOT NULL,
      registration_id TEXT NOT NULL,
      token_hash TEXT NOT NULL,
      revoked_at TEXT NOT NULL,
      PRIMARY KEY(device_id, registration_id)
    );
  `);
  /* الجدول القائم يكتسب أعمدته (قاعدةٌ أُنشئت قبل هذا التغيير). */
  const have = new Set((database.prepare("PRAGMA table_info(live_activity_tokens)").all() as Array<{ name: string }>).map(c => c.name));
  /* المرحلة 9: cap=2 تطبيقٌ يفهم لحظات البطاقة كلها (القديم يبقى 1 فلا يصله إلا «طلبات الاعتماد»)، وما أخفاه الشخص، وهدوءه. */
  const calmColumns: Array<[string, string]> = [["cap", "INTEGER NOT NULL DEFAULT 1"], ["handled", "TEXT NOT NULL DEFAULT ''"], ["tz", "INTEGER NOT NULL DEFAULT 0"],
    ["quiet", "TEXT NOT NULL DEFAULT ''"], ["mute", "TEXT NOT NULL DEFAULT ''"], ["off", "TEXT NOT NULL DEFAULT ''"]];
  for (const [column, type] of [["activity_id", "TEXT"], ["device_id", "TEXT NOT NULL DEFAULT ''"], ["pushed_at", "INTEGER NOT NULL DEFAULT 0"], ["pending", "INTEGER"], ["risk", "INTEGER"], ["event", "TEXT NOT NULL DEFAULT ''"], ...calmColumns]) {
    if (!have.has(column)) database.exec(`ALTER TABLE live_activity_tokens ADD COLUMN ${column} ${type}`);
  }
  const haveStart = new Set((database.prepare("PRAGMA table_info(live_start_tokens)").all() as Array<{ name: string }>).map(c => c.name));
  for (const [column, type] of [["started_event", "TEXT NOT NULL DEFAULT ''"], ...calmColumns]) {
    if (!haveStart.has(column)) database.exec(`ALTER TABLE live_start_tokens ADD COLUMN ${column} ${type}`);
  }
  schemaFor = database;
  return database;
}

export type CalmFields = { cap?: 1 | 2; handled?: string; off?: string; calm?: CalmSettings };
const calmOf = (c: CalmFields) => [c.cap ?? 1, c.handled ?? "", c.calm?.tz ?? 0, c.calm?.quiet ?? "", (c.calm?.mute ?? []).join(","), c.off ?? ""] as const;

export function saveLiveToken(accountId: string, token: string, arabic: boolean, extra: { activityId?: string; deviceId?: string } & CalmFields = {}, nowMs = Date.now()): void {
  const database = store();
  /* توكنٌ جديد للبطاقة نفسها يحلّ محلّ القديم. */
  if (extra.activityId) database.prepare("DELETE FROM live_activity_tokens WHERE activity_id = ? AND account_id = ? AND token <> ?").run(extra.activityId, accountId, token.toLowerCase());
  database.prepare(
    `INSERT INTO live_activity_tokens(token, account_id, arabic, created_at, activity_id, device_id, pushed_at, cap, handled, tz, quiet, mute, off) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)
     ON CONFLICT(token) DO UPDATE SET account_id = excluded.account_id, arabic = excluded.arabic,
       activity_id = excluded.activity_id, device_id = excluded.device_id,
       cap = excluded.cap, handled = excluded.handled, tz = excluded.tz, quiet = excluded.quiet, mute = excluded.mute, off = excluded.off,
       last = CASE WHEN live_activity_tokens.arabic = excluded.arabic AND live_activity_tokens.cap = excluded.cap THEN live_activity_tokens.last ELSE NULL END`,
  ).run(token.toLowerCase(), accountId, arabic ? 1 : 0, new Date(nowMs).toISOString(), extra.activityId || null, extra.deviceId || "", nowMs, ...calmOf(extra));
}

/** انتهت البطاقة (أو أُخفيت): يُحذف توكنها ويعود البدء عن بُعد متاحاً لذلك الجهاز. */
export function removeLiveToken(token: string, accountId?: string): number {
  const database = store();
  const row = database.prepare("SELECT account_id, device_id FROM live_activity_tokens WHERE token = ?").get(token.toLowerCase()) as { account_id: string; device_id: string } | undefined;
  if (!row || (accountId && row.account_id !== accountId)) return 0;
  database.prepare("UPDATE live_start_tokens SET started_at = 0 WHERE account_id = ? AND device_id = ?").run(row.account_id, row.device_id);
  return Number(database.prepare("DELETE FROM live_activity_tokens WHERE token = ?").run(token.toLowerCase()).changes);
}

export function saveStartToken(accountId: string, token: string, arabic: boolean, deviceId = "", nowMs = Date.now(), calm: CalmFields = {}): void {
  const database = store();
  /* جهازٌ واحد، توكنُ بدءٍ واحد: القديم (ولو لحسابٍ سابق على الجهاز) يزول. */
  if (deviceId) database.prepare("DELETE FROM live_start_tokens WHERE device_id = ? AND token <> ?").run(deviceId, token.toLowerCase());
  database.prepare(
    `INSERT INTO live_start_tokens(token, account_id, arabic, device_id, updated_at, cap, handled, tz, quiet, mute, off) VALUES(?,?,?,?,?,?,?,?,?,?,?)
     ON CONFLICT(token) DO UPDATE SET started_at = CASE WHEN live_start_tokens.account_id = excluded.account_id THEN live_start_tokens.started_at ELSE 0 END,
       started_event = CASE WHEN live_start_tokens.account_id = excluded.account_id THEN live_start_tokens.started_event ELSE '' END,
       account_id = excluded.account_id, arabic = excluded.arabic, device_id = excluded.device_id, updated_at = excluded.updated_at,
       cap = excluded.cap, handled = excluded.handled, tz = excluded.tz, quiet = excluded.quiet, mute = excluded.mute, off = excluded.off`,
  ).run(token.toLowerCase(), accountId, arabic ? 1 : 0, deviceId, nowMs, ...calmOf(calm));
}

export function removeStartToken(token: string): number {
  return Number(store().prepare("DELETE FROM live_start_tokens WHERE token = ?").run(token.toLowerCase()).changes);
}

/* ------------------------------------------------------------ الإرسال */

export interface PublishResult { updated: number; ended: number; started: number; failed: number; live: number }
export interface PublishOptions {
  /** طلباتٌ فُتحت الآن: العالي الخطورة منها يبدأ البطاقة عن بُعد. */
  opened?: string[];
  /** «تسجيل»: مزامنةٌ أولى لبطاقةٍ أنشأها التطبيق للتوّ — بأولوية 5. */
  quiet?: boolean;
  /** بدأ إيقافٌ طارئ الآن: اللحظة الحاسمة الوحيدة (غير الطلبات) التي قد تبدأ بطاقةً عن بُعد. */
  emergency?: boolean;
  /** حُسم طلبٌ أو مُحيت الطلبات: الودجت لا تنتظر ربع الساعة (المؤجَّل لا يُعاد إرساله). */
  urgent?: boolean;
  /** للاختبار: ما يُعدّ لحظاتٍ بدل المخزن الحقيقي. */
  world?: LiveWorld;
}

type Row = { token: string; account_id: string; arabic: number; last: string | null; created_at: string; device_id: string; pushed_at: number; pending: number | null; risk: number | null;
  cap: number; handled: string; off: string; tz: number; quiet: string; mute: string; event: string };
type AndroidRow = { token: string; account_id: string; device_id: string; registration_id: string; device_hash: string; last_key: string | null; last_hash: string | null; last_push_at: number; revision: number };

const activeRoles = () => new Map((openDatabase().prepare("SELECT id, role FROM accounts WHERE status = 'ACTIVE'").all() as Array<{ id: string; role: string }>)
  .map(row => [String(row.id), String(row.role)] as const));
const APPROVER_ROLES = new Set(["admin", "owner", "manager"]);
/* تطبيقٌ يفهم اللحظات (cap=2) يخدم الموظف أيضاً: طلبه عند المدير وجلسة تعليمه. */
const MOMENT_ROLES = new Set(["admin", "owner", "manager", "operator"]);
const handledSet = (text: string) => new Set(String(text || "").split(",").filter(Boolean));
const offSet = handledSet;
const calmOfRow = (row: { tz: number; quiet: string; mute: string }): CalmSettings => ({ tz: row.tz, quiet: row.quiet, mute: row.mute.split(",").filter(Boolean) as MomentKind[] });
const prefixOf = (event: string) => event.split(":")[0];

async function publishNow(approvals: MomentApproval[], nowMs: number, options: PublishOptions): Promise<PublishResult> {
  const result: PublishResult = { updated: 0, ended: 0, started: 0, failed: 0, live: 0 };
  const apnsReady = sender.configured(), androidReady = androidSender.configured();
  if (!apnsReady && !androidReady) return result;
  const database = store();
  const roles = activeRoles();
  const world = options.world ?? liveWorldFrom(approvals);
  const rows = apnsReady ? database.prepare("SELECT token, account_id, arabic, last, created_at, device_id, pushed_at, pending, risk, cap, handled, off, tz, quiet, mute, event FROM live_activity_tokens").all() as Row[] : [];
  await Promise.allSettled(rows.map(async row => {
    const role = roles.get(row.account_id);
    const rolesAllowed = row.cap === 2 ? MOMENT_ROLES : APPROVER_ROLES;
    if (!role || !rolesAllowed.has(role) || !(nowMs - Date.parse(row.created_at) < LIVE_MAX_AGE_MS)) { removeLiveToken(row.token); return; }
    const arabic = row.arabic === 1;
    let state: LiveState | null;
    let primary: Moment | null = null;
    if (row.cap === 2) {
      /* تطبيقٌ يفهم اللحظات: بطاقتُه الواحدة هي الأعلى أولويةً مما لم يُخفِه صاحبها (نفس البطاقة على جهازه، فلا «مبادلة» لبطاقةٍ لا يملكها). */
      const pick = pickMoment(momentsFor(world, row.account_id, role, nowMs), handledSet(row.handled), offSet(row.off));
      primary = pick.primary;
      state = primary ? momentState(primary, arabic, pick.others.length) : null;
    } else {
      /* تطبيقٌ أقدم لا يعرف غيرها: «طلبات الاعتماد» كما كانت، حرفاً بحرف. */
      state = liveStateFor(approvals, arabic, nowMs, role, row.account_id);
    }
    const final = !!primary && isFinalMoment(primary);
    const signature = state ? (final ? "final:" : "") + JSON.stringify(state) : "end";
    const changed = row.last !== signature;
    if (state && !final && !changed && nowMs - row.pushed_at < LIVE_BEAT_MS) { result.live += 1; return; }
    /* 10 للحاسم وحده، ومرةً واحدة (التوقيع لا يتكرّر): طلبٌ زاد أو خطورةٌ ارتفعت، إيقافٌ طارئ جديد، أو قرارٌ وصل في طلبي، أو انتهى كل شيء. الباقي 5. */
    const was = prefixOf(row.event);
    let urgent = false;
    if (!options.quiet && changed) {
      if (!state) urgent = true;
      else if (row.cap !== 2) urgent = row.pending === null || state.pending > row.pending || state.risk > (row.risk ?? 0);
      else if (primary!.kind === "approvals") urgent = was !== "approvals" || row.pending === null || state.pending > row.pending || state.risk > (row.risk ?? 0);
      else urgent = DECISIVE_KINDS.has(primary!.kind) && primary!.eventKey !== row.event;
    }
    let answer;
    if (final && state && primary) {
      const linger = primary.kind === "emergency" ? FINAL_LINGER_MS : RESULT_LINGER_MS;
      answer = await sender.sendLiveActivity(row.token, finalPayload(state, primary.finalAt ?? nowMs, linger, nowMs), { priority: urgent ? 10 : 5, ttlSeconds: 3600 });
      if (answer.gone || answer.ok) { removeLiveToken(row.token); if (answer.ok) result.ended += 1; return; }
      result.failed += 1; result.live += 1; return;
    }
    answer = await sender.sendLiveActivity(row.token, livePayload(state, arabic, nowMs), { priority: urgent ? 10 : 5, ...(state ? {} : { ttlSeconds: 3600 }) });
    if (answer.gone || (answer.ok && !state)) { removeLiveToken(row.token); if (answer.ok) result.ended += 1; return; }
    result.live += 1;
    if (!answer.ok) { result.failed += 1; return; }
    result.updated += 1;
    database.prepare("UPDATE live_activity_tokens SET last = ?, pushed_at = ?, pending = ?, risk = ?, event = ? WHERE token = ?")
      .run(signature, nowMs, state!.pending, state!.risk, primary?.eventKey ?? row.event, row.token);
  }));
  if (apnsReady && (options.opened?.length || options.emergency)) await startNow(approvals, world, nowMs, options, roles, result);
  if (androidReady) await publishAndroidLive(database, world, nowMs, options, roles, result);
  return result;
}

async function publishAndroidLive(database: ReturnType<typeof openDatabase>, world: LiveWorld, nowMs: number, options: PublishOptions,
  roles: Map<string, string>, result: PublishResult) {
  const rows = database.prepare(`SELECT token, account_id, device_id, registration_id, device_hash, last_key, last_hash, last_push_at, revision
    FROM live_android_tokens ORDER BY COALESCE(last_push_at, 0) LIMIT 300`).all() as AndroidRow[];
  await Promise.allSettled(rows.map(async row => {
    const role = roles.get(row.account_id);
    if (!role || !ANDROID_LIVE_ROLES.has(role) || !/^[a-f0-9]{64}$/.test(row.device_hash)) {
      database.prepare("DELETE FROM live_android_tokens WHERE token = ?").run(row.token); return;
    }
    const pick = pickMoment(momentsFor(world, row.account_id, role, nowMs), new Set(), new Set());
    const primary = pick.primary;
    const state = primary ? momentState(primary, false, pick.others.length) : null;
    const final = !!primary && isFinalMoment(primary);
    const key = primary ? hashedNahjEventKey(primary.eventKey) : "";
    const signature = state ? JSON.stringify(state) : "end";
    const changed = signature !== (row.last_hash || "");
    if (state && !final && !changed && nowMs - row.last_push_at < LIVE_BEAT_MS) { result.live++; return; }
    const action = !state ? (row.last_key ? "end" : null) : final ? "end" : row.last_key === key ? "update" : "start";
    if (!action) return;
    const decisive = !!primary && (primary.kind === "emergency" || primary.kind === "approvals" || primary.kind === "request");
    const urgent = !options.quiet && changed && decisive && (primary!.kind === "emergency" || (state!.risk >= 2 && (row.last_key !== key || row.last_hash === null)));
    const revision = row.revision + 1;
    const sinceMs = state?.since === undefined ? undefined : (state.since + APPLE_EPOCH) * 1000;
    const finalAt = primary?.finalAt;
    const expiresAt = action === "end" ? 0 : finalAt !== undefined
      ? Math.min(finalAt, nowMs) + (primary?.kind === "emergency" ? FINAL_LINGER_MS : RESULT_LINGER_MS)
      : sinceMs !== undefined ? sinceMs + LIVE_STALE_SECONDS * 1000 : nowMs + LIVE_STALE_SECONDS * 1000;
    const safeState: LiveState = state || { pending: 0, risk: 0, arabic: false, moment: "approvals", stage: "waiting" };
    const eventKey = action === "end" ? (row.last_key || key) : key;
    const data = nahjLiveFcmData(action, safeState, eventKey, row.device_hash, expiresAt, revision);
    if (!data) return;
    const claim = database.prepare(`UPDATE live_android_tokens SET last_key = ?, last_hash = ?, last_push_at = ?, revision = ?, updated_at = ?
      WHERE token = ? AND revision = ?`).run(action === "end" ? null : key, action === "end" ? null : signature, nowMs, revision,
        new Date(nowMs).toISOString(), row.token, row.revision);
    if (!claim.changes) return;
    let sent: { ok: boolean; gone?: boolean; reason?: string };
    try { sent = await androidSender.send(row.token, data, urgent); } catch { sent = { ok: false, reason: "FCM_SEND_FAILED" }; }
    if (sent.ok) {
      if (action === "start") result.started++;
      else if (action === "end") result.ended++;
      else result.updated++;
      result.live++;
      return;
    }
    if (sent.gone) database.prepare("DELETE FROM live_android_tokens WHERE token = ?").run(row.token);
    else {
      database.prepare(`UPDATE live_android_tokens SET last_key = ?, last_hash = ?, last_push_at = ? WHERE token = ? AND revision = ?`)
        .run(row.last_key, row.last_hash, row.last_push_at, row.token, revision);
      result.failed++;
      result.live++;
      console.warn("[NAHJ] Android live send failed:", sent.reason || "unknown");
    }
  }));
}

const DECISIVE_KINDS: ReadonlySet<MomentKind> = new Set<MomentKind>(["emergency", "approvals", "request"]);

/** ما يُقرأ لسطر تنبيه البدء: الإيقاف الطارئ من المخزن، أو أعلى طلبٍ منتظر من نسخة الطلبات. */
function alertDetail(m: LiveState, approvals: MomentApproval[], options: PublishOptions) {
  if (m.moment === "emergency") {
    const pause = options.world ? null : db.emergencyPause;
    return pause?.active ? { by: pause.by, reason: pause.reason } : null;
  }
  const top = approvals.find(a => a.id === m.top);
  return top ? { workTitle: top.workTitle, amountKwd: typeof top.payload?.amountKwd === "number" ? top.payload.amountKwd : undefined } : null;
}

async function startNow(approvals: MomentApproval[], world: LiveWorld, nowMs: number, options: PublishOptions, roles: Map<string, string>, result: PublishResult) {
  const opened = options.opened ?? [];
  const urgent = approvals.filter(a => a.id && opened.includes(a.id) && isLiveApproval(a) && liveRiskRank(a.riskLevel) >= 2);
  if (!urgent.length && !options.emergency) return;
  const database = store();
  database.prepare("DELETE FROM live_start_tokens WHERE updated_at < ?").run(nowMs - START_FRESH_MS);
  const rows = database.prepare("SELECT token, account_id, arabic, device_id, started_at, started_event, cap, handled, off, tz, quiet, mute FROM live_start_tokens")
    .all() as Array<{ token: string; account_id: string; arabic: number; device_id: string; started_at: number; started_event: string; cap: number; handled: string; off: string; tz: number; quiet: string; mute: string }>;
  await Promise.allSettled(rows.map(async row => {
    const role = roles.get(row.account_id);
    if (!role || nowMs - row.started_at < LIVE_ACTIVE_MS) return;
    const arabic = row.arabic === 1;
    let state: LiveState | null = null;
    let eventKey = "";
    let kind: MomentKind = "approvals";
    if (row.cap === 2) {
      /* بطاقةٌ تُبدأ عن بُعد حين تكون لحظتها الأولى حاسمةً (إيقافٌ طارئ جديد أو طلبٌ عالي الخطورة جديد) وهي الأعلى لهذا الشخص. */
      if (!MOMENT_ROLES.has(role)) return;
      const pick = pickMoment(momentsFor(world, row.account_id, role, nowMs), handledSet(row.handled), offSet(row.off));
      const m = pick.primary;
      if (!m || isFinalMoment(m)) return;
      const startable = (m.kind === "emergency" && !!options.emergency)
        || (m.kind === "approvals" && urgent.some(a => canDecide(role, a.requiredRole) && !selfBarred(a, row.account_id, role)) && (m.risk ?? 0) >= 2);
      if (!startable || row.started_event === m.eventKey) return;
      state = momentState(m, arabic, pick.others.length);
      eventKey = m.eventKey; kind = m.kind;
    } else {
      if (!APPROVER_ROLES.has(role) || !urgent.some(a => canDecide(role, a.requiredRole) && !selfBarred(a, row.account_id, role))) return;
      state = liveStateFor(approvals, arabic, nowMs, role, row.account_id);
    }
    const running = database.prepare("SELECT 1 FROM live_activity_tokens WHERE account_id = ? AND device_id = ? AND created_at > ?")
      .get(row.account_id, row.device_id, new Date(nowMs - LIVE_ACTIVE_MS).toISOString());
    if (running || !state) return;
    const alerted = database.prepare("SELECT 1 FROM push_devices WHERE account_id = ?").get(row.account_id);
    const sound = !alerted && (row.cap !== 2 || soundVerdict(kind, calmOfRow(row), nowMs) === "alert");
    /* يُحجز قبل الإرسال فلا يتكرّر مع طلبٍ متزامن؛ ويُفكّ إن لم يخرج. */
    database.prepare("UPDATE live_start_tokens SET started_at = ?, started_event = ? WHERE token = ?").run(nowMs, eventKey, row.token);
    const answer = await sender.sendLiveActivity(row.token, startPayload(state, sound, nowMs, startAlertText(state, alertDetail(state, approvals, options))), { priority: 10, ttlSeconds: 3600 });
    if (answer.ok) { result.started += 1; result.live += 1; return; }
    if (answer.gone) removeStartToken(row.token);
    else { result.failed += 1; database.prepare("UPDATE live_start_tokens SET started_at = 0, started_event = ? WHERE token = ?").run(row.started_event, row.token); }
  }));
}

/* واحدٌ في كل مرة (خادمٌ واحد: max-instances=1)، فلا تتكرّر دفعةٌ بين طلبين متزامنين. */
let queue: Promise<unknown> = Promise.resolve();
export function publishLive(approvals: Array<LiveApproval | MomentApproval>, nowMs = Date.now(), options: PublishOptions = {}): Promise<PublishResult> {
  const copy: MomentApproval[] = approvals.map(a => ({
    id: a.id, status: a.status, riskLevel: a.riskLevel, requestedAt: a.requestedAt, requiredRole: a.requiredRole, requestedBy: a.requestedBy,
    actionName: a.actionName, reasonCode: a.reasonCode, workTitle: a.workTitle,
    payload: a.payload ? { channel: a.payload.channel, ...(typeof a.payload.amountKwd === "number" ? { amountKwd: a.payload.amountKwd } : {}) } : undefined,
    decidedAtIso: (a as MomentApproval).decidedAtIso ?? ((a as { decisionRecord?: { decidedAtIso?: string } }).decisionRecord?.decidedAtIso),
  }));
  const run = queue.then(() => publishNow(copy, nowMs, options));
  queue = run.catch(() => undefined);
  return run;
}

/**
 * يُنتظر داخل الطلب الذي غيّر الأمر، بمهلة، ولا يُسقطه أبداً. وبعده تُحجز نبضةٌ إن بقيت بطاقةٌ قائمة.
 */
export async function liveChanged(approvals: Array<LiveApproval | MomentApproval>, options: PublishOptions = {}): Promise<void> {
  await liveCardsChanged(approvals, options);
  /* الودجت بعد البطاقة دائماً. «quiet» تسجيلُ بطاقةٍ لا تغييرَ فيه. */
  if (!options.quiet) await widgetsChanged(!!options.opened?.length || !!options.emergency || !!options.urgent);
}

async function liveCardsChanged(approvals: Array<LiveApproval | MomentApproval>, options: PublishOptions): Promise<void> {
  if (!sender.configured() && !androidSender.configured()) return;
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    await Promise.race([
      publishLive(approvals, Date.now(), options).then(async done => { if (done.live) await bookHeartbeat(done.failed > 0); }),
      new Promise<void>(resolve => { timer = setTimeout(resolve, SEND_BUDGET_MS); }),
    ]);
  } catch (error) {
    console.warn("[NAHJ] live activity push failed:", error instanceof Error ? error.message : error);
  } finally {
    if (timer) clearTimeout(timer);
  }
}

/* ------------------------------------------------------------ النبضة (Cloud Tasks) */

type Fetch = typeof fetch;
const BUCKET_MS = 15 * 60 * 1000;
const RETRY_BUCKET_MS = 5 * 60 * 1000;

let warnedMissing = false;
/** التحديث الدوري يقوم على إعدادٍ في السحابة لا يظهر في الشيفرة: غيابه لا يُسقط شيئاً لكن البطاقة تشيخ بعد ثلاث ساعات، فيُقال مرةً في السجل. */
function warnHeartbeatMissing(): void {
  if (warnedMissing) return;
  warnedMissing = true;
  console.warn("[NAHJ] live heartbeat is not configured (LIVE_HEARTBEAT_QUEUE / LIVE_HEARTBEAT_URL / LIVE_TRIGGER_SA): cards refresh only when a request changes them and go stale after 3 hours. Run scripts/setup-live-activity-events.sh.");
}
/** للاختبار. */
export function resetHeartbeatWarning(): void { warnedMissing = false; }

/**
 * مهمةٌ واحدة لكل ربع ساعة (اسمها هو الربع نفسه، فالحجز المكرّر يُرفض 409). بلا Scheduler ولا معالجٍ دائم،
 * ومليون عمليةٍ شهرياً مجاناً. بلا الإعدادات (قبل setup-live-activity-events.sh) لا يُحجز شيء.
 */
export async function bookHeartbeat(retry = false, nowMs = Date.now(), env = process.env, request: Fetch = fetch): Promise<boolean> {
  const queueName = env.LIVE_HEARTBEAT_QUEUE, url = env.LIVE_HEARTBEAT_URL, serviceAccountEmail = env.LIVE_TRIGGER_SA;
  if (!queueName || !url || !serviceAccountEmail) { warnHeartbeatMissing(); return false; }
  const bucket = retry ? RETRY_BUCKET_MS : BUCKET_MS;
  const at = Math.ceil((nowMs + (retry ? 0 : LIVE_BEAT_MS) + 60_000) / bucket) * bucket;
  try {
    const metadata = await request("http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token",
      { headers: { "Metadata-Flavor": "Google" }, signal: AbortSignal.timeout(4000) });
    const { access_token } = await metadata.json() as { access_token: string };
    const response = await request(`https://cloudtasks.googleapis.com/v2/${queueName}/tasks`, {
      method: "POST",
      headers: { authorization: `Bearer ${access_token}`, "content-type": "application/json" },
      body: JSON.stringify({ task: {
        name: `${queueName}/tasks/beat-${retry ? "r" : "b"}-${at}`,
        scheduleTime: new Date(at).toISOString(),
        httpRequest: { url, httpMethod: "POST", oidcToken: { serviceAccountEmail } },
      } }),
      signal: AbortSignal.timeout(5000),
    });
    if (response.ok || response.status === 409) return true;
    console.warn("[NAHJ] live heartbeat not booked:", response.status);
  } catch (error) {
    console.warn("[NAHJ] live heartbeat not booked:", error instanceof Error ? error.message : error);
  }
  return false;
}

export type TriggerClaims = { email?: unknown; email_verified?: unknown; aud?: string | string[] };

export function triggerClaimsAllowed(claims: TriggerClaims | undefined, serviceAccount: string, hosts: string): boolean {
  if (!claims || !serviceAccount || claims.email_verified !== true || claims.email !== serviceAccount) return false;
  const allowed = new Set(hosts.toLowerCase().split(/[|,\s]+/).filter(Boolean));
  return [claims.aud ?? []].flat().some(aud => {
    try { const url = new URL(aud); return url.protocol === "https:" && allowed.has(url.host.toLowerCase()); } catch { return false; }
  });
}

let googleKeys: ReturnType<typeof createRemoteJWKSet> | null = null;
let verifyIdToken = async (token: string): Promise<TriggerClaims> => {
  googleKeys ??= createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));
  const { payload } = await jwtVerify(token, googleKeys, { issuer: ["https://accounts.google.com", "accounts.google.com"] });
  return payload as TriggerClaims;
};
/** للاختبار. */
export function setTriggerVerifier(next: typeof verifyIdToken): void { verifyIdToken = next; }

/* نافذةٌ لكل عنوان على المسارات العامة، وللنبضة على المرفوض وحده. */
const windows = new Map<string, { count: number; until: number }>();
function limited(key: string, max: number, nowMs = Date.now()): boolean {
  if (windows.size > 5000) windows.clear();
  const entry = windows.get(key);
  if (!entry || entry.until < nowMs) { windows.set(key, { count: 1, until: nowMs + 60_000 }); return false; }
  return ++entry.count > max;
}

/**
 * مساراتٌ بلا جلسة، قبل المصادقة: إلغاء التسجيل (حيازةُ التوكن هي الإذن، ولا يفعل إلا الحذف — فيعمل من
 * الخلفية وبعد الخروج بلا صفحة)، والنبضة (بتوكن OIDC من حساب الخدمة المخصّص وحده).
 */
export function registerPublicLiveRoutes(router: Router): Router {
  const remove = (drop: (token: string) => number) => (req: Request, res: Response) => {
    if (limited(`remove:${req.ip}`, 60)) return void res.status(429).json({ success: false });
    const token = typeof req.body?.token === "string" ? req.body.token.trim() : "";
    if (!LIVE_TOKEN_PATTERN.test(token)) return void res.status(400).json({ success: false });
    drop(token);
    res.json({ success: true });
  };
  router.post("/unregister", remove(token => removeLiveToken(token)));
  router.post("/start-token/remove", remove(removeStartToken));
  router.post("/android-token/remove", (req: Request, res: Response) => {
    if (limited(`android-remove:${req.ip}`, 60)) return void res.status(429).json({ success: false });
    const token = typeof req.body?.fcmToken === "string" ? req.body.fcmToken.trim() : "";
    const deviceId = typeof req.body?.deviceId === "string" ? req.body.deviceId.trim() : "";
    const registrationId = typeof req.body?.registrationId === "string" ? req.body.registrationId.trim() : "";
    if (!validNahjFcmToken(token) || !/^[a-f0-9]{32}$/.test(deviceId) || !/^[a-f0-9]{32}$/.test(registrationId)) return void res.json({ success: true });
    const database = store();
    withImmediateTransaction(database, () => {
      const row = database.prepare("SELECT token FROM live_android_tokens WHERE device_id = ? AND registration_id = ?").get(deviceId, registrationId) as { token: string } | undefined;
      if (row && row.token !== token) return;
      database.prepare(`INSERT INTO live_android_revocations(device_id, registration_id, token_hash, revoked_at) VALUES(?,?,?,?)
        ON CONFLICT(device_id, registration_id) DO NOTHING`).run(deviceId, registrationId, sha256(token), new Date().toISOString());
      database.prepare("DELETE FROM live_android_tokens WHERE device_id = ? AND registration_id = ? AND token = ?").run(deviceId, registrationId, token);
    });
    res.json({ success: true });
  });
  router.post("/heartbeat", async (req: Request, res: Response) => {
    const refuse = (status: 401 | 403) => void res.status(limited(`beat:${req.ip}`, 10) ? 429 : status).end();
    const token = /^Bearer (\S+)$/.exec(req.headers.authorization || "")?.[1];
    if (!token) return refuse(401);
    let claims: TriggerClaims;
    try { claims = await verifyIdToken(token); } catch { return refuse(401); }
    if (!triggerClaimsAllowed(claims, process.env.LIVE_TRIGGER_SA || "", process.env.LIVE_EVENTS_HOSTS || "")) return refuse(403);
    try {
      const done = await publishLive(db.approvalRequests);
      if (done.live) await bookHeartbeat(done.failed > 0);
      res.json({ ok: true, updated: done.updated, ended: done.ended });
    } catch (error) {
      console.warn("[NAHJ] live heartbeat failed:", error instanceof Error ? error.message : error);
      res.status(503).json({ ok: false });
    }
  });
  return router;
}

const arabicFrom = (value: unknown) => !(value === false || value === "false" || value === "0");
const text = (value: unknown, max = 100) => (typeof value === "string" ? value.trim().slice(0, max) : "");

/** مساراتُ صاحب الجلسة (داخل /api/push). صندوق العرض لا يُسجّل شيئاً. */
export function registerLiveRoutes(router: Router): void {
  router.post("/live-activity", async (req: AuthenticatedRequest, res: Response) => {
    const token = text(req.body?.token, 500);
    if (!LIVE_TOKEN_PATTERN.test(token)) return res.status(400).json({ success: false });
    if (!req.account) return res.status(401).json({ success: false });
    if (db.isDemo) return res.json({ success: true, demo: true });
    if (req.body?.end === true) return res.json({ success: true, removed: removeLiveToken(token, req.account.id) });
    const calm = readCalm(req.body);
    saveLiveToken(req.account.id, token, arabicFrom(req.body?.arabic), { activityId: text(req.body?.activityId), deviceId: text(req.body?.deviceId), cap: calm.cap, handled: calm.handled, off: calm.off, calm: calm.calm });
    /* بطاقةٌ بدأها الخادم أو سُجّلت بعد تغيّرٍ فاتها: تُزامَن الآن. */
    await liveChanged(db.approvalRequests, { quiet: true });
    res.json({ success: true });
  });

  router.post("/live-start-token", (req: AuthenticatedRequest, res: Response) => {
    const token = text(req.body?.token, 500);
    if (!LIVE_TOKEN_PATTERN.test(token)) return res.status(400).json({ success: false });
    if (!req.account) return res.status(401).json({ success: false });
    if (db.isDemo) return res.json({ success: true, demo: true });
    const calm = readCalm(req.body);
    saveStartToken(req.account.id, token, arabicFrom(req.body?.arabic), text(req.body?.deviceId), Date.now(), { cap: calm.cap, handled: calm.handled, off: calm.off, calm: calm.calm });
    res.json({ success: true });
  });

  router.post("/android-token", async (req: AuthenticatedRequest, res: Response) => {
    if (!req.account) return res.status(401).json({ success: false });
    if (db.isDemo || !ANDROID_LIVE_ROLES.has(req.account.role)) return res.status(403).json({ success: false });
    const token = text(req.body?.fcmToken, 4096), deviceId = text(req.body?.deviceId, 32), registrationId = text(req.body?.registrationId, 32);
    const presentedKey = text(req.body?.deviceKey, 128);
    if (!validNahjFcmToken(token) || !/^[a-f0-9]{32}$/.test(deviceId) || !/^[a-f0-9]{32}$/.test(registrationId)
        || (presentedKey && !/^[a-f0-9]{48,128}$/.test(presentedKey))) return res.status(400).json({ success: false });
    const database = store();
    const blocked = database.prepare("SELECT 1 AS x FROM live_android_revocations WHERE device_id = ? AND registration_id = ?").get(deviceId, registrationId);
    if (blocked) return res.status(409).json({ success: false, code: "REVOKED" });
    const devices = database.prepare("SELECT COUNT(*) AS c FROM live_android_tokens WHERE account_id = ? AND device_id <> ?").get(req.account.id, deviceId) as { c: number | string };
    if (Number(devices.c) >= ANDROID_DEVICE_CAP) return res.status(409).json({ success: false, code: "DEVICE_CAP" });
    let deviceKey = "";
    try {
      withImmediateTransaction(database, () => {
        if (database.prepare("SELECT 1 AS x FROM live_android_revocations WHERE device_id = ? AND registration_id = ?").get(deviceId, registrationId)) throw new Error("REVOKED");
        const existing = database.prepare("SELECT account_id, device_hash FROM live_android_tokens WHERE token = ?").get(token) as { account_id: string; device_hash: string } | undefined;
        if (existing && existing.account_id !== req.account!.id && (!presentedKey || !safeHexEqual(existing.device_hash, sha256(presentedKey)))) throw new Error("OWNER_MISMATCH");
        const same = existing && existing.account_id === req.account!.id && presentedKey && safeHexEqual(existing.device_hash, sha256(presentedKey));
        deviceKey = same ? presentedKey : randomBytes(24).toString("hex");
        database.prepare("DELETE FROM live_android_tokens WHERE device_id = ? AND token <> ?").run(deviceId, token);
        database.prepare(`INSERT INTO live_android_tokens(token, account_id, device_id, registration_id, device_hash, created_at, updated_at)
          VALUES(?,?,?,?,?,?,?) ON CONFLICT(token) DO UPDATE SET account_id = excluded.account_id, device_id = excluded.device_id,
          registration_id = excluded.registration_id, device_hash = excluded.device_hash, last_key = NULL, last_hash = NULL,
          revision = live_android_tokens.revision + 1, updated_at = excluded.updated_at`).run(token, req.account!.id, deviceId,
            registrationId, sha256(deviceKey), new Date().toISOString(), new Date().toISOString());
      });
    } catch (error) {
      if (String(error).includes("REVOKED")) return res.status(409).json({ success: false, code: "REVOKED" });
      if (String(error).includes("OWNER_MISMATCH")) return res.status(403).json({ success: false });
      throw error;
    }
    await liveChanged(db.approvalRequests, { quiet: true });
    res.json({ success: true, deviceKey });
  });

  /* لحظات هذا الحساب كما يراها الخادم (أعدادٌ وكلماتٌ مغلقة، بلا نصّ): التطبيق يختار منها بطاقته مع ما أخفاه وما أسكته. */
  router.get("/live-moments", (req: AuthenticatedRequest, res: Response) => {
    if (!req.account) return res.status(401).json({ success: false });
    if (limited(`moments:${req.account.id}`, 30)) return res.status(429).json({ success: false });
    const now = Date.now();
    if (db.isDemo || !MOMENT_ROLES.has(req.account.role)) return res.json({ account: req.account.id, now, moments: [] });
    const arabic = arabicFrom(req.query?.ar);
    const moments = momentsFor(liveWorldFrom(db.approvalRequests.map(a => ({ ...a, decidedAtIso: (a.decisionRecord as { decidedAtIso?: string } | undefined)?.decidedAtIso }))), req.account.id, req.account.role, now);
    res.json({
      account: req.account.id, now,
      moments: moments.map(m => ({ kind: m.kind, eventKey: m.eventKey, cls: m.cls, rank: m.rank, final: isFinalMoment(m), finalAt: m.finalAt, state: momentState(m, arabic, 0) })),
    });
  });

  /* قراءة Android (لا نشاط حيّ هناك): ما ينتظر صاحب الجلسة، بالأعداد وحدها. since بالمللي ثانية. */
  router.get("/live-state", (req: AuthenticatedRequest, res: Response) => {
    if (!req.account) return res.status(401).json({ success: false });
    const now = Date.now();
    const modern = String(req.query?.cap ?? "") === "2";
    let state: LiveState | null = null;
    let eventKey = "";
    if (!db.isDemo && modern && ANDROID_LIVE_ROLES.has(req.account.role)) {
      const approvals = db.approvalRequests.map(a => ({ ...a, decidedAtIso: (a.decisionRecord as { decidedAtIso?: string } | undefined)?.decidedAtIso }));
      const pick = pickMoment(momentsFor(liveWorldFrom(approvals), req.account.id, req.account.role, now), new Set(), new Set());
      if (pick.primary) { state = momentState(pick.primary, true, pick.others.length); eventKey = pick.primary.eventKey; }
    } else if (!db.isDemo) state = liveStateFor(db.approvalRequests, true, now, req.account.role, req.account.id);
    res.json({
      account: req.account.id,
      state: state && { pending: state.pending, risk: state.risk, kind: state.kind, moment: state.moment, stage: state.stage, count: state.n ?? state.pending,
        others: state.others ?? 0, eventKeyHash: eventKey ? hashedNahjEventKey(eventKey) : undefined,
        ...(state.since === undefined ? {} : { since: Math.round((state.since + APPLE_EPOCH) * 1000) }) },
    });
  });
}
