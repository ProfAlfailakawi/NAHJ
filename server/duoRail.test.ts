import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("under the Duo-closed rail bar (html[data-duo-rail]) the page drops its top reserve; without it nothing changes", () => {
  const css = readFileSync(new URL("../src/duo-device.css", import.meta.url), "utf8");
  const rule = css.match(/:root\[data-device="duo"\]\[data-duo-rail="1"\]\s*\{([^}]*)\}/);
  assert.ok(rule, "rail rule present");
  assert.match(rule![1], /--duo-sa-t:\s*0px/);
  assert.doesNotMatch(rule![1], /--duo-sa-(r|b|l)/);
  assert.ok(css.lastIndexOf("data-duo-rail") > css.indexOf("--duo-sa-t: env(safe-area-inset-top"));
});
