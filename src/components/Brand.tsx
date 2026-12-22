import React from "react";

export function NahjMark({ size = 40, inverted = false }: { size?: number; inverted?: boolean }) {
  // الطريق الصاعد بثلاث محطات: هندسة أيقونة التطبيق نفسها.
  const road = inverted ? "#8fd3b8" : "#1d5a48";
  const paper = inverted ? "rgba(255,255,255,.07)" : "#fffdf7";
  return (
    <svg width={size} height={size} viewBox="0 0 72 72" fill="none" role="img" aria-label="نهج">
      <rect x="2" y="2" width="68" height="68" rx="23" fill={paper} stroke={inverted ? "rgba(255,255,255,.12)" : "rgba(16,37,31,.08)"}/>
      <path d="M19.4 51.94H27.5A8.5 8.5 0 0 0 36 43.44V28.56A8.5 8.5 0 0 1 44.5 20.06H52.6" stroke={road} strokeWidth="6.64" strokeLinecap="round"/>
      <circle cx="19.4" cy="51.94" r="7.44" fill="#5e79f2"/>
      <circle cx="36.0" cy="36.0" r="1.99" fill="#fffdf6"/>
      <circle cx="52.6" cy="20.06" r="9.3" fill="#f2a444"/>
    </svg>
  );
}

export function BrandLockup({ compact = false, inverted = false }: { compact?: boolean; inverted?: boolean }) {
  return (
    <div className="flex items-center gap-3">
      <NahjMark size={compact ? 37 : 44} inverted={inverted} />
      {!compact && (
        <div className="leading-none">
          <div className={`text-[18px] font-bold ${inverted ? "text-white" : "text-[var(--ink)]"}`}>نَهْج</div>
          <div className={`text-[9px] font-bold tracking-[.19em] mt-1.5 ${inverted ? "text-white/50" : "text-[var(--muted)]"}`}>NAHJ</div>
        </div>
      )}
    </div>
  );
}

/**
 * رمز «نهج» المجرّد بحجم الأيقونات (خط واحد بلون الحاضن): المسار نفسه من العلامة الكاملة
 * مختصراً، ويحلّ محل الروبوت في الأماكن التي تدل على أن الفاعل هو النظام.
 */
export function NahjGlyph(props: React.SVGProps<SVGSVGElement>) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M6 18.5h2.5A3.5 3.5 0 0 0 12 15V9a3.5 3.5 0 0 1 3.5-3.5H18" />
      <circle cx="5.5" cy="18.5" r="2.2" fill="currentColor" />
      <circle cx="18" cy="5.5" r="2.8" fill="currentColor" />
    </svg>
  );
}
