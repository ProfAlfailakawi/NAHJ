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

test("بحثٌ واحد في الشاشة: بحث الشريط العلوي يتنحّى حيث يرسم الغلاف الأصلي بحثه (كبسولة Duo المغلق، الشريط الجانبي)", () => {
  const css = read("src/design/signature.css");
  assert.match(css, /html\[data-duo-rail="1"\] \.topbar > \.command-search,\s*\nhtml\[data-native-shell="split"\]\[data-split-sidebar\] \.topbar > \.command-search\{display:none!important\}/);
  // الانقسام على iOS يعرض بحثاً أصلياً دائماً: في الشريط الجانبي، أو في شريط العنوان حين يغيب. والويب وحده (بلا الغلاف) يُبقي بحثه.
  assert.doesNotMatch(css, /html\[data-native-shell="split"\] \.topbar > \.command-search/);
  const shell = read("apple/ios/App/App/NativeShell.swift");
  assert.match(shell, /\.onAppear \{ model\.setSplitSidebar\(true\) \}/);
  assert.match(shell, /\.duoMenuBar\(shown: visibility == \.detailOnly[\s\S]{0,400}ShellRailButtons\(\)/);
  assert.match(shell, /\.onDisappear \{ model\.setSplitSidebar\(false\) \}/);
  assert.match(shell, /if splitSidebarShown \{ run\(Self\.splitSidebarJS\(true\)\) \}/);
  assert.match(read("apple/macos/MacShell.swift"), /runPage\(Self\.splitSearchJS\(placement == \.split\)\)/);
  // الكبسولة والشريط الجانبي يرسمان البحث فقط حين تعلنه الصفحة، والصفحة تعلنه حين لها بحث.
  assert.match(read("src/components/Shell.tsx"), /search: Boolean\(onSearch\), guide: Boolean\(onHelp\)/);
});
