/* تنظيف نصّ الإشعار الحرّ لسطر القفل (مشترك بين الإشعارات العادية وتنبيه بدء البطاقة). */
export const PUSH_TITLE_MAX = 60;
export const PUSH_BODY_MAX = 140;

/** نص حرّ إلى سطرٍ نظيف: بلا روابط ولا معرّفات طويلة ولا فواصل أسطر، مقصوصٌ على الحدّ. */
export function cleanPushText(value: unknown, max: number): string {
  const text = String(value ?? "")
    .replace(/https?:\/\/\S+|www\.\S+/gi, " ")
    .replace(/\b(?:[A-Za-z0-9_-]{24,}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f-]{20,})\b/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  return text.length > max ? `${text.slice(0, max - 1).trimEnd()}…` : text;
}
