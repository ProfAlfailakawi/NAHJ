import React, { useEffect, useId, useRef, useState } from "react";
import { Monitor, Moon, Sun } from "lucide-react";
import { useInkTheme, type ThemePref } from "../../lib/inkTheme";

/*
 * «المظهر»: تلقائي (يتبع الجهاز، وهو الأصل) · نهاري · ليلي.
 * الاختيار يُحفظ في هذا المتصفح بالمفتاح نفسه الذي تقرؤه الصفحات التسويقية، ويصل إلى غلاف Apple.
 */
const OPTIONS: { pref: ThemePref; ar: string; en: string; Icon: typeof Sun }[] = [
  { pref: "auto", ar: "تلقائي", en: "Auto", Icon: Monitor },
  { pref: "light", ar: "نهاري", en: "Light", Icon: Sun },
  { pref: "dark", ar: "ليلي", en: "Dark", Icon: Moon },
];
const nameOf = (pref: ThemePref, ar: boolean) => { const o = OPTIONS.find(x => x.pref === pref)!; return ar ? o.ar : o.en; };

/** مبدّلٌ مقسَّم بعنوانٍ ظاهر «المظهر» — في شاشة الدخول وفي نافذة شريط الأدوات. */
export function ThemePicker({ ar, className = "" }: { ar: boolean; className?: string }) {
  const { pref, choose } = useInkTheme();
  const id = useId();
  return (
    <div className={`theme-picker ${className}`} role="group" aria-labelledby={id}>
      <span id={id} className="theme-picker-label">{ar ? "المظهر" : "Appearance"}</span>
      <div className="theme-picker-seg">
        {OPTIONS.map(({ pref: p, ar: a, en, Icon }) => (
          <button key={p} type="button" aria-pressed={pref === p} onClick={() => choose(p)}>
            <Icon aria-hidden="true"/><span>{ar ? a : en}</span>
          </button>
        ))}
      </div>
    </div>
  );
}

/* زرّ شريط الأدوات: أيقونة المظهر الحالي، ويفتح «المظهر» بخياراته الثلاثة. */
export function InkToggle({ ar }: { ar: boolean }) {
  const { pref, ink } = useInkTheme();
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") { setOpen(false); button.current?.focus(); } };
    const onDown = (e: PointerEvent) => { if (wrap.current && !wrap.current.contains(e.target as Node)) setOpen(false); };
    const close = () => setOpen(false);
    window.addEventListener("keydown", onKey);
    window.addEventListener("pointerdown", onDown);
    window.addEventListener("hashchange", close);
    return () => { window.removeEventListener("keydown", onKey); window.removeEventListener("pointerdown", onDown); window.removeEventListener("hashchange", close); };
  }, [open]);
  const label = `${ar ? "المظهر" : "Appearance"}: ${nameOf(pref, ar)}`;
  const Icon = pref === "auto" ? Monitor : ink === "dark" ? Moon : Sun;
  return (
    <div className="ink-menu" ref={wrap}>
      <button ref={button} type="button" className="top-icon ink-toggle" onClick={() => setOpen(v => !v)} aria-expanded={open} aria-haspopup="true" aria-label={label} title={label}>
        <Icon aria-hidden="true"/>
      </button>
      {open && <div className="ink-pop surface-strong"><ThemePicker ar={ar}/></div>}
    </div>
  );
}
