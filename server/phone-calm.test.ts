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

test("on a phone the demo strip folds into the account menu and nothing sits under the tab bar", () => {
  const app = read("src/App.tsx");
  const css = read("src/design/signature.css");
  assert.match(app, /demoControls=\{demoActive\?<DemoBanner/);
  assert.match(app, /className="demo-strip-wide"/);
  assert.match(css, /\.demo-strip-wide\{display:none!important\}/);
  assert.match(css, /\.content-stage\{padding-bottom:calc\(120px \+ env\(safe-area-inset-bottom,0px\)\)!important\}/);
  // Duo keeps its own layout.
  assert.match(css, /html:not\(\[data-device="duo"\]\) \.phone-menu\{display:block\}/);
});
