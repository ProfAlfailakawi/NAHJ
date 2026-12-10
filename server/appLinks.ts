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

/*
 * Android App Links: يتحقّق منه Android ليفتح تطبيقُ Google Play «/app» و«/app/*» داخله
 * (المسارات في google/android/app/src/main/AndroidManifest.xml). البصمتان SHA-256 لشهادتَي مفتاح الرفع
 * ومفتاح توقيع Google Play، عامتان وليستا سراً. النسخة الثابتة: public-empty/.well-known/assetlinks.json.
 */
export const ANDROID_PACKAGE = "kw.edu.nahj.app";

export const androidAssetLinks = [
  {
    relation: ["delegate_permission/common.handle_all_urls"],
    target: {
      namespace: "android_app",
      package_name: ANDROID_PACKAGE,
      sha256_cert_fingerprints: [
        "F8:24:24:02:6D:98:6D:2F:8B:3C:9F:9F:98:14:2A:C8:51:1F:02:04:0E:84:D1:11:F2:B8:DA:F2:9B:5A:87:62", // مفتاح الرفع
        "B3:CC:54:8C:71:14:1F:C0:42:A9:B4:B0:76:7E:FC:BB:11:6A:00:9A:7E:2D:8A:33:24:B6:69:C1:78:DB:18:E2", // مفتاح توقيع Google Play
      ],
    },
  },
];

export function androidAssetLinksRoute(_req: Request, res: Response): void {
  res.setHeader("Cache-Control", "public, max-age=3600");
  res.type("application/json").send(JSON.stringify(androidAssetLinks, null, 2) + "\n");
}
