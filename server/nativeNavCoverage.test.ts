import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";

/* تغطية الغلاف الأصلي لكل الأدوار: لا سطح مسجَّل الدخول يُعرض «عارياً» داخل تطبيق Apple. */
const read = (p: string) => fs.readFileSync(p, "utf8");

test("المسوّق وإطار مالك المنصة قبل الإعداد يعلنان وجهاتهما للغلاف الأصلي", () => {
  const app = read("src/App.tsx");
  assert.equal((app.match(/<NativeNavScope /g) || []).length, 2);
  assert.match(app, /active="partnerPortal"/);
  assert.match(app, /active="owner"/);
});

test("صفّ «الحساب» الأصلي له مُعالج في Shell ويفتح شاشة الحسابات", () => {
  assert.match(read("src/components/Shell.tsx"), /account: \(\) => onSectionRef\.current\("accounts"\)/);
});

test("الخروج متاح من شاشة الحسابات داخل الغلاف الأصلي فقط", () => {
  assert.match(read("src/components/views/AccountsView.tsx"), /accounts-signout/);
  assert.match(read("src/design/signature.css"), /\.accounts-signout\{display:none\}\s*\nhtml\[data-native-shell\] \.accounts-signout\{display:block\}/);
});
