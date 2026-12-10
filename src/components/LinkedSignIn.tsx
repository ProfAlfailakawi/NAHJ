/*
 * «حسابٌ واحد»: الدخول بحساب أبل أو قوقل المربوط، وقسم ربطه في صفحة الحسابات.
 *
 * لا يُنشئ هذا حساباً أبداً: الحساب يُنشئه المشرف، ثم يربط صاحبه حساب أبل أو قوقل من صفحة
 * الحسابات وهو داخل، فيدخل به بعدها بلمسة. هوية غير مربوطة تُرفض برسالة «غير مربوط».
 * الخادم: server/identityLinks.ts. المظهر: قسم «حسابٌ واحد» في src/index.css ورموز --idp-* في DESIGN.md.
 */
import React, { useCallback, useEffect, useId, useRef, useState, type ReactElement } from "react";
import { KeyRound, Link2, Unlink } from "lucide-react";
import { IDENTITY_PROVIDERS, PROVIDER_NAME, identityMessage, type IdentityOutcome, type IdentityProvider } from "../lib/linkedSignIn";
import {
  confirmIdentityLink,
  currentIdentityEnv,
  fetchIdentityLinks,
  fetchIdentityProviders,
  forgetLinkedProvider,
  identitySurface,
  outcomeOf,
  parseIdentityReturn,
  readLinkedProviders,
  redeemIdentityTicket,
  rememberLinkedProvider,
  setLinkedProviders,
  signInButtonsFor,
  startIdentityFlow,
  stripIdentityReturn,
  takeStoredTicket,
  unlinkIdentity,
  type IdentitySurface,
} from "../lib/linkedSignInClient";

type Lang = "ar" | "en";

/** علامتا أبل وقوقل كما تشترطهما إرشاداتهما (لا تُلوَّنان بألوان نهج، ولا تمسّان شعار نهج). */
export function AppleMark() {
  return (
    <svg className="idp-mark idp-mark--apple" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M16.37 12.75c-.02-2.3 1.88-3.4 1.96-3.46-1.07-1.56-2.73-1.78-3.32-1.8-1.41-.14-2.76.83-3.48.83-.72 0-1.82-.81-3-.79-1.54.02-2.96.9-3.76 2.28-1.6 2.78-.41 6.9 1.15 9.16.77 1.1 1.68 2.34 2.87 2.3 1.15-.05 1.59-.74 2.98-.74 1.39 0 1.78.74 3 .72 1.24-.02 2.02-1.12 2.78-2.23.87-1.28 1.23-2.52 1.25-2.58-.03-.01-2.4-.92-2.43-3.69zM14.1 5.98c.63-.77 1.06-1.83.94-2.89-.91.04-2.02.61-2.67 1.37-.58.67-1.1 1.76-.96 2.8 1.02.08 2.06-.52 2.69-1.28z"
      />
    </svg>
  );
}

export function GoogleMark() {
  return (
    <svg className="idp-mark idp-mark--google" viewBox="0 0 48 48" aria-hidden="true" focusable="false">
      <path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z" />
      <path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z" />
      <path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z" />
      <path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z" />
    </svg>
  );
}

const MARK: Record<IdentityProvider, () => ReactElement> = { apple: AppleMark, google: GoogleMark };
type Switches = Record<IdentityProvider, boolean>;
const OFF: Switches = { apple: false, google: false };

function useSurface(): IdentitySurface {
  const [surface] = useState<IdentitySurface>(() => identitySurface(currentIdentityEnv()));
  return surface;
}

/* ── أزرار شاشة الدخول ── */
export function LinkedSignInButtons({
  lang,
  onSignedIn,
  onError,
  disabled,
}: {
  lang: Lang;
  onSignedIn: () => void | Promise<void>;
  onError: (message: string) => void;
  disabled?: boolean;
}) {
  const ar = lang === "ar";
  const surface = useSurface();
  const [switches, setSwitches] = useState<Switches>(OFF);
  const [busy, setBusy] = useState<IdentityProvider | null>(null);

  useEffect(() => {
    if (surface === "none") return;
    let alive = true;
    void fetchIdentityProviders().then((result) => {
      if (alive && result.ok) setSwitches({ apple: result.data?.apple === true, google: result.data?.google === true });
    });
    return () => { alive = false; };
  }, [surface]);

  const start = async (provider: IdentityProvider) => {
    if (busy) return;
    setBusy(provider);
    try {
      const result = await startIdentityFlow("signin", provider, { surface });
      if (result.kind === "navigating") return;
      if (result.kind === "outcome") {
        if (result.outcome !== "cancelled") onError(identityMessage(result.outcome, provider, lang));
        return;
      }
      const redeemed = await redeemIdentityTicket(result.ticket, result.verifier);
      if (redeemed.ok) {
        rememberLinkedProvider(provider);
        await onSignedIn();
      } else onError(identityMessage(outcomeOf(redeemed), provider, lang));
    } finally {
      setBusy(null);
    }
  };

  /* قرار المالك: الزرّ لا يظهر إلا لمزوّدٍ فعّله الخادم وعلى هذا الجهاز ربطٌ به (علامة localStorage). */
  const [linkedHere] = useState(() => readLinkedProviders());
  const visible = signInButtonsFor(switches, linkedHere);
  if (surface === "none" || !visible.length) return null;
  return (
    <div className="idp-signin" role="group" aria-label={ar ? "الدخول بحسابٍ مربوط" : "Sign in with a linked account"}>
      <span className="idp-or" aria-hidden="true">{ar ? "أو" : "or"}</span>
      <div className="idp-signin-row">
        {visible.map((provider) => {
          const Mark = MARK[provider];
          return (
            <button
              key={provider}
              type="button"
              className={`idp-button idp-button--${provider}`}
              disabled={disabled || !!busy}
              aria-busy={busy === provider}
              onClick={() => void start(provider)}
            >
              <Mark />
              <span>{ar ? `الدخول بحساب ${PROVIDER_NAME[provider].ar}` : `Sign in with ${PROVIDER_NAME[provider].en}`}</span>
            </button>
          );
        })}
      </div>
      <small className="idp-signin-hint">
        {ar ? "لمن ربط حسابه من صفحة الحسابات بعد الدخول بكلمة المرور." : "For accounts linked from the Accounts page after a password sign-in."}
      </small>
    </div>
  );
}

/* ── العودة من المزوّد (المتصفح) ── */
/**
 * تُقرأ معاملات العودة مرةً عند أول رسم وتُمحى من العنوان. وتذكرة الربط في sessionStorage لا تُستهلك
 * حتى يُعرف إن كانت هناك جلسة (`ready`).
 */
export function useIdentityReturn({
  lang,
  hasSession,
  ready,
  onSignedIn,
  onMessage,
  onLinkResult,
}: {
  lang: Lang;
  hasSession: boolean;
  ready: boolean;
  onSignedIn: () => void | Promise<void>;
  onMessage: (message: string, error: boolean) => void;
  onLinkResult: (message: string, ok: boolean) => void;
}) {
  const pending = useRef<ReturnType<typeof parseIdentityReturn> | undefined>(undefined);
  const done = useRef(false);
  if (pending.current === undefined && typeof window !== "undefined") {
    pending.current = parseIdentityReturn(window.location.search);
    if (pending.current) stripIdentityReturn(window.location, window.history);
  }
  useEffect(() => {
    const back = pending.current;
    if (done.current || !back || !ready || typeof window === "undefined") return;
    done.current = true;
    let storage: Storage | null = null;
    try { storage = window.sessionStorage; } catch { storage = null; }
    const stored = back.outcome === "continue" ? takeStoredTicket(storage) : null;
    const provider = stored?.provider ?? back.provider;
    void (async () => {
      if (back.outcome !== "continue") {
        if (back.outcome === "cancelled") return;
        if (back.kind === "link") onLinkResult(identityMessage(back.outcome, provider, lang), false);
        else onMessage(identityMessage(back.outcome, provider, lang), true);
        return;
      }
      if (!stored) {
        if (back.kind === "link") onLinkResult(identityMessage("expired", provider, lang), false);
        else onMessage(identityMessage("expired", provider, lang), true);
        return;
      }
      if (stored.kind === "link") {
        if (!hasSession) return onMessage(identityMessage("session-ended", provider, lang), true);
        const confirmed = await confirmIdentityLink(stored.ticket);
        if (confirmed.ok) rememberLinkedProvider(stored.provider);
        onLinkResult(identityMessage(outcomeOf(confirmed), provider, lang), confirmed.ok);
        return;
      }
      const redeemed = await redeemIdentityTicket(stored.ticket);
      if (redeemed.ok) {
        rememberLinkedProvider(stored.provider);
        await onSignedIn();
        onMessage(identityMessage("signed-in", provider, lang), false);
      } else onMessage(identityMessage(outcomeOf(redeemed), provider, lang), true);
    })();
    // يُعاد الفحص حين تُعرف الجلسة فقط.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ready, hasSession]);
}

/* ── قسم «الدخول بحساب أبل أو قوقل» في صفحة الحسابات ── */
type LinkRow = { provider: IdentityProvider; label: string; linkedAt: string; lastUsedAt: string | null };

const formatDate = (iso: string | null, lang: Lang) => {
  if (!iso) return "";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  try {
    return new Intl.DateTimeFormat(lang === "ar" ? "ar-KW" : "en-GB", { dateStyle: "medium" }).format(date);
  } catch {
    return date.toISOString().slice(0, 10);
  }
};

export function LinkedAccountsSection({
  lang,
  isDemo,
  notice,
  reloadKey = 0,
}: {
  lang: Lang;
  isDemo: boolean;
  /** يتغيّر بعد تغيير كلمة المرور (التي تُسقط الروابط) فيُعاد التحميل. */
  reloadKey?: number;
  /** نتيجة ربطٍ عاد من المزوّد للتوّ. */
  notice?: { message: string; ok: boolean } | null;
}) {
  const ar = lang === "ar";
  const surface = useSurface();
  const passwordId = useId();
  const [loading, setLoading] = useState(true);
  const [switches, setSwitches] = useState<Switches>(OFF);
  const [links, setLinks] = useState<LinkRow[]>([]);
  const [reason, setReason] = useState<IdentityOutcome | null>(null);
  const [busy, setBusy] = useState<IdentityProvider | null>(null);
  const [message, setMessage] = useState<{ text: string; ok: boolean } | null>(notice ? { text: notice.message, ok: notice.ok } : null);
  const [password, setPassword] = useState("");
  const [needPassword, setNeedPassword] = useState(false);

  useEffect(() => {
    if (notice) setMessage({ text: notice.message, ok: notice.ok });
  }, [notice]);

  const load = useCallback(async () => {
    setLoading(true);
    const result = await fetchIdentityLinks();
    setLoading(false);
    if (!result.ok) {
      setReason(outcomeOf(result));
      return;
    }
    setSwitches({ apple: result.data?.providers?.apple === true, google: result.data?.providers?.google === true });
    const rows: LinkRow[] = Array.isArray(result.data?.links) ? result.data.links : [];
    setLinks(rows);
    /* علامة الجهاز تتبع قائمة الروابط كلما حُمّلت؛ قائمةٌ فارغة تمحوها. */
    setLinkedProviders(rows.map((row) => row.provider));
    const why = result.data?.reason;
    setReason(result.data?.available === false ? (why === "demo" || why === "admin-excluded" ? why : "unavailable") : null);
  }, []);

  useEffect(() => {
    if (isDemo) {
      setLoading(false);
      setReason("demo");
      return;
    }
    void load();
  }, [isDemo, load, reloadKey]);

  const linkedBy = new Map<IdentityProvider, LinkRow>(links.map((row) => [row.provider, row]));
  const offered = IDENTITY_PROVIDERS.filter((provider) => switches[provider] || linkedBy.has(provider));

  /* لا مزوّد مضبوطاً ولا ربط قائماً: القسم لا يظهر أصلاً (الميزة مطفأة). */
  if (!loading && !offered.length && reason !== "admin-excluded") return null;

  const canLink = surface !== "none" && !reason;

  const link = async (provider: IdentityProvider) => {
    if (busy) return;
    if (needPassword && !password) {
      setMessage({ text: identityMessage("password-required", provider, lang), ok: false });
      return;
    }
    setBusy(provider);
    setMessage(null);
    try {
      const result = await startIdentityFlow("link", provider, { surface, password: needPassword ? password : undefined });
      if (result.kind === "navigating") return;
      if (result.kind === "outcome") {
        if (result.outcome === "password-required") setNeedPassword(true);
        if (result.outcome !== "cancelled") setMessage({ text: identityMessage(result.outcome, provider, lang), ok: false });
        return;
      }
      const confirmed = await confirmIdentityLink(result.ticket, result.verifier);
      if (confirmed.ok) rememberLinkedProvider(provider);
      setMessage({ text: identityMessage(outcomeOf(confirmed), provider, lang), ok: confirmed.ok });
      setPassword("");
      await load();
    } finally {
      setBusy(null);
    }
  };

  const unlink = async (provider: IdentityProvider) => {
    if (busy) return;
    setBusy(provider);
    setMessage(null);
    try {
      const result = await unlinkIdentity(provider);
      if (result.ok) forgetLinkedProvider(provider);
      setMessage({ text: identityMessage(result.ok ? "unlinked" : outcomeOf(result), provider, lang), ok: result.ok });
      await load();
    } finally {
      setBusy(null);
    }
  };

  return (
    <section className="surface-strong accounts-self idp-section" aria-labelledby={`${passwordId}-title`}>
      <h3 id={`${passwordId}-title`} aria-level={2}><Link2 /> {ar ? "الدخول بحساب أبل أو قوقل" : "Sign in with Apple or Google"}</h3>
      <p className="idp-lead">
        {ar
          ? "اربط حساب أبل أو قوقل بحسابك في نهج لتدخل به بلمسة. لا يُنشئ الربط حساباً جديداً ولا يغيّر دورك أو صلاحياتك، ويُلغى تلقائياً إذا تغيّرت كلمة المرور."
          : "Link Apple or Google to your NAHJ account to sign in with one tap. Linking never creates an account or changes your role or permissions, and it is removed automatically when your password changes."}
      </p>

      {message && (
        <p role={message.ok ? "status" : "alert"} className={`idp-message ${message.ok ? "is-ok" : "is-error"}`}>{message.text}</p>
      )}

      {loading ? (
        <p className="idp-muted" role="status">{ar ? "جارٍ التحميل…" : "Loading…"}</p>
      ) : reason && !offered.length ? (
        <p className="idp-muted">{identityMessage(reason, null, lang)}</p>
      ) : (
        <>
          {reason && <p className="idp-muted">{identityMessage(reason, null, lang)}</p>}
          <ul className="idp-list">
            {offered.map((provider) => {
              const Mark = MARK[provider];
              const row = linkedBy.get(provider);
              const name = PROVIDER_NAME[provider][lang];
              return (
                <li key={provider} className="idp-row">
                  <span className={`idp-row-mark idp-row-mark--${provider}`}><Mark /></span>
                  <span className="idp-row-text">
                    <strong>{ar ? `حساب ${name}` : name}</strong>
                    <small>
                      {row
                        ? ar
                          ? `${row.label || "مربوط"} · رُبط في ${formatDate(row.linkedAt, lang)}${row.lastUsedAt ? ` · آخر دخول ${formatDate(row.lastUsedAt, lang)}` : ""}`
                          : `${row.label || "Linked"} · linked ${formatDate(row.linkedAt, lang)}${row.lastUsedAt ? ` · last used ${formatDate(row.lastUsedAt, lang)}` : ""}`
                        : ar ? "غير مربوط" : "Not linked"}
                    </small>
                  </span>
                  {row ? (
                    <button type="button" className="idp-action is-danger" disabled={!!busy} aria-busy={busy === provider} onClick={() => void unlink(provider)}>
                      <Unlink aria-hidden="true" />
                      <span>{ar ? "إلغاء الربط" : "Unlink"}</span>
                    </button>
                  ) : (
                    <button type="button" className="idp-action" disabled={!!busy || !canLink || !switches[provider]} aria-busy={busy === provider} onClick={() => void link(provider)}>
                      <Link2 aria-hidden="true" />
                      <span>{ar ? "ربط" : "Link"}</span>
                    </button>
                  )}
                </li>
              );
            })}
          </ul>
          {canLink && needPassword && offered.some((provider) => !linkedBy.has(provider) && switches[provider]) && (
            <div className="field idp-password">
              <label htmlFor={passwordId}><KeyRound aria-hidden="true" /> {ar ? "أكّد كلمة مرور نهج للربط" : "Confirm your NAHJ password to link"}</label>
              <input id={passwordId} type="password" autoComplete="current-password" value={password} onChange={(event) => setPassword(event.target.value)} dir="ltr" />
            </div>
          )}
          {surface === "none" && (
            <p className="idp-muted">
              {ar ? "الربط متاح من المتصفح ومن تطبيق نهج المحدَّث على آيفون، والحسابات المربوطة تعمل هناك." : "Linking is available in the browser and the updated iPhone app; linked accounts work there."}
            </p>
          )}
        </>
      )}
    </section>
  );
}
