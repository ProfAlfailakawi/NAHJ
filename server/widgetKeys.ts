/**
 * مفاتيح الودجت في SQLite (apple/GlanceKit). يُحفظ تجزيءُ المفتاح وحده، ومعه صاحبُه.
 * هذا الملف لا يستورد غير القاعدة، كي يستدعيه auth.ts عند إنهاء الجلسات دون حلقة استيراد.
 *
 * يموت المفتاح: بالخروج من الجلسة التي أصدرته، وبتغيير كلمة المرور أو ضبطها، وبإنهاء الجلسات،
 * وبالتعليق أو تغيّر الدور، وبطلب حذف الحساب. انتهاءُ مدة الجلسة وحده (8 ساعات) لا يقتله،
 * لكنه يموت إن لم يجدّده التطبيقُ وهو مسجَّل الدخول (server/widget.ts: WIDGET_KEY_MAX_MS).
 */
import { createHash } from "node:crypto";
import { openDatabase } from "./persistence.ts";
import type { GlanceRecord, GlanceStore } from "./widgetGlance.ts";

let schemaFor: unknown = null;
function table() {
  const database = openDatabase();
  if (schemaFor !== database) {
    database.exec(`CREATE TABLE IF NOT EXISTS widget_keys (id TEXT PRIMARY KEY, owner TEXT NOT NULL, session TEXT NOT NULL DEFAULT '', data TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS idx_widget_keys_owner ON widget_keys(owner);`);
    schemaFor = database;
  }
  return database;
}

const read = (row: unknown): GlanceRecord => JSON.parse(String((row as { data: string }).data)) as GlanceRecord;
const sessionOf = (record: GlanceRecord): string => {
  try { return String(JSON.parse(record.scope || "{}").s || ""); } catch { return ""; }
};

function put(id: string, value: GlanceRecord) {
  table().prepare(`INSERT INTO widget_keys(id, owner, session, data) VALUES(?,?,?,?)
    ON CONFLICT(id) DO UPDATE SET owner = excluded.owner, session = excluded.session, data = excluded.data`)
    .run(id, value.owner, sessionOf(value), JSON.stringify(value));
}

export const widgetKeyStore: GlanceStore = {
  async get(id) {
    const row = table().prepare("SELECT data FROM widget_keys WHERE id = ?").get(id);
    return row ? read(row) : null;
  },
  async set(id, value) { put(id, value); },
  async patch(id, value) {
    const row = table().prepare("SELECT data FROM widget_keys WHERE id = ?").get(id);
    if (row) put(id, { ...read(row), ...value });
  },
  async remove(id) { table().prepare("DELETE FROM widget_keys WHERE id = ?").run(id); },
  async byOwner(owner) {
    return (table().prepare("SELECT id, data FROM widget_keys WHERE owner = ?").all(owner) as Array<{ id: string; data: string }>)
      .map(row => ({ id: String(row.id), record: read(row) }));
  },
};

export const widgetKeyOwners = (): string[] =>
  (table().prepare("SELECT DISTINCT owner FROM widget_keys").all() as Array<{ owner: string }>).map(row => String(row.owner));

export function revokeWidgetKeys(accountId: string): void {
  table().prepare("DELETE FROM widget_keys WHERE owner = ?").run(accountId);
}

export function revokeWidgetKeysForSession(sessionToken: string): void {
  table().prepare("DELETE FROM widget_keys WHERE session = ?").run(createHash("sha256").update(sessionToken).digest("hex"));
}
