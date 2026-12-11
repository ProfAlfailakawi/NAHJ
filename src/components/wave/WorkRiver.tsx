import React, { useEffect, useRef, useState } from "react";
import { Anchor, UserRound } from "lucide-react";
import type { WorkItem } from "../../types";
import { NahjGlyph } from "../Brand";
import { workStatePlain } from "../../lib/glossary";
import { dataText } from "../../lib/labels";

/*
 * «نهر العمل»: عرضٌ بديل للقمع نفسه. كل مرحلة قناة، وكل حالة قارب.
 * ما استلمه موظف يرسو على «ضفّتك» — من assignedMode كما يعيده الخادم بعد «استلم»
 * (المعالج نفسه في لوحة الحالة). لا يكتب هذا العرض شيئاً؛ النقر على قارب يختاره فقط.
 */
const FLOW = ["queued", "collecting_data", "waiting_documents", "waiting_approval", "executing", "completed"];
const PREVIEW = 2;

export function WorkRiver({ ar, items, selectedId, onSelect }: { ar: boolean; items: WorkItem[]; selectedId?: string; onSelect: (id: string) => void }) {
  /*
   * كل قناة مطويّة: قاربان (المختارة ثم الأعلى خطراً) والباقي خلف «+ن» يفتحها كلها.
   * العدد في رأس القناة يبقى الإجمالي، فلا يضيع شيء ولا تتحوّل الشاشة إلى جدار رموز.
   */
  const [open, setOpen] = useState<Set<string>>(new Set());
  const toggle = (key: string) => setOpen(v => { const next = new Set(v); if (!next.delete(key)) next.add(key); return next; });
  const stages = [...FLOW, ...(items.some(w => w.state === "escalated") ? ["escalated"] : [])];
  const afloat = items.filter(w => w.assignedMode !== "human_takeover");
  const banked = items.filter(w => w.assignedMode === "human_takeover");
  /* قاربٌ استُلم للتوّ (تغيّر وضعه بعد نجاح الاستلام) يُرسى بحركة واحدة. */
  const prev = useRef<Map<string, string>>(new Map());
  const [docking, setDocking] = useState<Set<string>>(new Set());
  useEffect(() => {
    const fresh: string[] = [];
    for (const w of items) {
      const before = prev.current.get(w.id);
      if (before === "ai" && w.assignedMode === "human_takeover") fresh.push(w.id);
      prev.current.set(w.id, w.assignedMode);
    }
    if (!fresh.length) return;
    setDocking(new Set(fresh));
    const t = window.setTimeout(() => setDocking(new Set()), 1400);
    return () => window.clearTimeout(t);
  }, [items]);

  const boat = (w: WorkItem) => (
    <button key={w.id} type="button" className={`river-boat rk-${w.riskLevel} ${w.id === selectedId ? "selected" : ""} ${docking.has(w.id) ? "docking" : ""} ${w.state === "waiting_approval" ? "at-gate" : ""}`}
      onClick={() => onSelect(w.id)} aria-pressed={w.id === selectedId}
      aria-label={`${w.code} — ${w.contactName || w.title} — ${workStatePlain(w.state, ar)}`} title={dataText(w.currentStepTitle, ar)}>
      <span aria-hidden="true">{w.assignedMode === "ai" ? <NahjGlyph /> : <UserRound />}</span><b dir="ltr">{w.code}</b>
    </button>
  );

  /* دالةٌ لا مكوّن: تبقى القوارب وزرّ الفتح في مكانها بين إعادات الرسم فلا يضيع التركيز. */
  const water = (key: string, list: WorkItem[], stage: string, empty?: React.ReactNode) => {
    const expanded = open.has(key);
    const folds = list.length > PREVIEW + 1; // «+1» أوسع من أن يوفّر شيئاً
    let shown = list;
    if (folds && !expanded) {
      const rank = (w: WorkItem) => (w.id === selectedId || docking.has(w.id) ? 0 : w.riskLevel === "critical" ? 1 : w.riskLevel === "high" ? 2 : 3);
      shown = [...list].sort((x, y) => rank(x) - rank(y)).slice(0, PREVIEW);
    }
    const hidden = list.length - shown.length;
    return (
      <div className="river-water">
        {shown.map(boat)}
        {folds && (
          <button type="button" className="river-more" aria-expanded={expanded} onClick={() => toggle(key)}
            aria-label={expanded ? (ar ? `طيّ حالات «${stage}»` : `Collapse “${stage}”`) : (ar ? `عرض كل حالات «${stage}»، ${hidden} مطويّة` : `Show all “${stage}” cases, ${hidden} hidden`)}>
            {expanded ? (ar ? "طيّ" : "Less") : <bdi dir="ltr">+{hidden}</bdi>}
          </button>
        )}
        {empty}
      </div>
    );
  };

  return (
    <div className="wave-river" role="group" aria-label={ar ? "نهر العمل: الحالات حسب المرحلة" : "Work river: cases by stage"}>
      {stages.map((st, i) => {
        const boats = afloat.filter(w => w.state === st);
        return (
          <div key={st} className={`river-channel ${boats.length ? "has" : ""} ${st === "escalated" ? "esc" : ""} ${st === "waiting_approval" ? "gate" : ""}`} style={{ ["--i" as string]: i } as React.CSSProperties}>
            <div className="river-label"><small>{workStatePlain(st, ar)}</small><b>{boats.length}</b></div>
            {water(st, boats, workStatePlain(st, ar))}
          </div>
        );
      })}
      <div className={`river-bank ${banked.length ? "has" : ""}`}>
        <div className="river-label"><small><Anchor aria-hidden="true" />{ar ? "ضفّتك — استلمها موظف" : "Your bank — taken over"}</small><b>{banked.length}</b></div>
        {water("bank", banked, ar ? "ضفّتك" : "Your bank", !banked.length && <span className="river-empty">{ar ? "لا حالة مستلمة الآن" : "Nothing taken over"}</span>)}
      </div>
    </div>
  );
}
