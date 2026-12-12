/*
 * لحظات بطاقة «نهج» الحيّة (المرحلة 9، القسم 6.9) — منطقٌ خالص بلا شبكة ولا قاعدة بيانات، فيجري في الاختبار.
 *
 * بطاقةٌ واحدة للشخص: اللحظات كلها مرشّحون، ويظهر الأعلى أولويةً (ميثاق الهدوء، LivePriorityEngine) والباقي رقمٌ صغير «و2 غيرها».
 * على القفل أعدادٌ وكلماتٌ من قائمةٍ مغلقة وحدها: لا اسم ولا عنوان ولا سبب ولا مبلغ ولا نصّ حالة.
 * ما يطابق التطبيق: ترتيب الأولوية وحكم الصوت (server/liveMoments.test.ts يكتب الملف الذي يقرؤه Swift: nahj-live-moments-contract.json).
 *
 * لا بطاقة تُبنى على بيانات بذرة: كل لحظةٍ لا تُعدّ قبل أن تُعِدّ المؤسسةُ نفسها (organizationConfigured)،
 * وكل وقتٍ يلزم أن يُقرأ ISO حقيقياً.
 */
import { createHash } from "node:crypto";
import { APPLE_EPOCH, canDecide, isLiveApproval, liveKind, liveRiskRank, selfBarred, type LiveApproval, type LiveKind } from "./liveApprovals.ts";

export type MomentKind = "emergency" | "approvals" | "escalated" | "connector" | "training" | "request" | "teaching";
/** الحالة النهائية (تبقى دقائق ثم تزول) أو الانتظار. */
export type MomentStage = "waiting" | "resumed" | "approved" | "rejected";

export const MOMENT_KINDS: readonly MomentKind[] = ["emergency", "approvals", "escalated", "connector", "training", "request", "teaching"];

/** ثلاثة أصناف كما في LivePriorityClass: 0 ما ينتهي أقرب، 1 ما يحتاج منك، 2 ما تتابعه فقط. وrank الترتيب داخل الصنف. */
export const MOMENT_ORDER: Record<MomentKind, { cls: 0 | 1 | 2; rank: number }> = {
  emergency: { cls: 1, rank: 0 },
  approvals: { cls: 1, rank: 1 },
  escalated: { cls: 1, rank: 2 },
  connector: { cls: 1, rank: 3 },
  training: { cls: 2, rank: 0 },
  request: { cls: 2, rank: 1 },
  teaching: { cls: 2, rank: 2 },
};

/** اللحظات الحاسمة: وحدها قد تحمل صوتاً (عند البدء عن بُعد) وأولوية 10. */
export const DECISIVE: ReadonlySet<MomentKind> = new Set<MomentKind>(["emergency", "approvals", "request"]);

/** كم تبقى الحالة النهائية على القفل (الحدّ الأعلى في الميثاق 30 دقيقة). */
export const FINAL_LINGER_MS = 5 * 60 * 1000;
export const RESULT_LINGER_MS = 10 * 60 * 1000;
/** جلسة تعليم تُسجَّل: بعد هذه المدة تُعدّ متروكة ولا بطاقة لها. */
export const TEACH_MAX_MS = 3 * 3600 * 1000;
/** عتبة الترقية كما في SkillEngine.promoteSkillAutonomy: موثوقية 85٪ للمستوى 5 فما فوق. */
export const PROMOTE_MIN_RELIABILITY = 85;

export interface MomentApproval extends LiveApproval { decidedAtIso?: string }
export interface WorldSkill { status: string; autonomyLevel: number; reliabilityScore: number; killSwitchActive: boolean }
export interface WorldSession { id: string; ownerId?: string; status: string; events: number }
export interface LiveWorld {
  /** أعدّت المؤسسة نفسها؟ قبل ذلك كل ما في المخزن بذرة. */
  configured: boolean;
  approvals: MomentApproval[];
  pause: { active: boolean; at?: string; resumedAt?: string; skills: number } | null;
  escalated: number;
  skills: WorldSkill[];
  /** موصلاتٌ حيّة متعثرة (لا المحاكاة): اليوم موصل فايربيس وحده. */
  connectorsStuck: number;
  sessions: WorldSession[];
}

export interface Moment {
  kind: MomentKind;
  /** مفتاح الحدث: يتغيّر بحدثٍ جديد، فمن أخفى حدثاً لا يعود له، وحدثٌ جديد يظهر. لا يُعرض. */
  eventKey: string;
  cls: 0 | 1 | 2;
  rank: number;
  stage: MomentStage;
  n: number;
  /** ثواني 2001 (كما يرمّزها Swift). */
  since?: number;
  risk?: number;
  approvalKind?: LiveKind;
  top?: string;
  /** متى حدثت الحالة النهائية (مللي ثانية) — للبقاء ثم الزوال. */
  finalAt?: number;
}

const iso = (value: unknown): number | null => {
  const text = String(value ?? "");
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(text)) return null;
  const t = Date.parse(text);
  return Number.isFinite(t) ? t : null;
};
const apple = (ms: number) => ms / 1000 - APPLE_EPOCH;
/** مفتاح «طلبي»: المعرّفات مرتّبة؛ وإن طال (ثلاثة طلبات فأكثر) صار بصمةً قصيرة، فيبقى ضمن حدّ `follows` (120) ويُحترم الإخفاء. */
export const requestKey = (ids: string[]): string => {
  const joined = [...ids].sort().join("+");
  return joined.length <= 90 ? `request:${joined}` : `request:h${createHash("sha1").update(joined).digest("hex").slice(0, 16)}`;
};
const safeId = (id: unknown) => String(id ?? "").replace(/[^A-Za-z0-9_.-]/g, "_").slice(0, 40);

const order = (kind: MomentKind) => MOMENT_ORDER[kind];

/** ما ينتظر هذا الحساب، كلٌّ في لحظته. قائمةٌ غير مرتبة. */
export function momentsFor(world: LiveWorld, accountId: string, role: string, nowMs: number): Moment[] {
  const out: Moment[] = [];
  if (!world.configured) return out;
  const deciders = role === "admin" || role === "owner" || role === "manager";
  const add = (kind: MomentKind, m: Omit<Moment, "kind" | "cls" | "rank" | "stage"> & { stage?: MomentStage }) =>
    out.push({ kind, cls: order(kind).cls, rank: order(kind).rank, stage: m.stage ?? "waiting", ...m });

  if (deciders) {
    /* طلبات الاعتماد: ما يحسمه هذا الحساب، كما كانت. */
    const waiting = world.approvals.filter(a => isLiveApproval(a) && canDecide(role, a.requiredRole) && !selfBarred(a, accountId, role));
    if (waiting.length) {
      const at = (a: LiveApproval) => Date.parse(String(a.requestedAt));
      const times = waiting.map(at).filter(t => t <= nowMs);
      const top = [...waiting].sort((x, y) => liveRiskRank(y.riskLevel) - liveRiskRank(x.riskLevel) || at(x) - at(y))[0];
      add("approvals", {
        n: waiting.length, risk: liveRiskRank(top.riskLevel), approvalKind: liveKind(top.actionName, top.reasonCode), top: top.id,
        since: times.length ? apple(Math.min(...times)) : undefined,
        eventKey: `approvals:${Math.max(...waiting.map(at))}`,
      });
    }
    /* الإيقاف الطارئ: فعّال، أو استُؤنف قبل دقائق (لحظة «رجع يعمل»). */
    const pause = world.pause;
    const pausedAt = iso(pause?.at);
    if (pause?.active && pausedAt !== null) {
      add("emergency", { n: pause.skills, since: apple(Math.min(pausedAt, nowMs)), eventKey: `emergency:${pausedAt}` });
    } else if (pause && !pause.active && pausedAt !== null) {
      const resumed = iso(pause.resumedAt);
      if (resumed !== null && resumed <= nowMs + 5 * 60_000 && nowMs - resumed < FINAL_LINGER_MS) {
        add("emergency", { n: pause.skills, stage: "resumed", finalAt: Math.min(resumed, nowMs), eventKey: `emergency:${pausedAt}:resumed` });
      }
    }
    if (world.escalated > 0) add("escalated", { n: world.escalated, eventKey: `escalated:${world.escalated}` });
    if (world.connectorsStuck > 0) add("connector", { n: world.connectorsStuck, eventKey: `connector:${world.connectorsStuck}` });
    const ready = world.skills.filter(s => (s.status === "practicing" || s.status === "shadow") && s.autonomyLevel < 5
      && s.reliabilityScore >= PROMOTE_MIN_RELIABILITY && !s.killSwitchActive).length;
    if (ready > 0) add("training", { n: ready, eventKey: `training:${ready}` });
  }

  if (role === "admin" || role === "owner" || role === "manager" || role === "operator") {
    /* طلبي: ما رفعتُه ولا أحسمه أنا (يعني ينتظر غيري)، أو قرارٌ وصلني قبل دقائق. */
    const mine = world.approvals.filter(a => a.requestedBy === accountId && a.requestedBy);
    const pending = mine.filter(a => isLiveApproval(a) && !(canDecide(role, a.requiredRole) && !selfBarred(a, accountId, role)));
    if (pending.length) {
      const times = pending.map(a => Date.parse(String(a.requestedAt))).filter(t => t <= nowMs);
      add("request", {
        n: pending.length, since: times.length ? apple(Math.min(...times)) : undefined,
        eventKey: requestKey(pending.map(a => safeId(a.id))),
      });
    } else {
      const decided = mine
        .filter(a => (a.status === "approved" || a.status === "rejected") && a.payload?.channel !== "simulator")
        .map(a => ({ a, at: iso(a.decidedAtIso) }))
        .filter((x): x is { a: MomentApproval; at: number } => x.at !== null && x.at <= nowMs + 5 * 60_000 && nowMs - x.at < RESULT_LINGER_MS)
        .sort((x, y) => y.at - x.at)[0];
      if (decided) add("request", { n: 1, stage: decided.a.status as MomentStage, finalAt: Math.min(decided.at, nowMs), eventKey: `request:${safeId(decided.a.id)}:${decided.a.status}` });
    }
    /* جلسة تعليمٍ تُسجَّل الآن (صاحبها هو). الوقت من معرّف الجلسة sess_<ms>_…؛ ما لا يُقرأ وقته لا بطاقة له. */
    const session = world.sessions.find(s => s.ownerId === accountId && s.status === "recording" && (() => {
      const t = Number(/^sess_(\d{12,14})_/.exec(s.id)?.[1]);
      return Number.isFinite(t) && t <= nowMs + 5 * 60_000 && nowMs - t < TEACH_MAX_MS;
    })());
    if (session) {
      const startedAt = Number(/^sess_(\d{12,14})_/.exec(session.id)?.[1]);
      /* عدّادٌ يعدّه النظام نفسه من بداية الجلسة، لا عددُ خطواتٍ يتجمّد بين دفعتين. */
      add("teaching", { n: 0, since: apple(Math.min(startedAt, nowMs)), eventKey: `teaching:${safeId(session.id)}` });
    }
  }
  return out;
}

export interface Pick { primary: Moment | null; others: Moment[] }

/** الأولوية: الصنف ثم الترتيب المكتوب ثم المفتاح. مطلقٌ (لا يتأثر بترتيب المدخل). `handled` ما أخفاه الشخص على جهازه. */
export function pickMoment(moments: Moment[], handled: ReadonlySet<string> = new Set(), off: ReadonlySet<string> = new Set()): Pick {
  const best = new Map<string, Moment>();
  for (const m of moments) {
    if (handled.has(m.eventKey) || (off.has(m.kind) && m.kind !== "emergency")) continue;
    const have = best.get(m.kind);
    if (!have || before(m, have)) best.set(m.kind, m);
  }
  const ordered = [...best.values()].sort((a, b) => (before(a, b) ? -1 : before(b, a) ? 1 : 0));
  return { primary: ordered[0] ?? null, others: ordered.slice(1) };
}
function before(a: Moment, b: Moment): boolean {
  if (a.cls !== b.cls) return a.cls < b.cls;
  if (a.rank !== b.rank) return a.rank < b.rank;
  if (a.kind !== b.kind) return a.kind < b.kind;
  return a.eventKey < b.eventKey;
}

/** الحالة النهائية؟ تُرسَل بحدث «end» ومعها وقت زوالٍ، ولا تُبدأ بها بطاقةٌ جديدة. */
export const isFinalMoment = (m: Moment) => m.stage !== "waiting";

/* ------------------------------------------------------------ الصوت (ميثاق الهدوء 3 و9): يطابق LiveAlertPolicy.verdict */

export interface CalmSettings { tz: number; quiet: string; mute: string[] }

/** أنواعٌ يستطيع الشخص إطفاء بطاقاتها (بسؤال «إيقاف؟» أو من شاشة البطاقات). الإيقاف الطارئ لا يُطفأ أبداً: يُكتم صوته فقط. */
export const OFFABLE: readonly MomentKind[] = ["approvals", "escalated", "connector", "training", "request", "teaching"];

/** «بدء-نهاية» دقائق منذ منتصف الليل بتوقيت الهاتف، أو null. قد تلتفّ على منتصف الليل. */
export function parseQuiet(text: string | undefined): { start: number; end: number } | null {
  const hit = /^(\d{1,4})-(\d{1,4})$/.exec(String(text || ""));
  if (!hit) return null;
  const norm = (m: number) => ((m % 1440) + 1440) % 1440;
  const start = norm(Number(hit[1])), end = norm(Number(hit[2]));
  return start === end ? null : { start, end };
}

export type SoundVerdict = "alert" | "notDecisive" | "kindMuted" | "quietHours";

export function soundVerdict(kind: MomentKind, calm: CalmSettings, nowMs: number): SoundVerdict {
  if (!DECISIVE.has(kind)) return "notDecisive";
  if (calm.mute.includes(kind)) return "kindMuted";
  const quiet = parseQuiet(calm.quiet);
  if (quiet) {
    const local = new Date(nowMs + calm.tz * 1000);
    const m = local.getUTCHours() * 60 + local.getUTCMinutes();
    const inside = quiet.start < quiet.end ? (m >= quiet.start && m < quiet.end) : (m >= quiet.start || m < quiet.end);
    if (inside) return "quietHours";
  }
  return "alert";
}

/** ما يقبله الخادم من تسجيل الجهاز (كله اختياري، وما لا يُفهم يُهمل): لا نصٌّ حرٌّ يُخزَّن. */
export function readCalm(body: Record<string, unknown> | undefined): { cap: 1 | 2; handled: string; off: string; calm: CalmSettings } {
  const b = body || {};
  const tz = Number(b.tz);
  const quiet = String(b.quiet ?? "");
  const mute = String(b.mute ?? "").split(",").map(s => s.trim()).filter((s): s is MomentKind => (MOMENT_KINDS as readonly string[]).includes(s));
  const handled = String(b.follows ?? "").split(",").map(s => s.trim()).filter(s => /^[a-z]+:[A-Za-z0-9_.+:-]{1,120}$/.test(s)).slice(0, 8);
  const off = [...new Set(String(b.off ?? "").split(",").map(s => s.trim()).filter((s): s is MomentKind => (OFFABLE as readonly string[]).includes(s)))].sort();
  return {
    cap: String(b.cap) === "2" ? 2 : 1,
    handled: handled.join(","),
    off: off.join(","),
    calm: { tz: Number.isFinite(tz) && Math.abs(tz) <= 14 * 3600 ? Math.trunc(tz) : 0, quiet: parseQuiet(quiet) ? quiet : "", mute: [...new Set(mute)] },
  };
}
