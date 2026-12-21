import { useCallback, useEffect, useState } from "react";
import { THEME_KEY, type ThemePref } from "./themeBoot";

/*
 * المظهر في البرنامج: «تلقائي» يتبع الجهاز (الأصل)، و«نهاري» و«ليلي» باختيار المستخدم.
 *
 * التطبيق الفعلي في سكربت الإقلاع المضمَّن في index.html (src/lib/themeBoot.ts) قبل أول رسم:
 * يضع data-theme="dark" | "light" على الجذر فتنقلب رموز :root في src/visual-wave.css.
 * هنا الواجهة إليه فقط. والمفتاح نفسه في الصفحات التسويقية، فالاختيار ينتقل بينهما.
 */
export type { ThemePref };
export type InkChoice = "light" | "dark";

type ThemeApi = { get(): ThemePref; resolved(): InkChoice; set(pref: ThemePref): void };
const api = (): ThemeApi | null => (typeof window !== "undefined" && (window as any).nahjTheme) || null;

function readPref(): ThemePref {
  const a = api();
  if (a) return a.get();
  try { const v = window.localStorage.getItem(THEME_KEY); return v === "light" || v === "dark" ? v : "auto"; } catch { return "auto"; }
}
export function resolvedInk(): InkChoice {
  if (typeof document === "undefined") return "light";
  return document.documentElement.getAttribute("data-theme") === "dark" ? "dark" : "light";
}
export function themePref(): ThemePref {
  return typeof window === "undefined" ? "auto" : readPref();
}

/* احتياطٌ إن غاب سكربت الإقلاع: القاعدة نفسها بلا متابعة لتغيّر الجهاز. */
function fallbackApply(pref: ThemePref) {
  const root = document.documentElement;
  const dark = pref === "dark" || (pref === "auto" && typeof window.matchMedia === "function" && window.matchMedia("(prefers-color-scheme: dark)").matches);
  root.setAttribute("data-theme", dark ? "dark" : "light");
  root.setAttribute("data-theme-pref", pref);
  root.style.colorScheme = dark ? "dark" : "only light";
}

export function installInkTheme() {
  if (typeof document === "undefined" || api()) return;
  fallbackApply(readPref());
}

export function setThemePref(pref: ThemePref) {
  const a = api();
  if (a) { a.set(pref); return; }
  try { window.localStorage.setItem(THEME_KEY, pref); } catch { /* التخزين محجوب: يبقى الاختيار لهذه الصفحة */ }
  fallbackApply(pref);
  window.dispatchEvent(new Event("nahj:theme"));
}

export function useInkTheme() {
  const [state, setState] = useState(() => ({ pref: themePref(), ink: resolvedInk() }));
  useEffect(() => {
    const sync = () => setState({ pref: themePref(), ink: resolvedInk() });
    window.addEventListener("nahj:theme", sync);
    sync();
    return () => window.removeEventListener("nahj:theme", sync);
  }, []);
  const choose = useCallback((pref: ThemePref) => setThemePref(pref), []);
  return { pref: state.pref, ink: state.ink, choose };
}
