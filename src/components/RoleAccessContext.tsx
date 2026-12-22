import React, { createContext, useContext } from "react";
import { roleAccess, type RoleAccess } from "../lib/roleAccess";

/** صلاحية الحساب الداخل، لكل شاشةٍ تعرض زرّاً يكتب. بلا مزوّد لا صلاحية. */
const Context = createContext<RoleAccess>(roleAccess(null));
export const RoleAccessProvider = Context.Provider;
export const useRoleAccess = (): RoleAccess => useContext(Context);

/** سطرٌ واحد مكان الزرّ الذي لا يملكه الحساب. */
export function NoAccessNote({ ar }: { ar: boolean }) {
  const { write } = useRoleAccess();
  return <p className="decision-muted">{write
    ? (ar ? "هذا الإجراء للمشرف أو المدير." : "This action is for a supervisor or manager.")
    : (ar ? "حسابك للمشاهدة فقط." : "Your account is view-only.")}</p>;
}
