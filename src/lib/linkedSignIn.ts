/**
 * «حسابٌ واحد» — الدخول بحساب أبل أو قوقل المربوط بحساب نهج.
 *
 * أسماء المزوّدَين ونتائج الربط والدخول ورسائلها، يقرؤها الخادم (server/identityLinks.ts)
 * والواجهة (src/components/LinkedSignIn.tsx) معاً، فلا تختلف رسالةٌ عن سببها. النتيجة كلمةٌ
 * قصيرة لا تحمل شيئاً عن الحساب.
 *
 * القاعدة: الحساب يُنشئه المشرف (أو تُنشئه شاشة التهيئة الأولى) كما هو اليوم. حساب أبل أو
 * قوقل لا يُنشئ حساباً أبداً: يُربط بحسابٍ قائم بيد صاحبه وهو داخل، ثم يصير باباً آخر إلى
 * الحساب نفسه بدوره وصلاحياته كما هي.
 */
export type IdentityProvider = "google" | "apple";
export const IDENTITY_PROVIDERS: IdentityProvider[] = ["apple", "google"];
export const PROVIDER_NAME: Record<IdentityProvider, { ar: string; en: string }> = {
  apple: { ar: "أبل", en: "Apple" },
  google: { ar: "قوقل", en: "Google" },
};
export const isIdentityProvider = (value: unknown): value is IdentityProvider => value === "google" || value === "apple";

export const IDENTITY_OUTCOMES = [
  "continue",
  "signed-in",
  "linked",
  "unlinked",
  "already-linked",
  "not-linked",
  "linked-elsewhere",
  "provider-taken",
  "inactive",
  "locked",
  "password-required",
  "password-wrong",
  "session-ended",
  "cancelled",
  "expired",
  "failed",
  "unavailable",
  "demo",
  "admin-excluded",
  "too-many",
] as const;
export type IdentityOutcome = (typeof IDENTITY_OUTCOMES)[number];
export const isIdentityOutcome = (value: unknown): value is IdentityOutcome =>
  (IDENTITY_OUTCOMES as readonly string[]).includes(value as string);

/** نتائج تُقرأ نجاحاً، وما عداها تنبيه. */
export const IDENTITY_SUCCESS: IdentityOutcome[] = ["signed-in", "linked", "unlinked", "already-linked"];

type Lang = "ar" | "en";

/** الرسالة التي يقرؤها صاحب الحساب. لا تقول إن كان حسابٌ آخر موجوداً ولا لمن هو. */
export function identityMessage(outcome: IdentityOutcome, provider?: IdentityProvider | null, lang: Lang = "ar"): string {
  const ar = lang === "ar";
  const name = provider ? PROVIDER_NAME[provider][lang] : ar ? "أبل أو قوقل" : "Apple or Google";
  switch (outcome) {
    case "continue":
      return ar ? "جارٍ إكمال الدخول…" : "Finishing sign-in…";
    case "signed-in":
      return ar ? `دخلتَ بحساب ${name}.` : `Signed in with ${name}.`;
    case "linked":
      return ar
        ? `رُبط حساب ${name} بحسابك، وصار بإمكانك الدخول به من شاشة الدخول.`
        : `Your ${name} account is linked. You can now sign in with it from the sign-in screen.`;
    case "unlinked":
      return ar ? `أُلغي ربط حساب ${name}، فلن يُدخَل به إلى حسابك بعد الآن.` : `${name} is unlinked and can no longer sign in to your account.`;
    case "already-linked":
      return ar ? `حساب ${name} هذا مربوطٌ بحسابك من قبل.` : `This ${name} account is already linked to yours.`;
    case "not-linked":
      return ar
        ? `حساب ${name} هذا غير مربوط بأي حساب في نهج. ادخل ببريدك وكلمة المرور، ثم اربطه من صفحة الحسابات.`
        : `This ${name} account is not linked to any NAHJ account. Sign in with your email and password, then link it from the Accounts page.`;
    case "linked-elsewhere":
      return ar
        ? `حساب ${name} هذا مربوطٌ بحسابٍ آخر في نهج، ولا يُربط بحسابين. ألغِ ربطه من ذلك الحساب أولاً.`
        : `This ${name} account is linked to another NAHJ account and cannot be linked twice. Unlink it there first.`;
    case "provider-taken":
      return ar
        ? `في حسابك حسابُ ${name} آخرُ مربوطٌ من قبل. ألغِ ربطه أولاً لتربط غيره.`
        : `Another ${name} account is already linked to yours. Unlink it first.`;
    case "inactive":
      return ar ? "هذا الحساب موقوف. راجع مشرف النظام." : "This account is suspended. Contact your administrator.";
    case "locked":
      return ar
        ? "الحساب مقفل مؤقتاً بعد محاولات فاشلة متتالية. حاول لاحقاً."
        : "The account is temporarily locked after repeated failed attempts. Try again later.";
    case "password-required":
      return ar ? `أكّد كلمة المرور لتربط حساب ${name}.` : `Confirm your password to link ${name}.`;
    case "password-wrong":
      return ar ? "كلمة المرور غير صحيحة." : "The password is incorrect.";
    case "session-ended":
      return ar ? "انتهت جلستك قبل إتمام الربط. ادخل من جديد ثم أعد الربط." : "Your session ended before linking finished. Sign in again and retry.";
    case "cancelled":
      return ar ? `أُلغي الدخول إلى ${name} قبل إتمامه، ولم يتغيّر شيء.` : `${name} sign-in was cancelled. Nothing changed.`;
    case "expired":
      return ar ? "انتهت مهلة الطلب. أعد المحاولة." : "The request expired. Try again.";
    case "unavailable":
      return ar ? `الدخول بحساب ${name} غير متاح هنا الآن.` : `${name} sign-in is not available here right now.`;
    case "demo":
      return ar ? "ربط حساب أبل أو قوقل غير متاح في البيئة التجريبية." : "Linking Apple or Google is not available in the demo.";
    case "admin-excluded":
      return ar
        ? "حسابا المالك والمشرف يدخلان بكلمة المرور وحدها، ولا يُربطان بحساب أبل أو قوقل."
        : "Owner and admin accounts sign in with their password only and cannot be linked to Apple or Google.";
    case "too-many":
      return ar ? "محاولات كثيرة جداً. حاول بعد دقيقة." : "Too many attempts. Try again in a minute.";
    case "failed":
    default:
      return ar
        ? `تعذّر التحقق من حسابك لدى ${name}. أعد المحاولة، أو ادخل بكلمة المرور.`
        : `Could not verify your ${name} account. Try again, or sign in with your password.`;
  }
}

/** الرموز العابرة (state وnonce وbind والتذكرة وتحدّي PKCE): 43 حرفاً base64url. */
export const IDENTITY_TOKEN_PATTERN = /^[A-Za-z0-9_-]{43}$/;
export const IDENTITY_VERIFIER_PATTERN = /^[A-Za-z0-9._~-]{43,128}$/;

/** مفاتيح sessionStorage التي تنقل الربط بين الصفحة وصفحة الرجوع في التبويب نفسه. */
export const IDENTITY_BIND_STORAGE_KEY = "nahj_idp_bind";
export const IDENTITY_TICKET_STORAGE_KEY = "nahj_idp_ticket";

/** الصفحة التي يعود إليها المتصفح بعد المزوّد (الجذر صفحة تعريفية؛ التطبيق في /app). */
export const IDENTITY_APP_PATH = "/app";
/** المسار الذي تنتهي عليه ورقة التطبيق (ASWebAuthenticationSession ‎.https‎، iOS 17.4+). */
export const IDENTITY_APP_DONE_PATH = "/app-handoff/done";
