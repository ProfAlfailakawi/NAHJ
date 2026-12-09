/**
 * جسر الغلاف الأصلي لتطبيق Apple (apple/ios/App/App/NativeShell.swift).
 *
 * الغلاف لا يقرّر ما يحقّ لأحد فتحه: يعرض فقط الوجهات التي تعلنها الصفحة هنا
 * للحساب الداخل، وحين تُختار يستدعي الدالة نفسها التي يستدعيها زرّها في الموقع.
 * في المتصفح لا أثر لشيء من هذا (لا يقرؤه أحد).
 */
export type NativeNavItem = {
  id: string;
  label: string;
  /** اسم رمز SF Symbols للتبويب الأصلي. */
  symbol: string;
  badge?: number;
  /** يظهر في شريط تبويبات iPhone (أربعة على الأكثر)، والباقي تحت «المزيد». */
  tab?: boolean;
  /** عنوان القسم في «المزيد» والشريط الجانبي. */
  group?: string;
};
export type NativeNavState = {
  items: NativeNavItem[];
  active?: string | null;
  themePref?: "light" | "dark" | "auto" | null;
  search?: boolean;
  /** للصفحة «دليل سريع»: يظهر زرّ «؟» في كبسولة الشريط الجانبي على iPhone Duo (كما في الجدول). */
  guide?: boolean;
};
export type NativeNavActions = { open: (id: string) => void; account?: () => void; search?: () => void; help?: () => void };

export function publishNativeNav(state: NativeNavState | null, actions?: NativeNavActions) {
  if (typeof window === "undefined") return;
  const w = window as any;
  /* المظهر يُعلَن دائماً (حتى بلا وجهات): غلاف Apple يضبط أشرطته الأصلية عليه. الاختيار من src/lib/themeBoot.ts. */
  const attr = typeof document !== "undefined" ? document.documentElement.getAttribute("data-theme-pref") : null;
  const pref = attr === "light" || attr === "dark" ? attr : "auto";
  w.__nativeNav = { ...(state ?? { items: [] }), themePref: state?.themePref ?? pref };
  if (actions) w.__nativeNavActions = actions;
  try {
    window.dispatchEvent(new Event("native-nav"));
  } catch {}
}

/** داخل تطبيق Apple: html[data-native-shell] = "tabs" | "stack" | "split". */
export function isInNativeShell() {
  return typeof document !== "undefined" && document.documentElement.hasAttribute("data-native-shell");
}
