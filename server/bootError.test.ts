import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import path from "node:path";

/*
 * «شاشة بيضاء عند الفتح»: خطأٌ في الرسم كان يُسقط الشجرة كلها فتبقى الصفحة فارغة داخل
 * تطبيق Apple. الجذر الآن ملفوفٌ بحدّ أخطاء يعرض رسالةً وزرّ إعادة تحميل.
 */
import { bootErrorCopy } from "../src/components/BootErrorBoundary.tsx";

const root = path.resolve(import.meta.dirname, "..");

test("الجذر ملفوفٌ بحدّ الأخطاء", () => {
  const main = fs.readFileSync(path.join(root, "src/main.tsx"), "utf8");
  assert.match(main, /<BootErrorBoundary><App \/><\/BootErrorBoundary>/);
});

test("رسالة الخطأ عربية أولاً، وإنجليزية للواجهة الإنجليزية، ومعها زرّ", () => {
  for (const lang of ["ar", "", null, undefined]) assert.equal(bootErrorCopy(lang).action, "أعد التحميل");
  const en = bootErrorCopy("en");
  assert.equal(en.action, "Reload");
  for (const copy of [bootErrorCopy("ar"), en]) assert.ok(copy.title && copy.body);
});
