import type { Request, Response } from "express";

/*
 * روابط التطبيق (Universal Links) وملء كلمات المرور في تطبيق Apple.
 *
 * كان العنوان يُرجع الملف الافتراضي الفارغ لـFirebase Hosting
 * (`{"applinks":{"apps":[],"details":[]}}`) فيفتح كل رابطٍ لنهج في Safari لا في التطبيق.
 * المسارات هنا هي ما يفتحه التطبيق فعلاً (apple/ios/App/App/Screens/Logic/NahjShortcuts.swift،
 * NahjWebLink): «/app» مدخل مساحة العمل، و«/#approval=<id>» ورقة طلب اعتمادٍ واحد.
 * القرار يبقى في الورقة داخل التطبيق: الرابط يفتحها ولا يحسم شيئاً.
 * صفحات الموقع العامة (الهبوط، الأسعار، الشروط، الخصوصية، العرض /try) تبقى في المتصفح.
 *
 * النسخة الثابتة التي يقدّمها Firebase Hosting قبل إعادة التوجيه إلى Cloud Run:
 * public-empty/.well-known/apple-app-site-association و public-empty/apple-app-site-association
 * — يحرس تطابقها مع هذا الملف server/appLinks.test.ts.
 */
export const APPLE_APP_ID = "55V8UB9X3H.com.dralfailakawi.nahj";

export const appleAppSiteAssociation = {
  applinks: {
    details: [
      {
        appIDs: [APPLE_APP_ID],
        components: [
          { "/": "/app", comment: "مساحة العمل" },
          { "/": "/app/*", comment: "مساحة العمل" },
          { "/": "/", "#": "approval=*", comment: "ورقة طلب اعتماد (تفتحها ولا تحسمها)" },
        ],
      },
    ],
  },
  webcredentials: { apps: [APPLE_APP_ID] },
};

export function appleAppSiteAssociationRoute(_req: Request, res: Response): void {
  res.setHeader("Cache-Control", "public, max-age=3600");
  res.type("application/json").send(JSON.stringify(appleAppSiteAssociation, null, 2) + "\n");
}
