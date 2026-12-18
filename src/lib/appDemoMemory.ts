/**
 * العرض التجريبي داخل تطبيق Apple يبقى بعد إغلاقه: يُتذكَّر أنه كان مفتوحًا (والقطاع) ليُفتح من جديد عند
 * الإقلاع، وإلا فتح اختصار الشاشة الرئيسية صفحة الدخول. للتطبيق وحده؛ المتصفح لا يتغيّر.
 */
import { isAppleNativeShell } from "./platform";

const KEY = "nahj_app_demo_v1";
const MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000;

export function rememberAppDemo(sector: string): void {
  if (!isAppleNativeShell()) return;
  try {
    window.localStorage.setItem(KEY, JSON.stringify({ at: Date.now(), sector }));
  } catch {
    // تخزينٌ محجوب: يبقى السلوك القديم.
  }
}

export function recallAppDemo(): { sector: string } | null {
  if (!isAppleNativeShell()) return null;
  try {
    const memory = JSON.parse(window.localStorage.getItem(KEY) || "null") as { at?: number; sector?: string } | null;
    if (!memory || !(Date.now() - Number(memory.at) < MAX_AGE_MS)) return null;
    return { sector: String(memory.sector || "") };
  } catch {
    return null;
  }
}

export function forgetAppDemo(): void {
  try {
    window.localStorage.removeItem(KEY);
  } catch {
    // لا يمنع الخروج.
  }
}
