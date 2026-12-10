import { openDatabase } from "./persistence.ts";
import type { IdentityProvider } from "../src/lib/linkedSignIn.ts";

/*
 * «حسابٌ واحد» — مخزن الروابط في SQLite نفسها (فتُعكس إلى Neon مع بقية القاعدة).
 *
 * لا يُحفظ فيه معرّف المزوّد الخام (sub) ولا بريده ولا أي رمز: المفتاح sha256(provider|sub)،
 * والعلامة المعروضة بريدٌ مقنّع («ab•••@gmail.com») أو «حساب أبل». الربط يتبع الحساب:
 * حذفُ صفّ الحساب يحذف روابطه (ON DELETE CASCADE).
 *
 * `identity_revocations`: آخر لحظة أُسقطت فيها روابط الحساب (تغيير كلمة المرور أو ضبطها أو
 * حذف الحساب). تُكتب قبل حذف الروابط، وكل ربطٍ أقدم منها ساقطٌ ولو بقي سجلّه، وكل تدفّق ربطٍ
 * بدأ قبلها لا يُكمَل.
 */

export type IdentityLinkRecord = {
  /** `<provider>.<sha256(provider|sub)>` */
  id: string;
  provider: IdentityProvider;
  subHash: string;
  accountId: string;
  label: string;
  linkedAt: string;
  linkedAtMs: number;
  lastUsedAt?: string | null;
};

/** مخزنٌ متزامن: لا await بين قراءةٍ وكتابة، فالفحص والكتابة ذرّيان في عمليةٍ واحدة. */
export type IdentityStore = {
  getLink(id: string): IdentityLinkRecord | undefined;
  linksFor(accountId: string): IdentityLinkRecord[];
  putLink(record: IdentityLinkRecord): void;
  deleteLink(id: string): boolean;
  revokedAt(accountId: string): number;
  markRevoked(accountId: string, atMs: number): void;
};

/* القاعدة قد تُغلق ويُفتح غيرها (الاختبارات، استعادة المرآة)، فالتهيئة تُحفظ لكل مقبضٍ لا مرةً واحدة. */
let ready = new WeakSet<object>();
function db() {
  const database = openDatabase();
  if (!ready.has(database)) {
    database.exec(`
      CREATE TABLE IF NOT EXISTS identity_links (
        id TEXT PRIMARY KEY,
        provider TEXT NOT NULL,
        sub_hash TEXT NOT NULL,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        label TEXT NOT NULL,
        linked_at TEXT NOT NULL,
        linked_at_ms INTEGER NOT NULL,
        last_used_at TEXT
      );
      CREATE INDEX IF NOT EXISTS idx_identity_links_account ON identity_links(account_id);
      CREATE TABLE IF NOT EXISTS identity_revocations (
        account_id TEXT PRIMARY KEY,
        revoked_at_ms INTEGER NOT NULL
      );
    `);
    ready.add(database);
  }
  return database;
}

/** للاختبارات: بعد إغلاق القاعدة وفتح غيرها يُعاد إنشاء الجدولين. */
export function resetIdentitySchemaCache(): void {
  ready = new WeakSet<object>();
}

type Row = {
  id: string; provider: string; sub_hash: string; account_id: string; label: string;
  linked_at: string; linked_at_ms: number; last_used_at: string | null;
};
const fromRow = (row: Row): IdentityLinkRecord => ({
  id: row.id,
  provider: row.provider as IdentityProvider,
  subHash: row.sub_hash,
  accountId: row.account_id,
  label: row.label,
  linkedAt: row.linked_at,
  linkedAtMs: Number(row.linked_at_ms),
  lastUsedAt: row.last_used_at,
});

export const sqliteIdentityStore: IdentityStore = {
  getLink(id) {
    const row = db().prepare("SELECT * FROM identity_links WHERE id = ? LIMIT 1").get(id) as Row | undefined;
    return row ? fromRow(row) : undefined;
  },
  linksFor(accountId) {
    return (db().prepare("SELECT * FROM identity_links WHERE account_id = ?").all(accountId) as Row[]).map(fromRow);
  },
  putLink(record) {
    db().prepare(
      `INSERT INTO identity_links(id, provider, sub_hash, account_id, label, linked_at, linked_at_ms, last_used_at)
       VALUES(?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(id) DO UPDATE SET provider = excluded.provider, sub_hash = excluded.sub_hash,
         account_id = excluded.account_id, label = excluded.label, linked_at = excluded.linked_at,
         linked_at_ms = excluded.linked_at_ms, last_used_at = excluded.last_used_at`,
    ).run(record.id, record.provider, record.subHash, record.accountId, record.label, record.linkedAt, record.linkedAtMs, record.lastUsedAt ?? null);
  },
  deleteLink(id) {
    return Number(db().prepare("DELETE FROM identity_links WHERE id = ?").run(id).changes) > 0;
  },
  revokedAt(accountId) {
    const row = db().prepare("SELECT revoked_at_ms AS at FROM identity_revocations WHERE account_id = ?").get(accountId) as
      | { at: number } | undefined;
    return Number(row?.at || 0);
  },
  markRevoked(accountId, atMs) {
    db().prepare(
      `INSERT INTO identity_revocations(account_id, revoked_at_ms) VALUES(?, ?)
       ON CONFLICT(account_id) DO UPDATE SET revoked_at_ms = MAX(identity_revocations.revoked_at_ms, excluded.revoked_at_ms)`,
    ).run(accountId, atMs);
  },
};

/**
 * يُسقط كل ربطٍ لحساب (تغيير كلمة المرور أو ضبطها، طلب حذف الحساب أو تنفيذه).
 * علامة الإسقاط تُكتب أولاً وتُفحص عند كل دخول، ثم تُحذف السجلات. يرجع عدد ما حُذف.
 */
export function revokeIdentityLinks(store: IdentityStore, accountId: string, atMs: number = Date.now()): number {
  if (!accountId) return 0;
  store.markRevoked(accountId, Math.max(atMs, Number(store.revokedAt(accountId) || 0) + 1));
  let removed = 0;
  for (const row of store.linksFor(accountId)) if (store.deleteLink(row.id)) removed += 1;
  return removed;
}

/**
 * الإسقاط على المخزن الحقيقي. يُنادى **قبل** كتابة كلمة المرور الجديدة أو تعليق الحساب، ويرمي
 * إن فشل: فشلُه يُفشل العملية كلها (فشلٌ مغلق) بدل أن تتغيّر كلمة المرور ويبقى الباب القديم مفتوحاً.
 */
export function revokeIdentityLinksForAccount(accountId: string): number {
  return revokeIdentityLinks(sqliteIdentityStore, accountId);
}
