import type { Request, Response } from "express";
import {
  accountPasswordMatches,
  csrfMatches,
  findAccountById,
  isProduction,
  issueLinkedSession,
  resolveSession,
  setSessionCookies,
} from "./auth.ts";
import { db, DemoSandbox } from "./db.ts";
import type { IdentityDeps } from "./identityLinks.ts";
import { sqliteIdentityStore } from "./identityStore.ts";

/*
 * «حسابٌ واحد» موصولاً بمصادقة نهج الحقيقية (server/auth.ts) وبسجلّ التدقيق.
 *
 * - الجلسة: جلسة نهج نفسها (كعكة HttpOnly)، ولكل طلبٍ مُعدِّل رمز CSRF المطابق لها.
 * - الدخول: `issueLinkedSession` يُصدر جلسة نهج العادية بالحرّاس نفسها (موقوف، مقفل)،
 *   والردّ هو ردّ /api/auth/login حرفياً — فالدور يُقرأ من صفّ الحساب ولا شيء غيره.
 * - التدقيق: سطرٌ في سجلّ الأثر لكل ربطٍ وإلغاءٍ ودخولٍ ومحاولةٍ مرفوضة، باسم حساب نهج
 *   (لا بريد أبل أو قوقل ولا معرّفهما ولا أي رمز).
 */
export function identityDeps(overrides: Partial<IdentityDeps> = {}): IdentityDeps {
  return {
    store: sqliteIdentityStore,
    production: isProduction(),
    sessionOf(req: Request) {
      const session = resolveSession(req);
      if (!session) return null;
      return { accountId: session.account.id, issuedAt: session.createdAtMs, csrfOk: csrfMatches(req, session.csrfHash) };
    },
    findAccount(accountId: string) {
      const account = findAccountById(accountId);
      return account ? { id: account.id, name: account.name, role: account.role, active: account.status === "ACTIVE" } : null;
    },
    verifyPassword: (accountId: string, password: string) => accountPasswordMatches(accountId, password),
    signIn(req: Request, res: Response, accountId: string) {
      const result = issueLinkedSession(accountId);
      setSessionCookies(req, res, result.sessionToken, result.csrfToken);
      return { account: result.account, csrfToken: result.csrfToken, expiresAt: result.expiresAt };
    },
    isDemoRequest: () => DemoSandbox.isDemoRequest(),
    audit(_req, entry) {
      const account = entry.accountId ? findAccountById(entry.accountId) : null;
      db.logAudit({
        actorType: "human",
        actorName: account?.email || entry.name || "مجهول",
        action: entry.action,
        provenance: "حسابٌ واحد",
        risk: "low",
        latencyMs: 0,
        status: entry.status || "success",
        details: entry.details,
      });
    },
    ...overrides,
  };
}
