import React from "react";
import { CalendarDays } from "lucide-react";

/*
 * حقل تاريخٍ بهوية نهج: الوجه الظاهر تاريخٌ عربيّ مقروء، وتحته حقل `date` الأصلي
 * شفّافاً بكامل المساحة — فيبقى منتقي النظام ولوحة المفاتيح وقارئ الشاشة كما هي،
 * وتختفي صيغة mm/dd/yyyy وحدها.
 */

const readable = (value: string) =>
  new Date(`${value}T00:00:00Z`).toLocaleDateString("ar-KW-u-nu-latn", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

export function DateField({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  /* في متصفحات سطح المكتب لا يفتح النقرُ على نصّ الحقل المنتقي، فنفتحه صراحةً. */
  const openPicker = (event: React.MouseEvent<HTMLInputElement>) => {
    try { event.currentTarget.showPicker(); } catch { /* متصفحٌ أقدم: سلوكه الأصلي يكفي */ }
  };
  return (
    <span className="date-field">
      <span className={`date-field-face${value ? "" : " is-empty"}`} aria-hidden="true">
        <span>{value ? readable(value) : "اختر التاريخ"}</span>
        <CalendarDays />
      </span>
      <input type="date" value={value} onChange={event => onChange(event.target.value)} onClick={openPicker} />
    </span>
  );
}
