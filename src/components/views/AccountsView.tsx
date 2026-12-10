import React, { useCallback, useEffect, useState } from "react";
import { Eye, EyeOff, KeyRound, LogOut, ShieldCheck, TriangleAlert, UserPlus, Users } from "lucide-react";
import { PageHeader } from "../Primitives";
import { accountsApi, ApiError, authApi, deletionApi, type AccountSummary, type DeletionRequestSummary } from "../../lib/api";
import { DeleteAccountSection } from "../DeleteAccountSection";
import { LinkedAccountsSection } from "../LinkedSignIn";
import { NativePushSection } from "../NativePushSection";

interface Props {
  lang: "ar" | "en";
  currentAccountId: string;
  isAdmin: boolean;
  notify: (text: string, error?: boolean) => void;
  role?: string;
  isDemo?: boolean;
  /** يظهر داخل غلاف Apple فقط: صفّ «الحساب» الأصلي يفتح هذه الشاشة، فيجد المستخدم الخروج هنا. */
  onSignOut?: () => void;
  signingOut?: boolean;
  /** «حسابٌ واحد»: نتيجة ربطٍ عاد من أبل أو قوقل للتوّ. */
  identityNotice?: { message: string; ok: boolean } | null;
}

/*
 * «مسوّق» دورٌ خارج سلسلة المؤسسة: لا يرى مهاراتها ولا حالات عملها، بل شركاته
 * وعمولته وحدها. ويُنشأ من هنا ثم يُربط بملفّه من دفتر المسوّقين.
 */
const ROLES = ["admin", "manager", "operator", "viewer", "partner"] as const;

const roleLabel = (role: string, ar: boolean) =>
  ar
    ? ({ admin: "مشرف", manager: "مدير", operator: "مشغّل", viewer: "مُطّلع", partner: "مسوّق (خارجي)", owner: "مالك المنصة" } as Record<string, string>)[role] || role
    : role;

/**
 * إدارة الحسابات.
 *
 * نهج بلا مزوّد بريد، فلا يوجد "نسيت كلمة المرور" يُرسل رابطاً. البديل المعروض هنا هو
 * ما تفعله الأنظمة المغلقة: المشرف يُصدر كلمة مرور مؤقتة تظهر مرة واحدة على شاشته،
 * ويسلّمها بقناة يثق بها. الشاشة تقول ذلك صراحةً بدل أن توهم بإرسال لا يحدث.
 */
export function AccountsView({ lang, currentAccountId, isAdmin, notify, role, isDemo, onSignOut, signingOut, identityNotice }: Props) {
  const ar = lang === "ar";
  /* تغيير كلمة المرور يُسقط ربط أبل وقوقل في الخادم، فيُعاد تحميل قسمه. */
  const [identityReload, setIdentityReload] = useState(0);
  const [accounts, setAccounts] = useState<AccountSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [issued, setIssued] = useState<{ email: string; password: string } | null>(null);
  const [creating, setCreating] = useState(false);
  const [form, setForm] = useState({ name: "", email: "", password: "", role: "viewer" });
  const [ownPassword, setOwnPassword] = useState({ current: "", next: "" });
  /* كلمة المرور المؤقتة مخفية افتراضاً — تُكشف بزرّ، لا تُعرض لمن يمرّ خلف الشاشة. */
  const [showTemp, setShowTemp] = useState(false);
  /*
   * القوائم الكبيرة: مؤسسة بمئات الحسابات كانت تُرسَم كلها دفعة واحدة (آلاف العقد
   * وتمرير لا ينتهي). تُرسَم دفعةً من خمسين، ويُضيَّق بالبحث والدور.
   */
  const PAGE = 50;
  const [query, setQuery] = useState("");
  const [roleFilter, setRoleFilter] = useState("all");
  const [shown, setShown] = useState(PAGE);

  const [deletions, setDeletions] = useState<DeletionRequestSummary[]>([]);

  const load = useCallback(async () => {
    if (!isAdmin) { setLoading(false); return; }
    try {
      setAccounts((await accountsApi.list()).accounts);
      setDeletions((await deletionApi.list()).requests);
    } catch (error) {
      notify(error instanceof ApiError ? error.message : ar ? "تعذّر جلب الحسابات." : "Could not load accounts.", true);
    } finally {
      setLoading(false);
    }
  }, [isAdmin, ar, notify]);

  useEffect(() => { void load(); }, [load]);
  useEffect(() => { setShown(PAGE); }, [query, roleFilter]);

  const filtered = React.useMemo(() => {
    const needle = query.trim().toLowerCase();
    return accounts.filter(account =>
      (roleFilter === "all" || account.role === roleFilter) &&
      (!needle || account.name.toLowerCase().includes(needle) || account.email.toLowerCase().includes(needle)));
  }, [accounts, query, roleFilter]);

  /* كلمة مرور مقترحة تُحقق الشروط، حتى لا يخترع المشرف واحدة ضعيفة. */
  const suggestPassword = () => {
    const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
    const bytes = new Uint32Array(18);
    crypto.getRandomValues(bytes);
    return Array.from(bytes, value => alphabet[value % alphabet.length]).join("");
  };

  const guard = async (id: string, action: () => Promise<void>) => {
    setBusyId(id);
    try { await action(); await load(); }
    catch (error) { notify(error instanceof ApiError ? error.message : ar ? "تعذّرت العملية." : "Action failed.", true); }
    finally { setBusyId(null); }
  };

  const createAccount = async (event: React.FormEvent) => {
    event.preventDefault();
    setCreating(true);
    try {
      await accountsApi.create(form);
      setIssued({ email: form.email, password: form.password });
      setForm({ name: "", email: "", password: "", role: "viewer" });
      await load();
      notify(ar ? "أُنشئ الحساب" : "Account created");
    } catch (error) {
      notify(error instanceof ApiError ? error.message : ar ? "تعذّر إنشاء الحساب." : "Could not create account.", true);
    } finally {
      setCreating(false);
    }
  };

  const changeOwn = async (event: React.FormEvent) => {
    event.preventDefault();
    try {
      await authApi.changePassword(ownPassword.current, ownPassword.next);
      setOwnPassword({ current: "", next: "" });
      setIdentityReload(value => value + 1);
      notify(ar ? "تم تغيير كلمة المرور" : "Password changed");
    } catch (error) {
      notify(error instanceof ApiError ? error.message : ar ? "تعذّر التغيير." : "Could not change it.", true);
    }
  };

  return (
    <div className="page-enter">
      <PageHeader
        eyebrow={ar?"الحسابات":"ACCOUNTS"}
        title={ar ? "من يدخل، وبأي صلاحية." : "Who gets in, and with what authority."}
        hint={ar
          ? "لا يوجد تسجيل ذاتي ولا استعادة بالبريد — الحسابات يُنشئها المشرف، وكلمة المرور المؤقتة تُسلَّم بقناة تثق بها."
          : "No self-registration and no email recovery — the admin creates accounts and hands over the temporary password through a channel they trust."}
      />

      {/* تغيير كلمة المرور متاح لكل حساب، لا للمشرف وحده. */}
      <section className="surface-strong accounts-self">
        <h3 aria-level={2}><KeyRound /> {ar ? "كلمة مروري" : "My password"}</h3>
        <form onSubmit={changeOwn}>
          <div className="field">
            <label htmlFor="own-current">{ar ? "كلمة المرور الحالية" : "Current password"}</label>
            <input id="own-current" type="password" autoComplete="current-password" required
              value={ownPassword.current} onChange={e => setOwnPassword(v => ({ ...v, current: e.target.value }))} />
          </div>
          <div className="field">
            <label htmlFor="own-next">{ar ? "كلمة المرور الجديدة" : "New password"}</label>
            <input id="own-next" type="password" autoComplete="new-password" required minLength={12} aria-describedby="own-next-hint"
              value={ownPassword.next} onChange={e => setOwnPassword(v => ({ ...v, next: e.target.value }))} />
            <small id="own-next-hint">{ar ? "12 محرفاً فأكثر" : "12+ characters"}</small>
          </div>
          <button type="submit" disabled={!ownPassword.current || !ownPassword.next}>
            {ar ? "تغيير" : "Change"}
          </button>
        </form>
      </section>

      {/* «حسابٌ واحد»: ربط أبل أو قوقل للدخول بلمسة. لا يظهر ما لم يُضبط مزوّد في الخادم. */}
      <LinkedAccountsSection lang={lang} isDemo={Boolean(isDemo)} notice={identityNotice} reloadKey={identityReload} />

      {onSignOut && !isDemo && (
        <section className="surface-strong accounts-signout">
          <h3 aria-level={2}><LogOut /> {ar ? "الخروج" : "Sign out"}</h3>
          <button type="button" onClick={onSignOut} disabled={signingOut}>{ar ? "تسجيل الخروج" : "Sign out"}</button>
        </section>
      )}

      <NativePushSection lang={lang} />

      <DeleteAccountSection lang={lang} role={role} isDemo={Boolean(isDemo)} notify={notify} />

      {!isAdmin ? (
        <section className="surface-strong accounts-locked">
          <ShieldCheck />
          <p>{ar ? "إدارة الحسابات متاحة للمشرف فقط." : "Account management is available to admins only."}</p>
        </section>
      ) : (
        <>
          <section className="surface-strong accounts-create">
            <h3><UserPlus /> {ar ? "حساب جديد" : "New account"}</h3>
            <form onSubmit={createAccount}>
              <div className="field">
                <label htmlFor="acct-name">{ar ? "الاسم" : "Name"}</label>
                <input id="acct-name" required autoComplete="off" value={form.name}
                  onChange={e => setForm(v => ({ ...v, name: e.target.value }))} />
              </div>
              <div className="field">
                <label htmlFor="acct-email">{ar ? "البريد" : "Email"}</label>
                <input id="acct-email" required type="email" autoComplete="off" value={form.email}
                  onChange={e => setForm(v => ({ ...v, email: e.target.value }))} />
              </div>
              <div className="field accounts-password-field">
                <label htmlFor="acct-temp">{ar ? "كلمة مرور مؤقتة" : "Temporary password"}</label>
                <div className="accounts-password-row">
                  <input id="acct-temp" required type={showTemp ? "text" : "password"} autoComplete="new-password" value={form.password}
                    onChange={e => setForm(v => ({ ...v, password: e.target.value }))} />
                  <button type="button" onClick={() => setShowTemp(v => !v)} aria-pressed={showTemp} aria-controls="acct-temp"
                    aria-label={showTemp ? (ar ? "إخفاء كلمة المرور" : "Hide password") : (ar ? "إظهار كلمة المرور" : "Show password")}>
                    {showTemp ? <EyeOff aria-hidden="true" /> : <Eye aria-hidden="true" />}
                  </button>
                  <button type="button" onClick={() => setForm(v => ({ ...v, password: suggestPassword() }))}>
                    {ar ? "توليد" : "Generate"}
                  </button>
                </div>
              </div>
              <div className="field">
                <label htmlFor="acct-role">{ar ? "الدور" : "Role"}</label>
                <select id="acct-role" value={form.role} onChange={e => setForm(v => ({ ...v, role: e.target.value }))}>
                  {ROLES.map(role => <option key={role} value={role}>{roleLabel(role, ar)}</option>)}
                </select>
              </div>
              <button type="submit" disabled={creating}>
                {creating ? (ar ? "جارٍ..." : "Working...") : ar ? "إنشاء" : "Create"}
              </button>
            </form>
            {issued && (
              <div className="accounts-issued" role="status">
                <TriangleAlert />
                <div>
                  <strong>{ar ? "سلّم هذه البيانات بنفسك" : "Hand these over yourself"}</strong>
                  <p>{ar
                    ? "لن تُعرض مرة أخرى، ولا يوجد بريد يرسلها."
                    : "They will not be shown again, and no email will send them."}</p>
                  <code>{issued.email}</code>
                  <code>{issued.password}</code>
                </div>
                <button type="button" onClick={() => setIssued(null)}>{ar ? "أخفِ" : "Hide"}</button>
              </div>
            )}
          </section>

          {deletions.some(r => r.status === "PENDING") && (
            <section className="surface-strong accounts-list" aria-label={ar ? "طلبات حذف الحسابات" : "Account deletion requests"}>
              <h3><TriangleAlert /> {ar ? "طلبات حذف الحسابات" : "Account deletion requests"}</h3>
              <p className="accounts-empty">{ar
                ? "الحسابات المذكورة معلَّقة أصلاً. إتمام الحذف يُجهِّل بريد الحساب واسمه ولا يمسّ بيانات المؤسسة."
                : "These accounts are already suspended. Completing a request anonymises the account's email and name and never touches organisation data."}</p>
              <ul>
                {deletions.filter(r => r.status === "PENDING").map(r => (
                  <li key={r.id}>
                    <strong>{r.name}</strong> <code>{r.email}</code> — {ar ? "المهلة" : "due"} {new Date(r.dueBy).toLocaleDateString(ar ? "ar" : "en")}
                    {r.accountId !== currentAccountId && (
                      <button type="button" disabled={busyId === r.id}
                        onClick={() => guard(r.id, async () => { await deletionApi.complete(r.id); notify(ar ? "جُهِّل الحساب" : "Account anonymised"); })}>
                        {ar ? "إتمام الحذف" : "Complete deletion"}
                      </button>
                    )}
                  </li>
                ))}
              </ul>
            </section>
          )}

          <section className="surface-strong accounts-list">
            <h3><Users /> {ar ? "الحسابات" : "Accounts"} <small>{accounts.length}</small></h3>
            {loading ? <p className="accounts-empty">{ar ? "جارٍ التحميل..." : "Loading..."}</p> : null}
            {!loading && !accounts.length ? <p className="accounts-empty">{ar ? "لا حسابات." : "No accounts."}</p> : null}
            {accounts.length > 8 && (
              <div className="accounts-filter" role="search">
                <input type="search" value={query} onChange={e => setQuery(e.target.value)} maxLength={120}
                  aria-label={ar ? "بحث في الحسابات بالاسم أو البريد" : "Search accounts by name or email"}
                  placeholder={ar ? "ابحث بالاسم أو البريد" : "Search by name or email"} />
                <select value={roleFilter} onChange={e => setRoleFilter(e.target.value)} aria-label={ar ? "تصفية بالدور" : "Filter by role"}>
                  <option value="all">{ar ? "كل الأدوار" : "All roles"}</option>
                  {[...ROLES, "owner"].map(role => <option key={role} value={role}>{roleLabel(role, ar)}</option>)}
                </select>
              </div>
            )}
            {!loading && accounts.length > 0 && !filtered.length ? <p className="accounts-empty">{ar ? "لا حساب يطابق البحث." : "No account matches."}</p> : null}
            <div className="accounts-rows">
              {filtered.slice(0, shown).map(account => {
                const isSelf = account.id === currentAccountId;
                const busy = busyId === account.id;
                /* حساب مالك المنصة لا يُغيَّر من هنا أبداً (يرفضه الخادم)؛ نُظهره كما هو لا كأنه «مشرف». */
                const isOwnerAccount = account.role === "owner";
                return (
                  <article key={account.id} className={account.status === "ACTIVE" ? "" : "is-suspended"}>
                    <div className="accounts-identity">
                      <strong>{account.name}{isSelf && <em> — {ar ? "أنت" : "you"}</em>}</strong>
                      <small>{account.email}</small>
                      {account.role === "partner" && (
                        /* المعرّف يُنسخ إلى دفتر المسوّقين ليُفتح له لوحته. */
                        <code className="account-id" title={ar ? "انسخه إلى ملفّ المسوّق" : "Copy into the partner record"}>{account.id}</code>
                      )}
                      <small className="accounts-meta">
                        {ar ? "جلسات نشطة" : "active sessions"}: {account.activeSessions}
                        {account.lockedUntil ? ` · ${ar ? "مقفل مؤقتاً" : "locked"}` : ""}
                      </small>
                    </div>

                    <div className="accounts-controls">
                      <select
                        value={account.role}
                        disabled={isSelf || busy || isOwnerAccount}
                        aria-label={ar ? `دور ${account.name}` : `Role of ${account.name}`}
                        title={isSelf ? (ar ? "لا يمكنك تغيير دورك" : "You cannot change your own role") : undefined}
                        onChange={e => void guard(account.id, async () => { await accountsApi.update(account.id, { role: e.target.value }); })}
                      >
                        {isOwnerAccount && <option value="owner">{roleLabel("owner", ar)}</option>}
                        {ROLES.map(role => <option key={role} value={role}>{roleLabel(role, ar)}</option>)}
                      </select>

                      <button type="button" disabled={isSelf || busy || isOwnerAccount}
                        onClick={() => void guard(account.id, async () => {
                          await accountsApi.update(account.id, { status: account.status === "ACTIVE" ? "SUSPENDED" : "ACTIVE" });
                        })}>
                        {account.status === "ACTIVE" ? (ar ? "تعليق" : "Suspend") : (ar ? "تفعيل" : "Activate")}
                      </button>

                      <button type="button" disabled={busy || (isOwnerAccount && !isSelf)} title={ar ? "إصدار كلمة مرور مؤقتة" : "Issue a temporary password"}
                        onClick={() => {
                          const next = suggestPassword();
                          void guard(account.id, async () => {
                            await accountsApi.setPassword(account.id, next);
                            setIssued({ email: account.email, password: next });
                          });
                        }}>
                        <KeyRound /> {ar ? "كلمة مؤقتة" : "Temp password"}
                      </button>

                      <button type="button" disabled={busy || !account.activeSessions || (isOwnerAccount && !isSelf)}
                        title={ar ? "إنهاء كل جلساته" : "End all its sessions"}
                        onClick={() => void guard(account.id, async () => { await accountsApi.revokeSessions(account.id); })}>
                        <LogOut />
                      </button>
                    </div>
                  </article>
                );
              })}
            </div>
            {filtered.length > shown && (
              <button type="button" className="accounts-more" onClick={() => setShown(n => n + PAGE)}>
                {ar ? `عرض المزيد (${filtered.length - shown} متبقٍّ)` : `Show more (${filtered.length - shown} left)`}
              </button>
            )}
          </section>
        </>
      )}
    </div>
  );
}
