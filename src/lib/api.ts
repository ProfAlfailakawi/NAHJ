import { currencyLabel } from "./labels";
import { isPlatformUpdating, isServerSwapDrop, showUpdatingNotice, updatingMessage } from "./updatingNotice";
export class ApiError extends Error {
  status: number;
  payload: unknown;
  constructor(message: string, status: number, payload: unknown) {
    super(message);
    this.name = "ApiError";
    this.status = status;
    this.payload = payload;
  }
}

/** رمز CSRF يضعه الخادم في كوكي مقروء عمداً ليُعاد في ترويسة كل طلب مُعدِّل. */
export function csrfToken(): string {
  const match = document.cookie.split(";").map(part => part.trim().split("=")).find(([key]) => key === "nahj_csrf");
  return match ? decodeURIComponent(match.slice(1).join("=")) : "";
}

/**
 * يُبقي رمز CSRF في كوكي مقروءة من الصفحة حتى حين يحذف الوسيط (Firebase Hosting) ترويسة Set-Cookie
 * للكوكيات عدا `__session`. الرمز يصل في جسم ردّ الدخول؛ والكوكي التي يضعها الخادم تبقى المرجع
 * (تُستبدل فقط إن اختلفت عن الرمز المُصدَر الآن؛ المُصدَر هو الصالح)، والخادم يقارن الترويسة بما خزّنه مع الجلسة كما كان، فلا يتغيّر فحص CSRF.
 */
export function adoptCsrfToken(token: unknown, expiresAt?: unknown): void {
  if (typeof token !== "string" || !token || typeof document === "undefined") return;
  if (csrfToken() === token) return;
  const until = typeof expiresAt === "string" ? Date.parse(expiresAt) : NaN;
  const maxAge = Number.isFinite(until) ? Math.max(1, Math.floor((until - Date.now()) / 1000)) : 8 * 60 * 60;
  const secure = typeof location !== "undefined" && location.protocol === "https:" ? "; Secure" : "";
  document.cookie = `nahj_csrf=${encodeURIComponent(token)}; Path=/; SameSite=Strict; Max-Age=${maxAge}${secure}`;
}

/** الخروج: لا يبقى رمز جلسةٍ انتهت. */
export function forgetCsrfToken(): void {
  if (typeof document === "undefined") return;
  const secure = typeof location !== "undefined" && location.protocol === "https:" ? "; Secure" : "";
  document.cookie = `nahj_csrf=; Path=/; SameSite=Strict; Max-Age=0${secure}`;
}

/* لغة الواجهة الحالية — تُرسَل مع كل طلب ليولّد صندوق العرض نصوص تاريخه بها. */
let uiLang: "ar" | "en" = "ar";
export const setApiLang = (lang: "ar" | "en") => { uiLang = lang; };

export async function api<T>(path: string, init?: RequestInit): Promise<T> {
  const method = (init?.method || "GET").toUpperCase();
  let response: Response;
  try {
    response = await fetch(`/api${path}`, {
      ...init,
      credentials: "same-origin",
      headers: {
        "Content-Type": "application/json",
        "X-NAHJ-Lang": uiLang,
        ...(["GET", "HEAD"].includes(method) ? {} : { "X-CSRF-Token": csrfToken() }),
        ...(init?.headers || {}),
      },
    });
  } catch (error) {
    /* الاتصال انقطع والجهاز متّصل: الخادم يتبدّل أثناء النشر. الخطأ نفسه يُرفع كما كان. */
    if (isServerSwapDrop(error)) showUpdatingNotice();
    throw error;
  }

  /* خادمنا يجيب /api بـJSON دائماً؛ 5xx بغيره هو الوكيل أمامه أثناء النشر — شريطٌ هادئ لا خطأ غامض. */
  if (isPlatformUpdating(response.status, response.headers.get("content-type"))) {
    showUpdatingNotice();
    throw new ApiError(updatingMessage(!["GET", "HEAD"].includes(method)), response.status, { code: "UPDATING" });
  }

  let payload: unknown = null;
  try {
    payload = await response.json();
  } catch {
    payload = null;
  }
  if (response.ok && ["/auth/login", "/auth/setup"].includes(path)) {
    const issued = payload as { csrfToken?: unknown; expiresAt?: unknown } | null;
    adoptCsrfToken(issued?.csrfToken, issued?.expiresAt);
  }

  if (!response.ok) {
    /*
     * جلسةٌ انتهت أثناء العمل: تُعلَن للتطبيق كله مرة واحدة. كانت الشاشات التي تستعمل
     * `api` مباشرة (الاشتراك، المالك، الحسابات…) تعرض خطأً عاماً والمستخدم يظنّ أن
     * الزرّ معطّل، بينما الحلّ الوحيد أن يدخل من جديد.
     */
    if (response.status === 401 && typeof window !== "undefined" && !["/auth/login", "/auth/setup", "/auth/status", "/auth/me"].includes(path)) {
      forgetCsrfToken();
      window.dispatchEvent(new Event("nahj:session-expired"));
    }
    /* رسالة الخادم العربية إن وُجدت (message أو error)، وإلا جملة عربية بدل نصٍّ تقني إنجليزي. */
    const body = payload && typeof payload === "object" ? (payload as { message?: unknown; error?: unknown }) : null;
    const arabicUi = typeof document === "undefined" || document.documentElement.lang !== "en";
    const fallback = arabicUi ? `تعذّر إتمام الطلب (${response.status}). حاول مجدداً.` : `API request failed (${response.status})`;
    const message = String(body?.message || body?.error || fallback);
    throw new ApiError(message, response.status, payload);
  }

  return payload as T;
}

/*
 * الارتداد الصامت مقبول لأخطاء عابرة، لكن 401 ليست خطأً عابراً: تعني أن الجلسة انتهت.
 * ابتلاعها كان سيُظهر بيانات بذرة للمستخدم وكأنها سجلّه، فنُعيد رميها ليتعامل معها
 * التطبيق بإعادة عرض شاشة الدخول.
 */
export class UnauthorizedError extends Error {
  constructor() { super("SESSION_EXPIRED"); this.name = "UnauthorizedError"; }
}

/**
 * رفضٌ لأن الاشتراك موقوف — لا خطأ عابر.
 *
 * كان `apiOrNull` يبتلع كل ما عدا 401/403 ويعيد `null`، والمسارات تقرأ `null`
 * على أنه «الخادم بعيد، طبّق محلياً». فكان الخادم يرفض الكتابة بـ402 ويرى
 * المستخدم إشعار نجاح والحالة تتغيّر أمامه — ثم تعود عند أول تحديث. وهو أسوأ
 * ما يمكن أن يفعله تجميدٌ: أن يبدو كأنه لم يقع.
 */
export class SubscriptionBlockedError extends Error {
  constructor(message: string) { super(message); this.name = "SubscriptionBlockedError"; }
}

export async function apiOrNull<T>(path: string, init?: RequestInit): Promise<T | null> {
  try {
    return await api<T>(path, init);
  } catch (error) {
    /*
     * 401 ورمز CSRF المنتهي وحدهما يعنيان «الجلسة انتهت».
     *
     * كان كل 403 يُعامل كذلك، فأي رفضِ صلاحيةٍ عادي (مسوّق يُطلب منه سطح تشغيلي،
     * أو مشاهِد يصل نقطةً للمشرف) كان يطرد صاحبه إلى شاشة الدخول وهو ما يزال
     * مسجَّلاً — فلا يستطيع المسوّق بلوغ لوحته أصلاً.
     */
    if (error instanceof ApiError) {
      const code = error.payload && typeof error.payload === "object" ? (error.payload as { code?: unknown }).code : undefined;
      if (error.status === 401 || (error.status === 403 && (code === "CSRF_INVALID" || code === "AUTH_REQUIRED"))) throw new UnauthorizedError();
      /* رفض صلاحية: القراءة تُبتلع (الشاشة تعرض ما تملكه)، أما الكتابة فتُرفع ليُقال سببها ولا يُدّعى نجاحها محلياً. */
      if (error.status === 403) {
        if (String(init?.method || "GET").toUpperCase() === "GET") return null;
        throw error;
      }
    }
    // 402 تعني «ادفع»، وهي رفضٌ نهائي لا تعذّرٌ مؤقت — تُرفع ولا تُبتلع.
    if (error instanceof ApiError && error.status === 402) throw new SubscriptionBlockedError(error.message);
    console.warn(`[NAHJ] API fallback for ${path}`, error);
    return null;
  }
}

/**
 * طلبٌ يُغيّر شيئاً ويجب ألّا يُدّعى نجاحه.
 *
 * `apiOrNull` يبتلع كل فشلٍ إلا الجلسة والاشتراك ويُعيد `null`، وبعض المسارات تقرأ
 * `null` على أنه «الخادم بعيد، طبّق محلياً» فتعرض نجاحاً لم يقع (استلام حالة، اعتماد
 * سؤال، اختبار موصل، رسالة محادثة ...). هذا يرفع كل فشلٍ بسببه الذي قاله الخادم.
 */
export async function apiStrict<T>(path: string, init?: RequestInit): Promise<T> {
  try {
    return await api<T>(path, init);
  } catch (error) {
    if (error instanceof ApiError) {
      const code = error.payload && typeof error.payload === "object" ? (error.payload as { code?: unknown }).code : undefined;
      if (error.status === 401 || (error.status === 403 && (code === "CSRF_INVALID" || code === "AUTH_REQUIRED"))) throw new UnauthorizedError();
      if (error.status === 402) throw new SubscriptionBlockedError(error.message);
    }
    throw error;
  }
}

export const authApi = {
  status: () => api<{ needsSetup: boolean }>("/auth/status"),
  setup: (name: string, email: string, password: string) =>
    api<{ account: { id: string; email: string; name: string; role: string }; csrfToken: string }>(
      "/auth/setup", { method: "POST", body: JSON.stringify({ name, email, password }) }
    ),
  me: () => api<{ account: { id: string; email: string; name: string; role: string } }>("/auth/me"),
  login: (email: string, password: string) =>
    api<{ account: { id: string; email: string; name: string; role: string }; csrfToken: string }>(
      "/auth/login", { method: "POST", body: JSON.stringify({ email, password }) }
    ),
  logout: async () => { await api<void>("/auth/logout", { method: "POST" }); forgetCsrfToken(); },
  changePassword: (currentPassword: string, newPassword: string) =>
    api<{ ok: boolean }>("/auth/change-password", { method: "POST", body: JSON.stringify({ currentPassword, newPassword }) }),
};

export interface DeletionRequestSummary {
  id: string; accountId: string; email: string; name: string; role: string; status: "PENDING" | "COMPLETED";
  reason: string | null; requestedAt: string; dueBy: string; processedAt: string | null; processedBy: string | null;
}

/** حذف الحساب (Guideline 5.1.1(v)): الطلب لكل حساب، والقائمة والتنفيذ للمشرف. */
export const deletionApi = {
  request: async (password: string, reason: string) => {
    const result = await api<{ ok: boolean; requestId: string; dueBy: string; signedOut: boolean }>(
      "/auth/account/deletion-request", { method: "POST", body: JSON.stringify({ password, reason, confirm: true }) });
    if (result?.signedOut) forgetCsrfToken();
    return result;
  },
  list: () => api<{ requests: DeletionRequestSummary[]; slaDays: number }>("/auth/deletion-requests"),
  complete: (id: string) =>
    api<{ request: DeletionRequestSummary }>(`/auth/deletion-requests/${encodeURIComponent(id)}/complete`, { method: "POST", body: "{}" }),
};

export interface AccountSummary {
  id: string; email: string; name: string; role: string; status: string;
  createdAt: string; lastLoginAt: string | null; lockedUntil: string | null; activeSessions: number;
}

/** إدارة الحسابات — المشرف وحده، ومحجوبة عن البيئة التجريبية. */
export const accountsApi = {
  list: () => api<{ accounts: AccountSummary[] }>("/auth/accounts"),
  create: (body: { name: string; email: string; password: string; role: string }) =>
    api<{ account: AccountSummary }>("/auth/accounts", { method: "POST", body: JSON.stringify(body) }),
  update: (id: string, body: { role?: string; status?: string }) =>
    api<{ account: AccountSummary }>(`/auth/accounts/${encodeURIComponent(id)}`, { method: "PATCH", body: JSON.stringify(body) }),
  setPassword: (id: string, newPassword: string) =>
    api<{ ok: boolean }>(`/auth/accounts/${encodeURIComponent(id)}/password`, { method: "POST", body: JSON.stringify({ newPassword }) }),
  revokeSessions: (id: string) =>
    api<{ revoked: number }>(`/auth/accounts/${encodeURIComponent(id)}/revoke-sessions`, { method: "POST", body: "{}" }),
};

/* ---------------------------------------------------------------- الترخيص */

export type BillingCycle = "monthly" | "quarterly" | "annual";
export type SubscriptionStatus =
  | "trialing" | "active" | "past_due" | "grace" | "suspended" | "canceled" | "expired";

export interface PlanLimits {
  seats: number | null; skills: number | null; workItemsPerMonth: number | null;
  connectors: number | null; mcpServers: number | null; aiCallsPerMonth: number | null;
  maxAutonomyLevel: number; auditRetentionDays: number | null;
}

export type PlanFeatureKey =
  | "teachMode" | "shadowEngine" | "processIntelligence" | "mcp" | "externalConnectors"
  | "apiAccess" | "sso" | "customPolicies" | "whiteLabel" | "onPremise"
  | "prioritySupport" | "dedicatedSuccessManager";

export type PlanFeatures = Partial<Record<PlanFeatureKey, boolean>>;

export interface Plan {
  id: string; code: string; nameAr: string; nameEn: string; taglineAr: string; taglineEn: string;
  currency: string; priceMonthly: number; priceQuarterly: number; priceAnnual: number;
  setupFee: number; extraSeatMonthly: number; limits: PlanLimits; features: PlanFeatures;
  isPublic: boolean; archived: boolean; sortOrder: number; createdAt: string; updatedAt: string;
}

export interface InvoiceLine { description: string; quantity: number; unitAmount: number; amount: number }

export interface Invoice {
  id: string; number: string; kind: string; planCode: string | null;
  periodStart: string | null; periodEnd: string | null; issuedAt: string; dueAt: string;
  currency: string; subtotal: number; discount: number; tax: number; total: number;
  amountPaid: number; status: string; lines: InvoiceLine[]; notes: string;
}

export interface Payment {
  id: string; invoiceId: string | null; amount: number; currency: string;
  method: string; reference: string; paidAt: string; recordedBy: string; note: string;
}

export interface Subscription {
  id: string; planCode: string; cycle: BillingCycle; startedAt: string;
  currentPeriodStart: string; currentPeriodEnd: string; trialEndsAt: string | null;
  autoRenew: boolean; cancelAtPeriodEnd: boolean; canceledAt: string | null;
  graceDays: number; discountBps: number; taxBps: number; seatsPurchased: number;
  currency: string; terminated: boolean; notes: string; updatedAt: string;
}

export interface SubscriptionState {
  status: SubscriptionStatus; writable: boolean; daysRemaining: number;
  graceDaysRemaining: number; isTrial: boolean; reason: string;
}

export interface UsageSnapshot {
  seats: number; skills: number; workItemsThisPeriod: number;
  connectors: number; mcpServers: number; aiCallsThisPeriod: number;
}

export interface BillingSnapshot {
  subscription: Subscription | null;
  plan: Plan | null;
  state: SubscriptionState;
  scheduledPlanChange: { planCode: string; cycle: BillingCycle } | null;
  usage: UsageSnapshot;
  limits: PlanLimits | null;
  features: PlanFeatures;
  outstanding: { amount: number; currency: string; invoiceCount: number };
  credit: number;
  invoices: Invoice[];
  payments: Payment[];
  currency: string;
  nextRenewalAt: string | null;
  nextRenewalAmount: number | null;
  lifetimePaid: number;
  formatted: { nextRenewalAmount: string | null; outstanding: string; lifetimePaid: string; credit: string };
  isDemo?: boolean;
  demoNote?: string;
  viewerRole?: string;
  isOwner?: boolean;
}

export interface BillingEvent {
  id: string; at: string; type: string; actor: string; summary: string; detail: Record<string, unknown>;
}

export interface RevenueSummary {
  currency: string; collectedLifetime: number; collectedThisYear: number; outstanding: number;
  invoicesIssued: number; invoicesOverdue: number; mrr: number; arr: number;
  formatted: Record<string, string>;
}

export interface OwnerOverview {
  snapshot: BillingSnapshot; revenue: RevenueSummary; plans: Plan[]; events: BillingEvent[];
  storage?: { durable: "yes" | "no" | "unknown"; mode: string; message: string };
}

const post = <T>(path: string, body: unknown) =>
  api<T>(path, { method: "POST", body: JSON.stringify(body ?? {}) });

export const billingApi = {
  subscription: () => api<BillingSnapshot>("/billing/subscription"),
  plans: () => api<{ plans: Plan[]; currency: string }>("/billing/plans"),
  request: (kind: string, message: string) => post<{ ok: boolean }>("/billing/request", { kind, message }),

  ownerOverview: () => api<OwnerOverview>("/billing/owner/overview"),
  savePlan: (plan: Record<string, unknown>) => post<{ plan: Plan }>("/billing/owner/plans", plan),
  archivePlan: (code: string) => post<{ plan: Plan }>(`/billing/owner/plans/${encodeURIComponent(code)}/archive`, {}),
  restorePlan: (code: string) => post<{ plan: Plan }>(`/billing/owner/plans/${encodeURIComponent(code)}/restore`, {}),

  startSubscription: (body: Record<string, unknown>) => post<{ subscription: Subscription }>("/billing/owner/subscription/start", body),
  amendSubscription: (body: Record<string, unknown>) =>
    api<{ subscription: Subscription }>("/billing/owner/subscription", { method: "PATCH", body: JSON.stringify(body) }),
  renew: (issueInvoice = true) => post<{ subscription: Subscription; invoice: Invoice | null }>("/billing/owner/subscription/renew", { issueInvoice }),
  extend: (body: { days?: number; months?: number; reason?: string }) => post<{ subscription: Subscription }>("/billing/owner/subscription/extend", body),
  changePlan: (body: Record<string, unknown>) => post<{ subscription: Subscription; invoice: Invoice | null }>("/billing/owner/subscription/change-plan", body),
  cancel: (atPeriodEnd: boolean, reason = "") => post<{ subscription: Subscription }>("/billing/owner/subscription/cancel", { atPeriodEnd, reason }),
  resume: () => post<{ subscription: Subscription }>("/billing/owner/subscription/resume", {}),
  terminate: (reason: string) => post<{ subscription: Subscription }>("/billing/owner/subscription/terminate", { confirm: "TERMINATE", reason }),

  issueInvoice: (body: Record<string, unknown>) => post<{ invoice: Invoice }>("/billing/owner/invoices", body),
  voidInvoice: (id: string) => post<{ invoice: Invoice }>(`/billing/owner/invoices/${encodeURIComponent(id)}/void`, {}),
  recordPayment: (body: Record<string, unknown>) => post<{ payment: Payment; invoice: Invoice | null }>("/billing/owner/payments", body),
};

/** المنازل العشرية لكل عملة — الدينار الكويتي ثلاث لا اثنتان. */
const MINOR_UNITS: Record<string, number> = {
  KWD: 3, BHD: 3, OMR: 3, JOD: 3, TND: 3,
  SAR: 2, AED: 2, QAR: 2, EGP: 2, USD: 2, EUR: 2, GBP: 2,
};

export const currencyExponent = (currency: string) => MINOR_UNITS[(currency || "KWD").toUpperCase()] ?? 2;

/** يعرض مبلغاً مخزَّناً بالوحدة الصغرى. لا حساب يجري على الناتج. */
export function money(amountMinor: number, currency = "KWD", ar?: boolean): string {
  const exponent = currencyExponent(currency);
  const sign = amountMinor < 0 ? "-" : "";
  const absolute = Math.abs(Math.round(amountMinor));
  const divisor = 10 ** exponent;
  const whole = Math.floor(absolute / divisor).toLocaleString("en-US");
  const fraction = String(absolute % divisor).padStart(exponent, "0");
  /* العملة بلغة الواجهة الحالية (تُضبط على <html lang>): «KWD» ← «د.ك» في الواجهة العربية فقط. */
  const arabicUi = ar ?? (typeof document !== "undefined" && document.documentElement.lang === "ar");
  /* بالعربية يُحذف الكسر الصفري: «395 د.ك» كما في صفحة الأسعار، و«12.500 د.ك» تبقى كما هي. */
  const showFraction = exponent > 0 && !(arabicUi && /^0+$/.test(fraction));
  return `${sign}${whole}${showFraction ? `.${fraction}` : ""} ${currencyLabel((currency || "KWD").toUpperCase(), arabicUi)}`;
}

/** يحوّل ما كتبه المالك بالوحدة الكبرى (12.500) إلى وحدة صغرى صحيحة (12500). */
export function toMinor(input: string | number, currency = "KWD"): number {
  const exponent = currencyExponent(currency);
  const value = Number(String(input).replace(/,/g, "").trim());
  if (!Number.isFinite(value) || value < 0) return 0;
  return Math.round(value * 10 ** exponent);
}

export const fromMinor = (amountMinor: number, currency = "KWD") =>
  (amountMinor / 10 ** currencyExponent(currency)).toFixed(currencyExponent(currency));

/* ------------------------------------------------------- حزم الأنشطة */

export interface SectorSummary {
  code: string; nameAr: string; nameEn: string; descriptionAr: string; logo: string;
  organizationName: string; skills: number; policies: number; connectors: number; isSeeded: boolean;
}

export interface SectorChannel { counterpart: string; welcome: string; samplePrompts: string[] }

export const sectorsApi = {
  list: () => api<{ sectors: SectorSummary[]; current: string; channel: SectorChannel }>("/sectors"),
  /** هادمة: تمحو المهارات والسياسات وحالات العمل. سجلّ التدقيق يبقى. */
  apply: (code: string) =>
    api<{ ok: boolean; sector: string; counts: { skills: number; policies: number; connectors: number } }>(
      "/sectors/apply", { method: "POST", body: JSON.stringify({ code, confirm: "REPLACE" }) },
    ),
};

/* --------------------------------------------------- المسوّقون والعمولات */

export type CommissionModel = "percent_of_contract" | "fixed_per_cycle" | "fixed_once";
export type ClientStatus = "prospect" | "active" | "past_due" | "churned";
export type CommissionStatus = "accrued" | "approved" | "paid" | "void";

export interface Partner {
  id: string; name: string; email: string; phone: string; accountId: string | null;
  status: "active" | "suspended"; model: CommissionModel; rateBps: number; fixedAmount: number;
  currency: string; durationMonths: number; notes?: string; createdAt: string; updatedAt: string;
}

export interface PartnerClient {
  id: string; name: string; sector: string; contactName: string; contactEmail: string; contactPhone: string;
  partnerId: string | null; planCode: string; cycle: BillingCycle; contractValue: number; currency: string;
  startedAt: string; endsAt: string; status: ClientStatus; deploymentUrl: string; notes: string;
  createdAt: string; updatedAt: string;
}

export interface Commission {
  id: string; partnerId: string; clientId: string; periodStart: string; periodEnd: string;
  baseAmount: number; model: CommissionModel; rateBps: number; amount: number; currency: string;
  status: CommissionStatus; paidAt: string | null; paymentReference: string; note: string; createdAt: string;
}

export interface CommissionTotals {
  accrued: number; paid: number; due: number; currency: string;
  formatted: { accrued: string; paid: string; due: string };
}

export interface PartnerPortal {
  partner: Partner;
  clients: Array<PartnerClient & { commissionToDate: number; commissionFormatted: string; daysToRenewal: number }>;
  commissions: Commission[];
  totals: CommissionTotals;
}

export interface PartnerOverview {
  partners: Array<Partner & { clientCount: number; totals: CommissionTotals }>;
  clients: PartnerClient[];
  commissions: Commission[];
  totals: CommissionTotals;
  contractedValue: number;
  contractedValueFormatted: string;
}

/* --------------------------------------------------------------- الدفع */

export interface GatewayState {
  provider: "manual" | "myfatoorah" | "tap";
  providerLabel: string;
  configured: boolean;
  environment: "test" | "live";
  missing: string[];
  note: string;
}

export interface PaymentIntentView {
  id: string;
  invoiceId: string;
  invoiceNumber?: string;
  provider: string;
  providerRef: string;
  amount: number;
  currency: string;
  formattedAmount?: string;
  status: "pending" | "paid" | "failed" | "canceled" | "mismatch";
  checkoutUrl: string;
  createdAt: string;
  settledAt: string | null;
  failureReason: string;
}

export const paymentsApi = {
  /** حالة البوابة — تقرّر الواجهةُ بها هل تعرض زرّ دفع أم تقول إن الدفع يدوي. */
  gateway: () => api<GatewayState>("/payments/gateway"),

  /*
   * لا يُرسل مبلغ: الخادم يشتقّه من المتبقّي على الفاتورة. وإرساله من المتصفح
   * يعني أن يدفع من يشاء ما يشاء وتُعدّ الفاتورة مسدّدة.
   */
  checkout: (invoiceId: string) =>
    post<{ intentId: string; url: string; formattedAmount: string; environment: string }>("/payments/checkout", { invoiceId }),

  intent: (id: string) =>
    api<{ id: string; status: string; formattedAmount: string; failureReason: string }>(`/payments/intents/${encodeURIComponent(id)}`),

  ownerIntents: () =>
    api<{ gateway: GatewayState & { webhookUrl: string; returnUrl: string }; needsAttention: PaymentIntentView[]; intents: PaymentIntentView[] }>(
      "/payments/owner/intents",
    ),
};

/* ------------------------------------------------- التصدير والنسخ */

export interface ExportSummary {
  counts: { skills: number; workItems: number; auditEvents: number; invoices: number; payments: number; outstanding: string };
  ledgers: Array<{ name: string; label: string }>;
  backup: null | {
    enabled: boolean; intervalHours: number; directory: string; retention: number;
    count: number; totalBytes: number; note: string;
    latest: null | { name: string; sizeBytes: number; createdAt: string };
  };
}

export interface NotifyState {
  status: {
    provider: string; configured: boolean; missing: string[]; from: string; note: string;
    counts: { pending: number; sent: number; failed: number; skipped: number };
  };
  recent: Array<{ id: string; kind: string; recipient: string; subject: string; status: string; attempts: number; lastError: string; createdAt: string; sentAt: string | null }>;
}

export const notifyApi = {
  state: () => api<NotifyState>("/notifications"),
  flush: () => post<{ sent: number; failed: number; skipped: number }>("/notifications/flush", {}),
};

export const archiveApi = {
  summary: () => api<ExportSummary>("/export/summary"),

  /*
   * التنزيل لا يمرّ بـ`api`: الجواب ملفٌّ لا JSON.
   *
   * ويُفتح في اللسان نفسه اعتماداً على `Content-Disposition` — فلا نافذةٌ
   * جديدة تحجبها المتصفحات ولا كائنٌ في الذاكرة لملفٍ قد يكون كبيراً.
   */
  download: (path: string) => { window.location.href = `/api${path}`; },

  backups: () => api<{ status: NonNullable<ExportSummary["backup"]>; files: Array<{ name: string; size: string; createdAt: string }> }>("/backup"),
  runBackup: () => post<{ ok: boolean; file: { name: string; size: string }; pruned: string[] }>("/backup/run", {}),
};

export const partnersApi = {
  /** لوحة صاحب الجلسة — معرّفه من حسابه لا من معامل يرسله. */
  me: () => api<PartnerPortal>("/partners/me"),

  overview: () => api<PartnerOverview>("/partners/owner/overview"),
  savePartner: (body: Record<string, unknown>) => post<{ partner: Partner }>("/partners/owner/partners", body),
  updatePartner: (id: string, body: Record<string, unknown>) =>
    api<{ partner: Partner }>(`/partners/owner/partners/${encodeURIComponent(id)}`, { method: "PATCH", body: JSON.stringify(body) }),
  deletePartner: (id: string) => api<{ ok: boolean }>(`/partners/owner/partners/${encodeURIComponent(id)}`, { method: "DELETE" }),

  saveClient: (body: Record<string, unknown>) => post<{ client: PartnerClient }>("/partners/owner/clients", body),
  updateClient: (id: string, body: Record<string, unknown>) =>
    api<{ client: PartnerClient }>(`/partners/owner/clients/${encodeURIComponent(id)}`, { method: "PATCH", body: JSON.stringify(body) }),
  deleteClient: (id: string) => api<{ ok: boolean }>(`/partners/owner/clients/${encodeURIComponent(id)}`, { method: "DELETE" }),

  preview: (partnerId: string, contractValue: number) =>
    post<{ firstCycle: number; laterCycle: number; model: CommissionModel; currency: string }>("/partners/owner/preview", { partnerId, contractValue }),
  payCommissions: (ids: string[], reference: string) =>
    post<{ paid: number; amount: number; currency: string }>("/partners/owner/commissions/pay", { ids, reference }),
  voidCommission: (id: string, note: string) =>
    post<{ commission: Commission }>(`/partners/owner/commissions/${encodeURIComponent(id)}/void`, { note }),
  accrue: () => post<{ created: number }>("/partners/owner/accrue", {}),
  partnerPortal: (id: string) => api<PartnerPortal>(`/partners/owner/partners/${encodeURIComponent(id)}/portal`),
};

export const COMMISSION_MODEL_AR: Record<CommissionModel, string> = {
  percent_of_contract: "نسبة من قيمة العقد",
  fixed_per_cycle: "مبلغ مقطوع لكل دورة",
  fixed_once: "مبلغ مقطوع مرة واحدة",
};

export const CLIENT_STATUS_AR: Record<ClientStatus, string> = {
  prospect: "محتملة", active: "نشطة", past_due: "متأخرة السداد", churned: "منتهية",
};

export const COMMISSION_STATUS_AR: Record<CommissionStatus, string> = {
  accrued: "مستحقّة", approved: "معتمدة", paid: "مدفوعة", void: "ملغاة",
};
