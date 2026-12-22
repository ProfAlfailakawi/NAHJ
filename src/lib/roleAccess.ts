/**
 * من يستطيع ماذا — قائمةٌ واحدة يقرؤها الطرفان.
 *
 * الخادم يحرس بها المسارات (requireRole في server/routes.ts)، والواجهة تُخفي بها ما سيردّه
 * الخادم. الإخفاء راحةٌ للقارئ لا حماية: الحارس هو الخادم. والمالك يمرّ دائماً كما في requireRole.
 */
export const SUPERVISE_ROLES = ["admin", "manager"] as const;
export const OPERATE_ROLES = ["admin", "manager", "operator"] as const;

/** طلبٌ تشترط سياسته مشرفَ المؤسسة لا يعتمده «مدير». */
export const approvalNeedsAdmin = (requiredRole?: string | null): boolean => requiredRole === "owner" || requiredRole === "admin";

export interface RoleAccess {
  role: string;
  /** أي كتابة: ما عدا حساب المشاهدة (والمسوّق له لوحته وحدها). */
  write: boolean;
  /** تشغيل الاختبارات والمحاكاة. */
  operate: boolean;
  /** الاعتماد والإيقاف ومستوى الاستقلالية. */
  supervise: boolean;
}

export function roleAccess(role?: string | null): RoleAccess {
  const value = String(role || "");
  const has = (list: readonly string[]) => value === "owner" || list.includes(value);
  return { role: value, write: Boolean(value) && value !== "viewer" && value !== "partner", operate: has(OPERATE_ROLES), supervise: has(SUPERVISE_ROLES) };
}

export const canDecideApproval = (access: RoleAccess, requiredRole?: string | null): boolean =>
  access.supervise && (!approvalNeedsAdmin(requiredRole) || access.role === "admin" || access.role === "owner");
