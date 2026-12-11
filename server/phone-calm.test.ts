import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(new URL(`../${p}`, import.meta.url), "utf8");

test("the emergency pause is a top-bar control, not a floating button", () => {
  const app = read("src/App.tsx");
  const shell = read("src/components/Shell.tsx");
  assert.doesNotMatch(app, /<EmergencyFab\b/);
  assert.match(app, /emergency=\{\(autopilot\.autopilotSkills\.length>0\|\|paused\)&&canManageAutopilot\?/);
  assert.match(shell, /className=\{`top-icon emergency-top/);
  // The confirmation dialog is unchanged: the control only opens it.
  assert.match(app, /<EmergencyPauseDialog\b/);
});

test("the demo has one control (the top-bar chip with exit) and nothing sits under the tab bar", () => {
  const app = read("src/App.tsx");
  const css = read("src/design/signature.css");
  assert.match(app, /demoControls=\{demoActive\?<DemoBanner/);
  assert.match(app, /className="demo-strip-wide"/); // Duo only
  assert.match(read("src/components/Shell.tsx"), /<DemoChip /);
  assert.match(css, /html:not\(\[data-device="duo"\]\) \.demo-strip-wide\{display:none!important\}/);
  assert.match(css, /\.content-stage\{padding-bottom:calc\(120px \+ env\(safe-area-inset-bottom,0px\)\)!important\}/);
  // Duo keeps its own layout.
  assert.match(css, /html:not\(\[data-device="duo"\]\) \.phone-menu\{display:block\}/);
});

test("the account menu is a dialog that takes focus, and sign-out is hidden by class, not by its label text", () => {
  const shell = read("src/components/Shell.tsx");
  const css = read("src/design/signature.css");
  assert.match(shell, /aria-haspopup="dialog"/);
  assert.match(shell, /pop\.current\?\.querySelector<HTMLElement>\(.*\)\?\.focus\(\);/);
  assert.match(css, /\.top-actions > \.top-signout/);
  assert.doesNotMatch(css, /aria-label="(تسجيل الخروج|Sign out)"/);
  // Duo closed keeps one row.
  assert.match(css, /html\[data-device="duo"\] \.topbar \.top-actions\{flex-wrap:nowrap/);
});

test("the pulse card turns in real 3D: perspective on the turning element itself", () => {
  const css = read("src/visual-polish-2026-12.css");
  assert.match(css, /\.pulse-flip \{[^}]*transform-style: preserve-3d;[^}]*transform: perspective\(1400px\) rotateY\(0deg\)/);
  assert.match(css, /\.pulse-flip\.is-flipped \{ transform: perspective\(1400px\) rotateY\(180deg\); \}/);
});

test("no dead floating-emergency CSS is left behind", () => {
  for (const f of ["src/index.css", "src/beauty-pass.css", "src/duo.css", "src/duo-adaptive.css", "src/duo-device.css", "src/responsive-2026-11.css", "src/visual-polish-2026-12.css", "src/design/signature.css"]) {
    assert.doesNotMatch(read(f), /emergency-fab/, f);
  }
});
