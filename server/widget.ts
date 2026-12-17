/**
 * ما تعرضه ودجت الشاشة الرئيسية (apple/ios/App/Shared/NahjGlance.swift يطابقه): أعدادٌ وكلماتٌ من قوائم مغلقة،
 * ورمزُ الحالة واسمُ إجرائها. لا اسم شخص ولا هاتف ولا عنوان حالة ولا مبلغ ولا سبب.
 *
 * كل دورٍ يقرأ ما يخصه: الاعتمادات لمن يحسمها وحده، والعمل وصحة المهارات لكل حساب مؤسسة، والمسوّق لا شيء له.
 * القراءة من المخزن المحمَّل في الذاكرة، ولا قراءة بيانات قبل أن تُعِدّ المؤسسة نفسها (البذرة والمحاكي لا يظهران).
 */
import type { Request, Response, Router } from "express";
import { createHash } from "node:crypto";
import { openDatabase } from "./persistence.ts";
import { resolveSession, type AuthenticatedRequest } from "./auth.ts";
import { db } from "./db.ts";
import { DemoSandbox } from "./db.ts";
import { createApnsSender, type ApnsSender } from "./apnsPush.ts";
import { canDecide, isLiveApproval, liveKind, liveRiskRank, selfBarred } from "./liveApprovals.ts";
import { createNahjGlanceFcmSender } from "./liveFcm.ts";
import { createGlance, glanceBearer, glanceSha, type GlanceRecord } from "./widgetGlance.ts";
import { widgetKeyOwners, widgetKeyStore } from "./widgetKeys.ts";
import type { ApprovalRequest, Skill, WorkItem } from "../src/types";

/** مفتاحٌ لم يجدّده تطبيقٌ مسجَّل الدخول خلال هذه المدة يموت (التطبيق يجدّده أسبوعياً). */
export const WIDGET_KEY_MAX_MS = 14 * 24 * 3600 * 1000;
const PUSH_BUDGET_MS = 4_000;
const DECIDERS = new Set(["owner", "admin", "manager"]);
const READERS = new Set(["owner", "admin", "manager", "operator", "viewer"]);
const sha = (value: string) => createHash("sha256").update(value).digest("hex");

export interface WidgetWorld {
  configured: boolean;
  approvals: ApprovalRequest[];
  work: WorkItem[];
  skills: Skill[];
  pause: { active: boolean; at?: string } | null;
}

const seconds = (iso: unknown): number | undefined => {
  const text = String(iso ?? "");
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(text)) return undefined;
  const t = Date.parse(text);
  return Number.isFinite(t) ? Math.floor(t / 1000) : undefined;
};
const WORK_ORDER: Record<string, number> = { escalated: 0, waiting_approval: 1, waiting_documents: 2, collecting_data: 3, queued: 4, executing: 5 };

export function widgetReading(world: WidgetWorld, accountId: string, role: string, english: boolean) {
  if (!world.configured || !READERS.has(role)) return null;
  let approvals: object | undefined;
  if (DECIDERS.has(role)) {
    const at = (a: ApprovalRequest) => Date.parse(String(a.requestedAt));
    const waiting = world.approvals
      .filter(a => isLiveApproval(a) && canDecide(role, a.requiredRole) && !selfBarred(a, accountId, role))
      .sort((x, y) => liveRiskRank(y.riskLevel) - liveRiskRank(x.riskLevel) || at(x) - at(y));
    const times = waiting.map(at).filter(Number.isFinite);
    approvals = {
      n: waiting.length,
      risk: waiting.length ? liveRiskRank(waiting[0].riskLevel) : 0,
      ...(times.length ? { since: Math.floor(Math.min(...times) / 1000) } : {}),
      items: waiting.slice(0, 8).map(a => ({
        id: String(a.id).replace(/[^A-Za-z0-9_-]/g, "").slice(0, 80), kind: liveKind(a.actionName, a.reasonCode),
        risk: liveRiskRank(a.riskLevel), since: seconds(a.requestedAt),
      })),
    };
  }
  /* البذرة يمنعها configured (الإعداد يمحوها) لا شكلُ التاريخ: حالاتٌ حقيقية خُزِّنت بـ«الآن». حالات المحاكي لا تُعدّ. */
  const open = world.work.filter(w => w.state !== "completed" && (w as { details?: { channel?: string } }).details?.channel !== "simulator");
  const asked = new Map(world.approvals.map(a => [a.workItemId, seconds(a.requestedAt)]));
  const made = (w: WorkItem) => seconds(w.createdAt) ?? asked.get(w.id) ?? Number.MAX_SAFE_INTEGER;
  const next = [...open].sort((a, b) => (WORK_ORDER[a.state] ?? 9) - (WORK_ORDER[b.state] ?? 9)
    || liveRiskRank(b.riskLevel) - liveRiskRank(a.riskLevel) || made(a) - made(b))[0];
  const stopped = world.skills.filter(s => s.killSwitchActive || s.status === "paused").length;
  const pausedAt = world.pause?.active ? seconds(world.pause.at) : undefined;
  return {
    english,
    ...(approvals ? { approvals } : {}),
    work: {
      open: open.length,
      escalated: open.filter(w => w.state === "escalated").length,
      ...(next ? { next: { code: String(next.code || "").slice(0, 24), label: String(next.skillName || "").slice(0, 48), state: next.state } } : {}),
    },
    health: {
      running: world.skills.filter(s => s.status === "active" && !s.killSwitchActive).length,
      stopped,
      paused: !!world.pause?.active,
      ...(pausedAt ? { pausedAt } : {}),
    },
  };
}

const realWorld = (): WidgetWorld => ({
  configured: !db.isDemo && db.organizationConfigured,
  approvals: db.approvalRequests, work: db.workItems, skills: db.skills, pause: db.emergencyPause,
});

type AccountRow = { role: string; status: string; password_hash: string };
const accountRow = (id: string) => openDatabase().prepare("SELECT role, status, password_hash FROM accounts WHERE id = ?").get(id) as AccountRow | undefined;

/** ما يُفحص عند كل قراءة: الحساب نشط، دوره وكلمة مروره كما كانا يوم أُصدر المفتاح، ولم تطل غيبة التطبيق. */
function stillAllowed(record: GlanceRecord, nowMs: number): AccountRow | null {
  const row = accountRow(record.owner);
  if (!row || row.status !== "ACTIVE") return null;
  let scope: { r?: string; p?: string; at?: number };
  try { scope = JSON.parse(record.scope || "{}"); } catch { return null; }
  if (scope.r !== row.role || scope.p !== sha(row.password_hash).slice(0, 16)) return null;
  return nowMs - Number(scope.at || 0) <= WIDGET_KEY_MAX_MS ? row : null;
}

let sender: ApnsSender = createApnsSender();
export function setWidgetSender(next: ApnsSender): void { sender = next; }

let fcmSender = createNahjGlanceFcmSender();
export function setWidgetFcmSender(next: typeof fcmSender): void { fcmSender = next; }

export const widgetGlance = createGlance({
  store: widgetKeyStore,
  read: async record => {
    const row = stillAllowed(record, Date.now());
    return row ? widgetReading(realWorld(), record.owner, row.role, record.language === "en") : "refused";
  },
  send: async (kind, token) => {
    const result = await sender.sendWidget(token, kind);
    return { sent: result.ok, dead: result.gone, reason: result.skipped ? "APNS_NOT_CONFIGURED" : result.error };
  },
  sendFcm: token => fcmSender(token),
  readingOn: () => process.env.NAHJ_WIDGET_READING_OFF !== "1",
  pushOn: () => process.env.NAHJ_WIDGET_PUSH_OFF !== "1",
});

let pausedBefore: boolean | null = null;
let queue: Promise<unknown> = Promise.resolve();

/**
 * تغيّر شيءٌ قد تعرضه الودجت. لا يرمي ولا يطيل الطلب فوق المهلة، ويُستدعى بعد إرسال البطاقة الحية فلا يؤخّرها.
 * العاجل (طلبٌ جديد أو محسوم، مهارةٌ أُوقفت أو شُغّلت، إيقافٌ طارئ أو رفعه) لا ينتظر ربع الساعة. والمؤجَّل لا يُسجَّل مُرسلاً.
 */
export async function widgetsChanged(urgent = false): Promise<void> {
  /* بلا APNs تبقى ودجت أندرويد تُنبَّه: كل قناةٍ تقول وحدها إنها غير مهيأة. */
  if (db.isDemo) return;
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    const paused = !!db.emergencyPause?.active;
    const flipped = pausedBefore !== null && pausedBefore !== paused;
    pausedBefore = paused;
    const run = queue.then(() => Promise.all(widgetKeyOwners().map(owner =>
      widgetGlance.changed(owner, { urgent: urgent || flipped })
        .catch(error => console.warn("[NAHJ] widget push not delivered:", error instanceof Error ? error.message : error)))));
    queue = run.catch(() => undefined);
    await Promise.race([run, new Promise<void>(resolve => { timer = setTimeout(resolve, PUSH_BUDGET_MS); })]);
  } catch (error) {
    console.warn("[NAHJ] widget refresh failed:", error instanceof Error ? error.message : error);
  } finally {
    if (timer) clearTimeout(timer);
  }
}

/* ------------------------------------------------------------ المسارات */

type Answer = { status: number; body?: object };
const answer = (res: Response, a: Answer) => (a.body ? res.status(a.status).json(a.body) : res.status(a.status).end());

const windows = new Map<string, { count: number; until: number }>();
function limited(key: string, max: number, nowMs = Date.now()): boolean {
  if (windows.size > 5000) windows.clear();
  const entry = windows.get(key);
  if (!entry || entry.until < nowMs) { windows.set(key, { count: 1, until: nowMs + 60_000 }); return false; }
  return ++entry.count > max;
}

const run = (res: Response, work: () => Promise<Answer>) => {
  res.setHeader("Cache-Control", "no-store");
  void work().then(a => answer(res, a)).catch(error => {
    console.warn("[NAHJ] widget request failed:", error instanceof Error ? error.message : "unknown");
    res.status(503).end();
  });
};

/** القراءة والسحب بمفتاح الودجت وحده، قبل بوابة الجلسة. */
export function registerWidgetKeyRoutes(router: Router): Router {
  router.post("/snapshot", (req: Request, res: Response) => {
    const key = glanceBearer(req.headers.authorization);
    if (!key) return void res.status(401).end();
    run(res, async () => {
      const id = glanceSha(key);
      /* مفتاحٌ مجهول: حدٌّ صغير لكل عنوان، ولا كتابة. */
      if (!(await widgetKeyStore.get(id))) return { status: limited(`unknown:${req.ip}`, 10) ? 429 : 401 };
      if (limited(`key:${id}`, 30)) return { status: 429 };
      return widgetGlance.snapshot(key, { known: req.body?.known, push: req.body?.push, fcm: req.body?.fcm });
    });
  });
  router.post("/revoke", (req: Request, res: Response) => {
    const key = glanceBearer(req.headers.authorization);
    run(res, async () => {
      if (limited(`revoke:${req.ip}`, 30)) return { status: 429 };
      if (key && await widgetKeyStore.get(glanceSha(key))) return widgetGlance.revoke(key);
      return { status: 200, body: { ok: true } };
    });
  });
  return router;
}

/** إصدار المفتاح: جلسةٌ حقيقية برمز CSRF (بعد requireAuth). لا صندوق عرض ولا مسوّق. */
export function widgetEnroll(req: AuthenticatedRequest, res: Response): void {
  run(res, async () => {
    const session = resolveSession(req);
    if (DemoSandbox.isDemoRequest() || !req.account || !session || !READERS.has(req.account.role)) return { status: 403 };
    const row = accountRow(req.account.id);
    if (!row) return { status: 403 };
    return widgetGlance.enroll({
      key: req.body?.key, owner: req.account.id, language: req.body?.language, deviceId: req.body?.deviceId, device: req.body?.device,
      scope: JSON.stringify({ r: row.role, p: sha(row.password_hash).slice(0, 16), s: sha(session.token), at: Date.now() }),
    });
  });
}

