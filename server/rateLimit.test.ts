import test from "node:test";
import assert from "node:assert/strict";
const { isLimited, recordHit, resetRateLimitCache } = await import("./rateLimit.ts");

test("الحدّ الدائم يحتسب الضربات ويُفتح بعد النافذة", () => {
  resetRateLimitCache();
  const now = 1_000_000;
  assert.equal(isLimited("t:a", 2, now), false);
  recordHit("t:a", 1000, now);
  recordHit("t:a", 1000, now + 1);
  assert.equal(isLimited("t:a", 2, now + 2), true);
  assert.equal(isLimited("t:a", 2, now + 2000), false);
  assert.equal(recordHit("t:a", 1000, now + 2000), 1);
});
