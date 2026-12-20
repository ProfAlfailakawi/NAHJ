import { openDatabase } from "./persistence.ts";

/*
 * حدّ معدّل دائم: يُحفظ في القاعدة نفسها فلا يتصفّر عند إعادة تشغيل النسخة.
 * إن تعذّرت القاعدة نرتدّ إلى الذاكرة بدل أن نترك الباب مفتوحاً أو نُسقط الطلب.
 */
let ready = false;
const memory = new Map<string, { count: number; resetAt: number }>();

function ensure(): void {
  if (ready) return;
  openDatabase().exec(`
    CREATE TABLE IF NOT EXISTS rate_hits (
      bucket TEXT PRIMARY KEY,
      count INTEGER NOT NULL,
      reset_at INTEGER NOT NULL
    );
  `);
  ready = true;
}

/** لإعادة الضبط في الاختبارات حين تتبدّل القاعدة تحت الوحدة. */
export function resetRateLimitCache(): void { ready = false; memory.clear(); }

/** هل يتجاوز المفتاح الحدّ في هذه النافذة؟ (لا يُحتسب شيء). */
export function isLimited(key: string, max: number, now = Date.now()): boolean {
  try {
    ensure();
    const row = openDatabase().prepare("SELECT count, reset_at FROM rate_hits WHERE bucket = ?").get(key) as { count: number; reset_at: number } | undefined;
    return Boolean(row && row.reset_at > now && row.count >= max);
  } catch {
    const hit = memory.get(key);
    return Boolean(hit && hit.resetAt > now && hit.count >= max);
  }
}

/** يحتسب ضربة واحدة على المفتاح ويعيد عدّها في النافذة الحالية. */
export function recordHit(key: string, windowMs: number, now = Date.now()): number {
  try {
    ensure();
    const db = openDatabase();
    const row = db.prepare("SELECT count, reset_at FROM rate_hits WHERE bucket = ?").get(key) as { count: number; reset_at: number } | undefined;
    if (!row || row.reset_at <= now) {
      db.prepare("INSERT OR REPLACE INTO rate_hits(bucket, count, reset_at) VALUES(?,?,?)").run(key, 1, now + windowMs);
      return 1;
    }
    db.prepare("UPDATE rate_hits SET count = count + 1 WHERE bucket = ?").run(key);
    return row.count + 1;
  } catch {
    const hit = memory.get(key);
    if (!hit || hit.resetAt <= now) { memory.set(key, { count: 1, resetAt: now + windowMs }); return 1; }
    hit.count += 1;
    return hit.count;
  }
}

/** كنس الصفوف المنتهية — يُستدعى أحياناً فقط. */
export function sweepRateHits(now = Date.now()): void {
  try { ensure(); openDatabase().prepare("DELETE FROM rate_hits WHERE reset_at <= ?").run(now); } catch { /* لا شيء */ }
}
