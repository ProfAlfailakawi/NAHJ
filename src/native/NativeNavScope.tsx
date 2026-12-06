import { useEffect, useRef } from "react";
import { publishNativeNav, type NativeNavItem, type NativeNavActions } from "./nativeNav";

/**
 * وجهات الغلاف الأصلي لسطحٍ لا يمرّ عبر Shell (بوابة المسوّق، إطار مالك المنصة قبل الإعداد).
 * كان هذان السطحان يُعرضان «عاريين» داخل تطبيق Apple: لا تبويب ولا «المزيد» ولا خروج.
 * المحتوى يبقى صفحة ويب كما هو؛ هذا يعلن وجهةً واحدة فقط ويربط صف «الحساب» بالخروج.
 * لا أثر له في المتصفح، ولا يغيّر صلاحيات أحد.
 */
export function NativeNavScope({ items, active, actions, themeKey }: { items: NativeNavItem[]; active: string; actions: NativeNavActions; themeKey?: string }) {
  const actionsRef = useRef(actions); actionsRef.current = actions;
  const key = items.map(item => `${item.id}:${item.label}`).join(",") + "|" + active + "|" + (themeKey ?? "");
  useEffect(() => {
    publishNativeNav(
      { items, active, search: false },
      { open: id => actionsRef.current.open(id), account: () => actionsRef.current.account?.() },
    );
    return () => publishNativeNav(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  return null;
}
