/**
 * جسر بيانات الصفحة إلى الشاشات الأصلية (apple/ios/App/App/Screens).
 *
 * الصفحة هي التي تحمل الجلسة (كوكي HttpOnly) ورمز CSRF المزدوج، فلا يملك التطبيق الأصلي شيئًا منهما:
 * يقرأ لقطة صغيرة للقراءة (`window.__nativeData` + الحدث `native-data`)، وأي طلب أصلي إلى الخادم
 * يُنفَّذ كـ fetch داخل الصفحة نفسها، فتصله الترويسات التي تضيفها الصفحة (`window.__nativeAuth`: رمز CSRF
 * ولغة الواجهة `X-NAHJ-Lang`) دون أن تخرج قيمتها إلى Swift. في المتصفح لا يقرأ شيئًا من هذا أحد.
 *
 * لا أسعار ولا باقات هنا: تسعير المالك محجوب على iOS (APPLE_PLANS_NOTICE) والشاشات الأصلية لا تعرضه.
 */
export type NativeData = {
  v: 1;
  /** مفتاح الكاش الأصلي: معرّف الحساب، أو «demo:<قطاع>» داخل البيئة التجريبية؛ null = زائر. */
  account: string | null;
  authenticated: boolean;
  /** دور الحساب كما يعرفه الخادم (للعرض فقط؛ الخادم هو الفيصل). */
  role: string | null;
  locale: "ar" | "en";
  /** طلب اعتماد فتحته الصفحة (لمسة تنبيه، جرس، لوحة الأوامر): تعرضه الشاشة الأصلية وتُغلقه في الصفحة. */
  approval: string | null;
  demo: boolean;
};

export function buildNativeData(input: {
  accountId?: string | null;
  role?: string | null;
  authenticated: boolean;
  locale: string;
  approval?: string | null;
  demo?: boolean;
  demoSector?: string | null;
}): NativeData {
  const key = input.accountId ? String(input.accountId) : input.demo ? `demo:${input.demoSector || "default"}` : null;
  const authed = input.authenticated && !!key;
  return {
    v: 1,
    account: authed ? key : null,
    authenticated: authed,
    role: authed && input.role ? String(input.role).slice(0, 32) : null,
    locale: input.locale === "en" ? "en" : "ar",
    approval: authed && input.approval ? String(input.approval).slice(0, 120) : null,
    demo: authed && !!input.demo,
  };
}

export function publishNativeData(data: NativeData) {
  if (typeof window === "undefined") return;
  (window as any).__nativeData = data;
  try {
    window.dispatchEvent(new Event("native-data"));
  } catch {
    /* */
  }
}

/** الخروج: لا يبقى شيء من صاحب الحساب في الصفحة ولا عند الغلاف. */
export function clearNativeData(locale = "ar") {
  publishNativeData(buildNativeData({ authenticated: false, locale }));
}

/**
 * ترويسات الصفحة لطلب أصلي. تُستدعى داخل الصفحة وتُطبَّق على fetch هناك؛ لا تُرجَع إلى Swift.
 * (رمز CSRF من الكوكي المقروء، ولغة الواجهة.)
 */
export function registerNativeAuth(getHeaders: () => Record<string, string>) {
  if (typeof window === "undefined") return;
  (window as any).__nativeAuth = { headers: () => ({ ...getHeaders() }) };
}

/** مجموعة مغلقة من الأفعال التي تتيحها الصفحة للشاشات الأصلية (لا شيء غيرها يُستدعى). */
export type NativeDataActions = { closeApproval: () => void; refresh: () => void; /** The web-first app opens an approval in the page's own dialog (Siri, Spotlight, a notification). */ openApproval?: (id: string) => void };
export function registerNativeActions(actions: NativeDataActions) {
  if (typeof window === "undefined") return;
  (window as any).__nativeDataActions = actions;
}

/** ما تُرسله الصفحة مع كل طلب أصلي: رمز CSRF ولغة الواجهة. */
export function nativeRequestHeaders(csrf: string, lang: string): Record<string, string> {
  const out: Record<string, string> = { "X-NAHJ-Lang": lang === "en" ? "en" : "ar" };
  if (csrf) out["X-CSRF-Token"] = csrf;
  return out;
}
